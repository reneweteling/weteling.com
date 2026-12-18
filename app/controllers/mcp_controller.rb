# frozen_string_literal: true

# Remote MCP server (Streamable HTTP transport, plain JSON responses, no SSE).
# Auth is a per-user McpToken, either as "Authorization: Bearer <token>" or as
# the last path segment (/mcp/<token>). Hours are written as the token's user.
class McpController < ActionController::API
  before_action :authenticate_token!

  def handle
    message = parse_body
    return render_error(nil, -32700, "Parse error") if message == :invalid
    return render_error(nil, -32600, "Invalid Request") unless message.is_a?(Hash)

    # Notifications and responses from the client carry no request id or method.
    return head :accepted unless message.key?("id") && message["method"].present?

    id = message["id"]
    result = dispatch_method(message["method"], message["params"] || {})
    render json: { jsonrpc: "2.0", id: id, result: result }
  rescue Mcp::MethodNotFound => e
    render_error(message["id"], -32601, e.message)
  rescue Mcp::InvalidParams => e
    render_error(message["id"], -32602, e.message)
  end

  def not_allowed
    head :method_not_allowed
  end

  private

  def dispatch_method(method, params)
    case method
    when "initialize"
      version = params["protocolVersion"]
      version = Mcp::Server::PROTOCOL_VERSION unless Mcp::Server::SUPPORTED_VERSIONS.include?(version)
      Mcp::Server.initialize_result(version)
    when "ping" then {}
    when "tools/list" then { tools: Mcp::Tools.definitions }
    when "tools/call" then Mcp::Tools.new(mcp_user).call(params["name"], params["arguments"] || {})
    else raise Mcp::MethodNotFound, "Method not found: #{method}"
    end
  end

  def parse_body
    JSON.parse(request.raw_post)
  rescue JSON::ParserError
    :invalid
  end

  def render_error(id, code, message)
    render json: { jsonrpc: "2.0", id: id, error: { code: code, message: message } }
  end

  def authenticate_token!
    @mcp_token = McpToken.authenticate(bearer_token || params[:token].to_s)
    head :unauthorized unless @mcp_token
  end

  def bearer_token
    request.authorization.to_s[/\ABearer (.+)\z/i, 1]
  end

  def mcp_user
    @mcp_token.user
  end
end
