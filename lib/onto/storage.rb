# frozen_string_literal: true

require "json"
require "tempfile"

module Onto
  # Ruby のクラスや推論結果を保存せず、スキーマの型を使って ID と文字列を復元する。
  module Storage
    FORMAT = "onto/world/1"
    IDENTITY_FORMAT = "onto/world/2"
    NEGATIVE_FORMAT = "onto/world/3"
    NEGATIVE_TYPE_FORMAT = "onto/world/4"
    SOURCE_FORMAT = "onto/world/5"
    FACT_DIFF_FORMAT = "onto/fact-diff/1"

    module_function

    def save(path, schema, records, differences, identities, sources)
      write_json(path, world_data(schema, records, differences, identities, sources))
    end

    def load_world(schema, path)
      restore_world(schema, read_json(path))
    end

    def save_fact_diff(path, diff, compact: false)
      raise ArgumentError, "compact は真偽値で指定してください" unless [true, false].include?(compact)
      return write_json(path, CompactDiff.dump(diff)) if compact

      write_json(path, { format: FACT_DIFF_FORMAT, before: state_data(diff.before), after: state_data(diff.after) })
    end

    def load_fact_diff(schema, path, base: nil)
      data = read_json(path)
      return CompactDiff.load(schema, data, base) if data.is_a?(Hash) && data["format"] == CompactDiff::FORMAT

      fields!(data, %w[format before after])
      raise ArgumentError, "未対応の入力差分の保存形式です" unless data["format"] == FACT_DIFF_FORMAT

      # 不整合を解消する差分もあるため、復元時には推論しない。
      before, after = %w[before after].map do |side|
        restore_world(schema, data.fetch(side))
      rescue ArgumentError => e
        raise ArgumentError, "入力差分の #{side} が不正です: #{e.message}"
      end
      unless base.nil? || before.same_facts?(base)
        raise ArgumentError, "入力差分の基準が一致しません"
      end
      before.fact_diff(after)
    end

    def state_data(state)
      world_data(state.schema, state.records, state.different_pairs, state.asserted_identity_pairs, state.sources)
    end

    def world_data(schema, records, differences, identities, sources)
      data = {
        format: FORMAT, prefix: schema.prefix, version: schema.version, schema_fingerprint: schema.fingerprint,
        records: records.values.map do |record|
          { id: record.id, types: record.asserted_types.to_a, properties: record.props,
            closed: record.closed_properties.to_a }
        end,
        different: differences.to_a
      }
      unless identities.empty?
        data[:format] = IDENTITY_FORMAT
        data[:same] = identities.sort
      end
      negatives = records.values.flat_map do |record|
        record.negative_assertions.map { |prop, value| [record.id, prop, value] }
      end
      unless negatives.empty?
        data[:format] = NEGATIVE_FORMAT
        data[:same] ||= []
        data[:negative] = negatives
      end
      excluded = records.values.flat_map { |record| record.negative_types.map { |type| [record.id, type] } }
      unless excluded.empty?
        data[:format] = NEGATIVE_TYPE_FORMAT
        data[:same] ||= []
        data[:negative] ||= []
        data[:negative_types] = excluded
      end
      unless sources.empty?
        data[:format] = SOURCE_FORMAT
        data[:same] ||= []
        data[:negative] ||= []
        data[:negative_types] ||= []
        data[:sources] = sources.map { |id, meta| meta.merge(id: id) }
        data[:citations] = records.values.flat_map do |record|
          record.fact_sources.map { |key, ids| [record.id, *key, ids] }
        end
      end
      data
    end

    def write_json(path, data)
      target = File.expand_path(path)
      Tempfile.create([".onto-", ".json"], File.dirname(target)) do |file|
        file.binmode
        file.write(JSON.generate(data))
        file.flush
        file.fsync
        file.close
        File.rename(file.path, target)
      end
      target
    end

    def read_json(path)
      JSON.parse(File.binread(path))
    rescue JSON::ParserError => e
      raise ArgumentError, "保存した JSON が不正です: #{e.message}"
    end

    def check_fingerprint!(schema, data)
      return if data["schema_fingerprint"] == schema.fingerprint

      raise ArgumentError, "schema_fingerprint が一致しません。保存時のスキーマで読み込んでください"
    end

    def restore_world(schema, data)
      fields = %w[format prefix version schema_fingerprint records different]
      case data.is_a?(Hash) && data["format"]
      when FORMAT then fields!(data, fields)
      when IDENTITY_FORMAT then fields!(data, fields + ["same"])
      when NEGATIVE_FORMAT then fields!(data, fields + %w[same negative])
      when NEGATIVE_TYPE_FORMAT then fields!(data, fields + %w[same negative negative_types])
      when SOURCE_FORMAT then fields!(data, fields + %w[same negative negative_types sources citations])
      else raise ArgumentError, "未対応の保存形式です"
      end
      unless data["prefix"] == schema.prefix && data["version"] == schema.version
        raise ArgumentError, "保存したスキーマの prefix または version が一致しません"
      end

      check_fingerprint!(schema, data)
      world = schema.new_world
      list(data.fetch("sources", [])).each do |source|
        fields!(source, %w[id name url])
        world.source(name(source["id"]), name: source["name"], url: source["url"])
      end
      ids = Set.new
      list(data["records"]).each do |entry|
        fields!(entry, %w[id types properties closed])
        id = name(entry["id"])
        raise ArgumentError, "個体 ID の重複: #{id}" unless ids.add?(id)

        types = list(entry["types"]).map { |type| name(type) }
        record = world.individual(id, type: types)
        restore_properties(schema, record, entry["properties"])
        list(entry["closed"]).each { |property| record.close_property!(name(property)) }
      end
      list(data.fetch("negative", [])).each do |triple|
        raise ArgumentError, "否定表明には個体、プロパティ、値が必要です" unless list(triple).size == 3

        id, prop = name(triple[0]), name(triple[1])
        raise ArgumentError, "否定表明の主語 :#{id} が未登録です" unless ids.include?(id)

        spec = schema.property!(prop)
        value = spec.object? || spec.vocabulary ? name(triple[2]) : triple[2]
        world.assert_not!(id, prop, value)
      end
      list(data.fetch("negative_types", [])).each do |pair|
        raise ArgumentError, "非所属の表明には個体と概念が必要です" unless list(pair).size == 2

        id = name(pair.first)
        raise ArgumentError, "非所属の主語 :#{id} が未登録です" unless ids.include?(id)

        world.assert_not_type!(id, name(pair.last))
      end
      list(data["different"]).each do |pair|
        raise ArgumentError, "相異性には二つの ID が必要です" unless list(pair).size == 2

        world.assert_different!(name(pair[0]), name(pair[1]))
      end
      list(data.fetch("same", [])).each do |pair|
        raise ArgumentError, "同一性には二つの ID が必要です" unless list(pair).size == 2

        world.assert_same!(name(pair[0]), name(pair[1]))
      end
      list(data.fetch("citations", [])).each { |entry| restore_citation(world, ids, entry) }
      world
    end

    def restore_citation(world, ids, entry)
      raise ArgumentError, "出典の参照が不正です" unless list(entry).size == 5

      id, kind, field = entry.take(3).map { |item| name(item) }
      raise ArgumentError, "出典の主語 :#{id} が未登録です" unless ids.include?(id)

      value = entry[3]
      if %i[value negative].include?(kind)
        spec = world.schema.property!(field)
        value = name(value) if spec.object? || spec.vocabulary
      end
      world[id].cite!(kind, field, value, list(entry.last).map { |source| name(source) })
    end

    def restore_properties(schema, record, props)
      raise ArgumentError, "properties はオブジェクトで指定してください" unless props.is_a?(Hash)

      props.each do |key, raw|
        spec = schema.property!(name(key))
        value = if raw.nil? || !(spec.object? || spec.vocabulary)
                  raw
                elsif raw.is_a?(Array)
                  raw.map { |item| name(item) }
                else
                  name(raw)
                end
        record.public_send("#{spec.name}=", value)
      end
    end

    def name(text)
      raise ArgumentError, "名前は文字列で指定してください" unless text.is_a?(String)

      Onto.name!(text.to_sym)
    end

    def list(value)
      raise ArgumentError, "保存データには配列が必要です" unless value.is_a?(Array)

      value
    end

    def fields!(value, fields)
      unless value.is_a?(Hash) && value.keys.sort == fields.sort
        raise ArgumentError, "保存データの項目が不正です。必要な項目は #{fields.join(', ')} です"
      end
    end
  end
end
