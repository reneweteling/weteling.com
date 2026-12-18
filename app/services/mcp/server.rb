# frozen_string_literal: true

module Mcp
  module Server
    PROTOCOL_VERSION = "2025-06-18"
    SUPPORTED_VERSIONS = %w[2025-06-18 2025-03-26 2024-11-05].freeze

    def self.initialize_result(version)
      {
        protocolVersion: version,
        capabilities: { tools: { listChanged: false } },
        serverInfo: { name: "weteling-hours", version: "1.0.0" }
      }
    end
  end
end
