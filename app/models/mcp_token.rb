# frozen_string_literal: true

# Per-user access token for the MCP endpoint. Only a SHA-256 digest is stored,
# the plain token is available once, right after creation (see #plain_token).
class McpToken < ApplicationRecord
  PREFIX = "wmcp_"

  belongs_to :user

  attr_reader :plain_token

  validates :name, presence: true
  validates :token_digest, presence: true, uniqueness: true

  before_validation :generate_token, on: :create

  def self.digest(token)
    Digest::SHA256.hexdigest(token.to_s)
  end

  # Returns the token record for a plain token, or nil. Touches last_used_at.
  def self.authenticate(token)
    return nil if token.blank?

    record = find_by(token_digest: digest(token))
    record&.update_column(:last_used_at, Time.current)
    record
  end

  def to_s
    name
  end

  private

  def generate_token
    return if token_digest.present?

    @plain_token = "#{PREFIX}#{SecureRandom.hex(32)}"
    self.token_digest = self.class.digest(@plain_token)
  end
end
