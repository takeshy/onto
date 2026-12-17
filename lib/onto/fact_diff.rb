# frozen_string_literal: true

module Onto
  # World の編集と独立した入力。推論前なので、不整合な状態も保持できる。
  class FactState
    attr_reader :schema, :records, :sources, :different_pairs, :asserted_identity_pairs

    def initialize(schema, records, sources, different_pairs, asserted_identity_pairs)
      @schema = schema
      @sources = sources.dup.freeze
      @records = records.transform_values { |r| r.dup_frozen(@sources) }.freeze
      @different_pairs, @asserted_identity_pairs = different_pairs, asserted_identity_pairs
      freeze
    end
  end
  private_constant :FactState

  # 推論できない二つの World も比較する。適用と取り消しには凍結した明示事実だけを使う。
  class FactDiff
    UNSET = Object.new.freeze

    attr_reader :changed_ids, :changed_sources, :source_changes, :registration_order
    attr_reader :added_different_pairs, :removed_different_pairs,
                :added_asserted_identity_pairs, :removed_asserted_identity_pairs

    attr_reader :before, :after

    def initialize(before, after)
      unless before.is_a?(FactState) && after.is_a?(FactState) && before.schema.equal?(after.schema)
        raise ArgumentError, "同じスキーマの入力が必要です"
      end

      @before, @after = before, after
      old, current = before.records, after.records
      left, right = old.keys, current.keys
      @registration_order = FactDiff.order_change(left, right)
      # 変更のない個体では、空の差分を共有する。
      unchanged = nil
      @changed_ids = []
      @changes = (left | right).each_with_object({}) do |id, changes|
        if Record.same_facts?(old[id], current[id])
          changes[id] = unchanged ||= IndividualChange.new(nil, nil)
        else
          changes[id] = IndividualChange.new(old[id], current[id])
          @changed_ids << id
        end
      end.freeze
      @changed_ids.freeze
      previous, registry = before.sources, after.sources
      @changed_sources = (previous.keys | registry.keys).select { |id| previous[id] != registry[id] }.sort.freeze
      @source_changes = changed_sources.to_h { |id| [id, [previous[id], registry[id]].freeze] }.freeze
      @added_different_pairs, @removed_different_pairs = pair_changes(before.different_pairs, after.different_pairs)
      @added_asserted_identity_pairs, @removed_asserted_identity_pairs =
        pair_changes(before.asserted_identity_pairs, after.asserted_identity_pairs)
      freeze
    end

    def reverse = self.class.new(after, before)

    def save(path, compact: false)
      Storage.save_fact_diff(path, self, compact: compact)
    end

    def apply_to(world, validate: nil, strict_methods: false, ensure_contract: nil)
      raise ArgumentError, "適用先には World が必要です" unless world.is_a?(World)
      raise ArgumentError, "入力差分と編集ブロックは同時に指定できません" if block_given?

      world.transaction(changes: self, validate: validate, strict_methods: strict_methods, ensure_contract: ensure_contract)
    end

    def [](id) = @changes.fetch(id)

    def empty?
      changed_ids.empty? && changed_sources.empty? && !registration_order &&
        added_different_pairs.empty? && removed_different_pairs.empty? &&
        added_asserted_identity_pairs.empty? && removed_asserted_identity_pairs.empty?
    end

    def explain
      lines = []
      if registration_order
        lines << "個体の登録順  #{registration_order.first.inspect} → #{registration_order.last.inspect}"
      end
      source_changes.each do |id, (old, current)|
        lines << "出典 :#{id}  #{old.inspect} → #{current.inspect}"
      end
      added_different_pairs.each { |a, b| lines << ":#{a} と :#{b} の相異性を明示" }
      removed_different_pairs.each { |a, b| lines << ":#{a} と :#{b} の相異性の明示を撤回" }
      added_asserted_identity_pairs.each { |a, b| lines << ":#{a} と :#{b} の同一性を明示" }
      removed_asserted_identity_pairs.each { |a, b| lines << ":#{a} と :#{b} の同一性の明示を撤回" }
      changed_ids.each { |id| lines << self[id].explain(id) }
      lines.join("\n")
    end

    # Snapshot の差分でも明示した事実は同じ項目を比較する。
    module RecordChanges
      attr_reader :status, :added_assertions, :removed_assertions, :added_negative_types, :removed_negative_types,
                  :closed_properties, :opened_properties, :added_negatives, :removed_negatives,
                  :changed_fact_sources, :changed_properties

      def changed? = status != :unchanged

      def deltas
        {
          "明示した型" => added_assertions, "明示を撤回した型" => removed_assertions,
          "非所属を明示した型" => added_negative_types, "非所属を撤回した型" => removed_negative_types,
          "閉鎖" => closed_properties, "閉鎖を解除" => opened_properties
        }
      end

      private

      def compare_records(old_record, new_record, missing: nil)
        @changed_fact_sources = changed_values(old_record&.fact_sources || {}, new_record&.fact_sources || {})
        old_negatives, new_negatives = old_record&.negative_assertions.to_a, new_record&.negative_assertions.to_a
        @added_negatives = (new_negatives - old_negatives).freeze
        @removed_negatives = (old_negatives - new_negatives).freeze
        @added_assertions = (new_record&.asserted_types.to_a - old_record&.asserted_types.to_a).freeze
        @removed_assertions = (old_record&.asserted_types.to_a - new_record&.asserted_types.to_a).freeze
        @added_negative_types = (new_record&.negative_types.to_a - old_record&.negative_types.to_a).freeze
        @removed_negative_types = (old_record&.negative_types.to_a - new_record&.negative_types.to_a).freeze
        @closed_properties = (new_record&.closed_properties.to_a - old_record&.closed_properties.to_a).freeze
        @opened_properties = (old_record&.closed_properties.to_a - new_record&.closed_properties.to_a).freeze
        @changed_properties = changed_values(old_record&.props || {}, new_record&.props || {}, missing: missing)
      end

      def changed_values(before, after, keys = before.keys | after.keys, missing: nil)
        keys.each_with_object({}) do |key, changes|
          left, right = before.fetch(key, missing), after.fetch(key, missing)
          changes[key] = [left, right].freeze unless left == right
        end.freeze
      end
    end

    class IndividualChange
      include RecordChanges

      attr_reader :assertion_order

      def initialize(old, current)
        compare_records(old, current, missing: UNSET)
        @assertion_order = FactDiff.order_change(old&.asserted_types.to_a, current&.asserted_types.to_a)
        @status = if old
                    current ? :changed : :removed
                  else
                    current ? :added : :unchanged
                  end
        freeze
      end

      def explain(id)
        label = { added: "追加", removed: "削除", changed: "変更", unchanged: "変更なし" }.fetch(status)
        lines = [":#{id}（#{label}）"]
        deltas.each { |name, items| lines << "  #{name}  #{items.join(', ')}" unless items.empty? }
        if assertion_order
          lines << "  明示型の順序  #{assertion_order.first.inspect} → #{assertion_order.last.inspect}"
        end
        added_negatives.each { |prop, value| lines << "  :#{prop} の #{value.inspect} を否定" }
        removed_negatives.each { |prop, value| lines << "  :#{prop} の #{value.inspect} の否定を撤回" }
        changed_properties.each do |name, pair|
          labels = pair.map { |value| value.equal?(UNSET) ? "未設定" : value.inspect }
          lines << "  :#{name}  #{labels.join(' → ')}"
        end
        changed_fact_sources.each do |key, (old, current)|
          lines << "  #{key.inspect} の出典  #{old.inspect} → #{current.inspect}"
        end
        lines.join("\n")
      end
    end

    # 追加・削除だけなら順序変更に数えない。
    def self.order_change(left, right)
      return if left == right || (left & right) == (right & left)

      [left.freeze, right.freeze].freeze
    end

    private

    def pair_changes(old, current)
      [(current - old).freeze, (old - current).freeze]
    end
  end
end
