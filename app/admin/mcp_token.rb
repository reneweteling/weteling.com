# frozen_string_literal: true

ActiveAdmin.register McpToken do
  menu priority: 7, label: "MCP tokens"

  actions :index, :new, :create, :destroy

  filter :name

  config.sort_order = "created_at_desc"
  config.paginate = false

  controller do
    # Everybody, admins included, only sees and manages their own tokens.
    def scoped_collection
      super.where(user_id: current_user.id)
    end

    def build_new_resource
      record = super
      record.user = current_user
      record
    end

    # Permit only the name, the user is always the logged in user.
    def create
      @mcp_token = McpToken.new(name: params.dig(:mcp_token, :name).to_s.strip, user: current_user)
      authorize! :create, @mcp_token

      if @mcp_token.save
        render :created
      else
        @resource = @mcp_token
        render :new
      end
    end

    helper_method :connector_url

    def connector_url(token)
      base = Rails.env.development? ? request.base_url : "https://www.weteling.com"
      "#{base}/mcp/#{token}"
    end
  end

  index title: "MCP tokens" do
    column :name
    column :created_at
    column(:last_used_at) { |t| t.last_used_at ? l(t.last_used_at, format: :long) : status_tag("nooit gebruikt") }
    actions defaults: false do |t|
      item "Intrekken", admin_mcp_token_path(t), method: :delete, class: "member_link",
           data: { confirm: "Token intrekken? Claude kan dan geen uren meer schrijven met deze URL." }
    end

    div class: "panel" do
      h3 "Uitleg"
      div style: "padding: 0 1em 1em;" do
        render "admin/mcp_tokens/explanation"
      end
    end
  end

  form do |f|
    f.semantic_errors
    f.inputs "Nieuwe token" do
      f.input :name, label: "Naam", hint: "Bijvoorbeeld 'Claude laptop'. Alleen voor jezelf, zodat je weet welke je kunt intrekken."
    end
    f.actions
  end
end
