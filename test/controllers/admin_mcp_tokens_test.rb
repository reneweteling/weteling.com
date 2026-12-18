require "test_helper"

class AdminMcpTokensTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @user = User.create!(email: "admin@example.com", name: "Admin", password: "password123", role: :admin)
    @other = User.create!(email: "other@example.com", name: "Other", password: "password123", role: :admin)
    @other.mcp_tokens.create!(name: "not mine")
    @mine = @user.mcp_tokens.create!(name: "mine")
    sign_in @user
  end

  test "index shows only own tokens and the explanation" do
    get "/admin/mcp_tokens"
    assert_response :success
    assert_includes response.body, "mine"
    assert_not_includes response.body, "not mine"
    assert_includes response.body, "Add custom connector"
  end

  test "create shows the plain token once and stores only a digest" do
    assert_difference -> { @user.mcp_tokens.count }, 1 do
      post "/admin/mcp_tokens", params: { mcp_token: { name: "Laptop", user_id: @other.id } }
    end
    assert_response :success
    token = response.body[%r{/mcp/(wmcp_\h+)}, 1]
    assert token
    assert_equal @user, McpToken.authenticate(token).user
    get "/admin/mcp_tokens"
    assert_not_includes response.body, token
  end

  test "can revoke own token" do
    delete "/admin/mcp_tokens/#{@mine.id}"
    assert_not McpToken.exists?(@mine.id)
  end

  test "cannot revoke someone elses token" do
    theirs = @other.mcp_tokens.first
    delete "/admin/mcp_tokens/#{theirs.id}"
    assert_response :not_found
    assert McpToken.exists?(theirs.id)
  end

  test "new form renders" do
    get "/admin/mcp_tokens/new"
    assert_response :success
  end
end
