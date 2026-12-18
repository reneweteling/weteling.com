require "test_helper"

class McpControllerTest < ActionDispatch::IntegrationTest
  # Filled in setup with the plain token of the freshly created McpToken.
  TOKEN = +""

  setup do
    @user = User.create!(email: "mcp@example.com", name: "Mcp", password: "password123")
    @mcp_token = @user.mcp_tokens.create!(name: "test")
    TOKEN.replace(@mcp_token.plain_token)
    @client = Client.create!(name: "Acme", user: @user)
    @alpha = Project.create!(name: "Alpha Site", client: @client, active: true, hours_active: true, default_rate: 80)
    @beta = Project.create!(name: "Alpha App", client: @client, active: true, hours_active: true, default_rate: 90)
    @gamma = Project.create!(name: "Gamma", client: @client, active: true, hours_active: true, default_rate: 70)
  end

  def rpc(method, params = {}, id: 1, path: "/mcp", headers: { "Authorization" => "Bearer #{TOKEN}" })
    post path, params: { jsonrpc: "2.0", id: id, method: method, params: params }.to_json,
                headers: headers.merge("Content-Type" => "application/json")
    response.body.present? ? JSON.parse(response.body) : nil
  end

  def call_tool(name, arguments = {})
    body = rpc("tools/call", { name: name, arguments: arguments })
    body["result"]
  end

  test "initialize echoes a known protocol version" do
    body = rpc("initialize", { protocolVersion: "2025-03-26", capabilities: {}, clientInfo: { name: "x" } })
    assert_response :success
    assert_equal "2025-03-26", body["result"]["protocolVersion"]
    assert body["result"]["capabilities"].key?("tools")
  end

  test "initialize falls back to the latest version for unknown ones" do
    body = rpc("initialize", { protocolVersion: "1999-01-01" })
    assert_equal "2025-06-18", body["result"]["protocolVersion"]
  end

  test "initialized notification returns 202 without body" do
    post "/mcp", params: { jsonrpc: "2.0", method: "notifications/initialized" }.to_json,
                 headers: { "Authorization" => "Bearer #{TOKEN}", "Content-Type" => "application/json" }
    assert_response :accepted
    assert_empty response.body
  end

  test "ping" do
    assert_equal({}, rpc("ping")["result"])
  end

  test "tools/list lists all tools" do
    names = rpc("tools/list")["result"]["tools"].map { |t| t["name"] }
    assert_equal %w[add_hours delete_hours list_hours list_projects update_hours], names.sort
  end

  test "unknown method returns json-rpc error" do
    assert_equal(-32601, rpc("nope")["error"]["code"])
  end

  test "list_projects" do
    result = call_tool("list_projects")
    assert_equal 3, result["structuredContent"]["projects"].size
  end

  test "add_hours happy path" do
    result = call_tool("add_hours", project: @gamma.id, hours: "1:30", description: "Work", date: "2026-12-14")
    assert_equal false, result["isError"]
    hour = Hour.last
    assert_equal @gamma, hour.project
    assert_equal 1.5, hour.total_hours.to_f
    assert_equal 70, hour.rate
    assert_equal Date.new(2026, 12, 14), hour.date
    assert_equal hour.id, result["structuredContent"]["hour"]["id"]
  end

  test "add_hours matches a unique name fragment and defaults date to today" do
    result = call_tool("add_hours", project: "gamma", hours: 2, description: "Work")
    assert_equal false, result["isError"]
    assert_equal Time.find_zone!("Europe/Amsterdam").today, Hour.last.date
  end

  test "add_hours with an ambiguous project lists candidates" do
    assert_no_difference "Hour.count" do
      result = call_tool("add_hours", project: "alpha", hours: 1, description: "Work")
      assert result["isError"]
      text = result["content"].first["text"]
      assert_includes text, "ambiguous"
      assert_includes text, "Alpha Site"
      assert_includes text, "Alpha App"
    end
  end

  test "add_hours reports validation errors" do
    result = call_tool("add_hours", project: @gamma.id, hours: 1, description: "")
    assert result["isError"]
    assert_includes result["content"].first["text"], "Description"
  end

  test "list_hours defaults to the current week and includes totals" do
    today = Time.find_zone!("Europe/Amsterdam").today
    Hour.create!(project: @gamma, rate: 70, date: today.beginning_of_week, total_hours: 2, description: "a")
    Hour.create!(project: @gamma, rate: 70, date: today.beginning_of_week - 1, total_hours: 5, description: "old")
    data = call_tool("list_hours")["structuredContent"]
    assert_equal 1, data["hours"].size
    assert_equal 2.0, data["total_hours"]
    assert_equal 140.0, data["total_amount"]
  end

  test "update_hours and delete_hours" do
    hour = Hour.create!(project: @gamma, rate: 70, date: Date.today, total_hours: 2, description: "a")
    call_tool("update_hours", id: hour.id, hours: 3, description: "b")
    assert_equal 3, hour.reload.total_hours
    assert_equal "b", hour.description
    call_tool("delete_hours", id: hour.id)
    assert_nil Hour.find_by(id: hour.id)
  end

  test "token in the path works" do
    body = rpc("ping", path: "/mcp/#{TOKEN}", headers: {})
    assert_response :success
    assert_equal({}, body["result"])
  end

  test "bad token returns 401" do
    post "/mcp", params: {}.to_json, headers: { "Authorization" => "Bearer wrong", "Content-Type" => "application/json" }
    assert_response :unauthorized
    post "/mcp/wrong", params: {}.to_json, headers: { "Content-Type" => "application/json" }
    assert_response :unauthorized
  end

  test "missing token returns 401" do
    post "/mcp", params: {}.to_json, headers: { "Content-Type" => "application/json" }
    assert_response :unauthorized
  end

  test "a revoked (deleted) token returns 401" do
    @mcp_token.destroy
    post "/mcp", params: {}.to_json, headers: { "Authorization" => "Bearer #{TOKEN}", "Content-Type" => "application/json" }
    assert_response :unauthorized
  end

  test "only a digest is stored and last_used_at is updated" do
    assert_not_equal TOKEN, @mcp_token.token_digest
    assert_equal McpToken.digest(TOKEN), @mcp_token.token_digest
    assert_nil @mcp_token.reload.last_used_at
    rpc("ping")
    assert_not_nil @mcp_token.reload.last_used_at
  end

  test "hours belong to the user of the token" do
    other = User.create!(email: "other@example.com", name: "Other", password: "password123")
    other_client = Client.create!(name: "Other Co", user: other)
    other_project = Project.create!(name: "Other Proj", client: other_client, active: true, hours_active: true, default_rate: 50)
    names = call_tool("list_projects")["content"].first["text"]
    assert_includes names, "Alpha Site"
    assert_not_includes names, other_project.name
  end
end
