# frozen_string_literal: true

module Mcp
  # Tool definitions and implementations. Reuses the Hour and Project models
  # and their validations, no extra fields.
  class Tools
    ZONE = "Europe/Amsterdam"

    class ToolError < StandardError; end

    def self.definitions
      project_prop = { type: "string", description: "Project id or (part of) the project name" }
      date_prop = ->(text) { { type: "string", description: "#{text} (YYYY-MM-DD)" } }
      hours_prop = { type: %w[number string], description: "Hours as decimal (1.5) or h:mm (1:30)" }
      [
        {
          name: "list_projects",
          description: "List active projects with id, name and client.",
          inputSchema: { type: "object", properties: {} }
        },
        {
          name: "add_hours",
          description: "Add an hour entry. Date defaults to today (Europe/Amsterdam).",
          inputSchema: {
            type: "object",
            properties: {
              project: project_prop,
              date: date_prop.call("Date, default today"),
              hours: hours_prop,
              description: { type: "string" },
              rate: { type: "number", description: "Hourly rate, default is the project rate" },
              sno_hours: { type: %w[number string], description: "Optional SNO hours" }
            },
            required: %w[project hours description]
          }
        },
        {
          name: "list_hours",
          description: "List hour entries with totals. Defaults to the current week (Monday to Sunday).",
          inputSchema: {
            type: "object",
            properties: {
              from: date_prop.call("Start date"),
              to: date_prop.call("End date"),
              project: project_prop
            }
          }
        },
        {
          name: "update_hours",
          description: "Update an hour entry by id. Only given fields change.",
          inputSchema: {
            type: "object",
            properties: {
              id: { type: "integer" },
              project: project_prop,
              date: date_prop.call("Date"),
              hours: hours_prop,
              description: { type: "string" },
              rate: { type: "number" },
              sno_hours: { type: %w[number string] }
            },
            required: ["id"]
          }
        },
        {
          name: "delete_hours",
          description: "Delete an hour entry by id.",
          inputSchema: { type: "object", properties: { id: { type: "integer" } }, required: ["id"] }
        }
      ]
    end

    def initialize(user)
      @user = user
    end

    def call(name, args)
      raise InvalidParams, "Unknown tool: #{name}" unless %w[list_projects add_hours list_hours update_hours delete_hours].include?(name)

      data = public_send(name, args.to_h.with_indifferent_access)
      { content: [{ type: "text", text: JSON.pretty_generate(data) }], structuredContent: data, isError: false }
    rescue ToolError => e
      { content: [{ type: "text", text: e.message }], isError: true }
    end

    def list_projects(_args)
      { projects: projects_scope.for_hours.where(active: true).includes(:client).order(:name).map { |p| project_json(p) } }
    end

    def add_hours(args)
      project = resolve_project(args[:project])
      hour = Hour.new(
        project: project,
        date: parse_date(args[:date]) || today,
        total_hours: parse_hours(args[:hours]),
        description: args[:description],
        rate: args[:rate] || default_rate_for(project)
      )
      hour.total_sno_hours = parse_hours(args[:sno_hours], field: "sno_hours") if args[:sno_hours].present?
      save!(hour)
      { hour: hour_json(hour) }
    end

    def list_hours(args)
      from = parse_date(args[:from]) || today.beginning_of_week
      to = parse_date(args[:to]) || (args[:from].present? ? today : today.end_of_week)
      scope = hours_scope.where(date: from..to)
      scope = scope.where(project_id: resolve_project(args[:project]).id) if args[:project].present?
      hours = scope.includes(project: :client).order(:date, :id)
      {
        from: from.to_s,
        to: to.to_s,
        total_hours: hours.sum(&:total_hours).to_f,
        total_sno_hours: hours.sum(&:total_sno_hours).to_f,
        total_amount: hours.sum { |h| h.total_hours * h.rate }.to_f,
        hours: hours.map { |h| hour_json(h) }
      }
    end

    def update_hours(args)
      hour = find_hour(args[:id])
      hour.project = resolve_project(args[:project]) if args[:project].present?
      hour.date = parse_date(args[:date]) if args[:date].present?
      hour.total_hours = parse_hours(args[:hours]) if args.key?(:hours)
      hour.description = args[:description] if args.key?(:description)
      hour.rate = args[:rate] if args.key?(:rate)
      hour.total_sno_hours = parse_hours(args[:sno_hours], field: "sno_hours") if args.key?(:sno_hours)
      save!(hour)
      { hour: hour_json(hour) }
    end

    def delete_hours(args)
      hour = find_hour(args[:id])
      data = hour_json(hour)
      hour.destroy!
      { deleted: data }
    end

    private

    def today
      Time.find_zone!(ZONE).today
    end

    def projects_scope
      Project.joins(:client).where(clients: { user_id: @user.id })
    end

    def hours_scope
      Hour.where(project_id: projects_scope.select(:id))
    end

    def find_hour(id)
      hours_scope.find_by(id: id) || raise(ToolError, "No hour entry with id #{id.inspect}")
    end

    def save!(hour)
      return if hour.save

      raise ToolError, "Could not save: #{hour.errors.full_messages.to_sentence}"
    end

    def default_rate_for(project)
      project.default_rate || project.hours.order(:date, :id).last&.rate
    end

    def parse_date(value)
      return nil if value.blank?

      Date.iso8601(value.to_s)
    rescue Date::Error
      raise ToolError, "Invalid date #{value.inspect}, use YYYY-MM-DD"
    end

    def parse_hours(value, field: "hours")
      raise ToolError, "#{field} is required" if value.blank?

      text = value.to_s.strip.tr(",", ".")
      number =
        if (m = text.match(/\A(\d+):([0-5]\d)\z/))
          m[1].to_d + m[2].to_d / 60
        elsif text.match?(/\A\d+(\.\d+)?\z/)
          text.to_d
        else
          raise ToolError, "Invalid #{field} #{value.inspect}, use a number like 1.5 or 1:30"
        end
      number = number.round(2)
      raise ToolError, "#{field} must be greater than 0" if number <= 0 && field == "hours"
      raise ToolError, "#{field} must be below 100" if number >= 100

      number
    end

    # Accepts an id or a fuzzy name. Raises with candidates when unclear.
    def resolve_project(ref)
      raise ToolError, "project is required" if ref.blank?

      scope = projects_scope.for_hours.where(active: true).includes(:client)
      text = ref.to_s.strip
      if text.match?(/\A\d+\z/)
        found = projects_scope.find_by(id: text.to_i)
        return found if found
      end

      all = scope.to_a
      exact = all.select { |p| p.name.casecmp?(text) || "#{p.client.name} - #{p.name}".casecmp?(text) }
      return exact.first if exact.one?

      needle = text.downcase
      matches = exact.presence || all.select { |p| "#{p.client.name} #{p.name}".downcase.include?(needle) }
      return matches.first if matches.one?

      if matches.empty?
        raise ToolError, "No active project matches #{text.inspect}. Active projects: #{candidates(all)}"
      end

      raise ToolError, "Project #{text.inspect} is ambiguous. Candidates: #{candidates(matches)}. Use the id."
    end

    def candidates(projects)
      projects.map { |p| "#{p.id}: #{p.client.name} - #{p.name}" }.join("; ")
    end

    def project_json(project)
      { id: project.id, name: project.name, client: project.client.name, default_rate: project.default_rate&.to_f }
    end

    def hour_json(hour)
      {
        id: hour.id,
        project_id: hour.project_id,
        project: hour.project.name,
        client: hour.project.client.name,
        date: hour.date.to_s,
        hours: hour.total_hours.to_f,
        sno_hours: hour.total_sno_hours.to_f,
        rate: hour.rate.to_f,
        description: hour.description
      }
    end
  end
end
