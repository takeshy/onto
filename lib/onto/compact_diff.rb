# frozen_string_literal: true

module Onto
  module CompactDiff
    FORMAT = "onto/fact-diff/2"
    module_function

    # [] は未設定、[nil] は明示した nil。配列自体も一つの値として扱う。
    def slot(entries, key)
      entries.key?(key) ? [entries[key]] : []
    end

    def dump(diff)
      left, right = FactTable.new(diff.before), FactTable.new(diff.after)
      schema = diff.before.schema
      changes = (left.entries.keys | right.entries.keys).filter_map do |key|
        old, current = slot(left.entries, key), slot(right.entries, key)
        [key, old, current] unless old == current
      end
      { format: FORMAT, prefix: schema.prefix, version: schema.version, schema_fingerprint: schema.fingerprint,
        before: left.digest, after: right.digest, changes: changes }
    end

    def load(schema, data, base)
      Storage.fields!(data, %w[format prefix version schema_fingerprint before after changes])
      unless base.is_a?(World) && base.schema.equal?(schema) &&
             data["prefix"] == schema.prefix && data["version"] == schema.version
        raise ArgumentError, "軽量差分には同じスキーマの基準 World を base: に指定してください"
      end
      Storage.check_fingerprint!(schema, data)
      original = base.frozen_facts
      left = FactTable.new(original)
      raise ArgumentError, "軽量差分の基準が一致しません" unless data["before"] == left.digest

      entries = left.entries.dup
      seen = Set.new
      Storage.list(data["changes"]).each do |change|
        key, old, current = Storage.list(change)
        unless change.size == 3 && key.is_a?(Array) && key.length >= 2 && seen.add?(key) &&
               old.eql?(slot(left.entries, key)) && current.is_a?(Array) && current.size <= 1 && !old.eql?(current)
          raise ArgumentError, "軽量差分の変更項目が不正です"
        end
        current.empty? ? entries.delete(key) : entries[key] = current.first
      end
      after = FactTable.restore(schema, entries).frozen_facts
      restored = FactTable.new(after)
      unless restored.entries.eql?(entries) && restored.digest == data["after"]
        raise ArgumentError, "軽量差分の復元結果が一致しません"
      end

      FactDiff.new(original, after)
    end
  end
  private_constant :CompactDiff
end
