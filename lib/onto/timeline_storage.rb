# frozen_string_literal: true

module Onto
  module TimelineStorage
    FORMAT = "onto/timeline/1"
    module_function

    def save(path, timeline)
      facts = timeline.facts.map do |fact|
        fact.to_h.merge(valid_from: fact.valid_from && Timeline.iso(fact.valid_from),
                        valid_until: fact.valid_until && Timeline.iso(fact.valid_until))
      end
      Storage.write_json(path, { format: FORMAT, base: Storage.state_data(timeline.base_world.frozen_facts), facts: facts })
    end

    def load(schema, path)
      data = Storage.read_json(path)
      Storage.fields!(data, %w[format base facts])
      raise ArgumentError, "未対応の Timeline 保存形式です" unless data["format"] == FORMAT

      timeline = Storage.restore_world(schema, data["base"]).timeline
      Storage.list(data["facts"]).each { |entry| restore(timeline, entry) }
      timeline
    end

    def restore(timeline, entry)
      Storage.fields!(entry, %w[kind id field value valid_from valid_until sources closed])
      id, field = %w[id field].map { |key| Storage.name(entry[key]) }
      sources = Storage.list(entry["sources"]).map { |key| Storage.name(key) }
      options = { valid_from: parse(entry["valid_from"]), valid_until: parse(entry["valid_until"]),
                  source: sources.empty? ? nil : sources }
      value = entry["value"]
      if entry["kind"] != "value" && entry["closed"] != false
        raise ArgumentError, "一覧以外には閉鎖を保存できません"
      end
      case entry["kind"]
      when "type", "not_a"
        raise ArgumentError, "所属に値は不要です" unless value.nil?

        return timeline.assert_type(id, field, **options) if entry["kind"] == "type"

        timeline.assert_not_type(id, field, **options)
      when "value", "negative"
        spec = timeline.schema.property!(field)
        if spec.object? || spec.vocabulary
          value = value.is_a?(Array) ? value.map { |item| Storage.name(item) } : Storage.name(value)
        end
        return timeline.assert_not(id, field, value, **options) if entry["kind"] == "negative"

        timeline.set(id, field, value, closed: entry["closed"], **options)
      else
        raise ArgumentError, "未対応の期間付き事実です"
      end
    end

    def parse(value)
      return if value.nil?

      case value
      when /\A\d{4}-\d\d-\d\d\z/ then Date.iso8601(value, Date::GREGORIAN)
      when /\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,9})?Z\z/
        time = Time.iso8601(value)
        return time if Timeline.iso(time) == value

        raise ArgumentError, "不正な時刻です"
      else raise ArgumentError, "不正な日付または時刻です"
      end
    end
  end
  private_constant :TimelineStorage
end
