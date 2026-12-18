# frozen_string_literal: true

module Onto
  # 軽量差分と三方向比較で共有する明示事実の表。パスも値も JSON の型に揃える。
  class FactTable
    attr_reader :entries

    def initialize(state)
      data = JSON.parse(JSON.generate(Storage.state_data(state)))
      @entries = {}
      data.fetch("records").each_with_index do |r, i|
        id = r.fetch("id")
        @entries[["record", id]] = i
        @entries[["types", id]] = r["types"] unless r["types"].empty?
        r["properties"].each { |prop, value| @entries[["value", id, prop]] = value }
        r["closed"].each { |prop| @entries[["closed", id, prop]] = true }
      end
      %w[negative negative_types different same].each do |kind|
        data.fetch(kind, []).each { |args| @entries[[kind, *args]] = true }
      end
      data.fetch("sources", []).each { |s| @entries[["source", s["id"]]] = [s["name"], s["url"]] }
      data.fetch("citations", []).each { |*key, ids| @entries[["citation", *key]] = ids }
    end

    # 変更なしの入力も含めて検査する。Hash と集合の列挙順には依存しない。
    def digest
      require "digest/sha2"
      ordered = @entries.sort_by { |key, _| JSON.generate(key) }
      Digest::SHA256.hexdigest(JSON.generate(ordered))
    end

    def self.restore(schema, entries)
      records = {}
      positions = {}
      data = { "format" => Storage::SOURCE_FORMAT, "prefix" => schema.prefix, "version" => schema.version,
               "schema_fingerprint" => schema.fingerprint,
               "same" => [], "different" => [], "negative" => [], "negative_types" => [],
               "sources" => [], "citations" => [] }
      entries.each do |(kind, id, *), index|
        next unless kind == "record"
        raise ArgumentError, "個体の登録順が不正です" unless index.is_a?(Integer) && index >= 0

        positions[id] = index
        records[id] = { "id" => id, "types" => [], "properties" => {}, "closed" => [] }
      end
      unless positions.values.sort == (0...records.size).to_a
        raise ArgumentError, "個体の登録順が重複または欠落しています"
      end
      entries.each do |(kind, id, *args), value|
        case kind
        when "record" then next
        when "types", "value", "closed"
          record = records.fetch(id) { raise ArgumentError, "未登録の個体 #{id.inspect} です" }
          case kind
          when "types" then record["types"] = value
          when "value"
            raise ArgumentError, "プロパティ名が不正です" unless args.first.is_a?(String)

            record["properties"][args.first] = value
          when "closed" then record["closed"] << args.first
          end
        when "negative", "negative_types", "different", "same" then data[kind] << [id, *args]
        when "citation" then data["citations"] << [id, *args, value]
        when "source"
          raise ArgumentError, "出典の形式が不正です" unless value.is_a?(Array) && value.size == 2

          data["sources"] << { "id" => id, "name" => value.first, "url" => value.last }
        else raise ArgumentError, "未対応の事実 #{kind.inspect} です"
        end
      end
      data["records"] = records.values.sort_by { |record| positions.fetch(record["id"]) }
      Storage.restore_world(schema, data)
    end
  end
  private_constant :FactTable
end
