# frozen_string_literal: true

module Onto
  class Diff
    STATUS_LABELS = { added: "追加", removed: "削除", changed: "変更" }.freeze
    private_constant :STATUS_LABELS

    attr_reader :changed_ids, :added_different_pairs, :removed_different_pairs
    attr_reader :added_identity_pairs, :removed_identity_pairs
    attr_reader :added_asserted_identity_pairs, :removed_asserted_identity_pairs
    attr_reader :changed_sources

    def initialize(before, after, comparison: nil)
      unless before.is_a?(Snapshot) && after.is_a?(Snapshot)
        raise ArgumentError, "比較には二つの Snapshot が必要です"
      end
      preview = comparison.is_a?(SchemaDiff) && comparison.before.equal?(before.schema) &&
                comparison.after.equal?(after.schema)
      unless before.schema.equal?(after.schema) || preview
        raise ArgumentError, "同じスキーマの Snapshot が必要です"
      end

      @after = after
      @changed_sources = (before.sources.keys | after.sources.keys).select do |id|
        before.sources[id] != after.sources[id]
      end.sort.freeze
      @added_different_pairs = (after.different_pairs - before.different_pairs).freeze
      @removed_different_pairs = (before.different_pairs - after.different_pairs).freeze
      @added_asserted_identity_pairs = (after.asserted_identity_pairs - before.asserted_identity_pairs).freeze
      @removed_asserted_identity_pairs = (before.asserted_identity_pairs - after.asserted_identity_pairs).freeze
      previous, current = before.identity_pairs, after.identity_pairs
      @added_identity_pairs = (current - previous).freeze
      @removed_identity_pairs = (previous - current).freeze
      ids = before.records.keys | after.records.keys
      index = EvidenceIndex.new
      @changes = ids.to_h { |id| [id, IndividualChange.new(before, after, id, index)] }.freeze
      @changed_ids = ids.select { |id| self[id].changed? }.freeze
      freeze
    end

    def [](id)
      @changes.fetch(id)
    end

    def empty?
      changed_ids.empty? && changed_sources.empty? && added_different_pairs.empty? && removed_different_pairs.empty? &&
        added_identity_pairs.empty? && removed_identity_pairs.empty? &&
        added_asserted_identity_pairs.empty? && removed_asserted_identity_pairs.empty?
    end

    def explain
      lines = []
      changed_sources.each { |source| lines << "出典 :#{source} の登録情報が変わりました" }
      added_different_pairs.each { |a, b| lines << ":#{a} と :#{b} の相異性を明示" }
      removed_different_pairs.each { |a, b| lines << ":#{a} と :#{b} の相異性の明示を撤回" }
      added_asserted_identity_pairs.each { |a, b| lines << ":#{a} と :#{b} の同一性を明示" }
      removed_asserted_identity_pairs.each { |a, b| lines << ":#{a} と :#{b} の同一性の明示を撤回" }
      added_identity_pairs.each { |a, b| lines << ":#{a} と :#{b} は同一個体と判明" }
      removed_identity_pairs.each { |a, b| lines << ":#{a} と :#{b} の同一性を導出できなくなりました" }
      changed_ids.each do |id|
        change = self[id]
        lines << ":#{id}（#{STATUS_LABELS.fetch(change.status)}）"
        change.changed_fact_sources.each do |key, (old, current)|
          lines << "  #{key.inspect} の出典  #{old.inspect} → #{current.inspect}"
        end
        change.changed_classifications.each do |type, (from, to)|
          lines << "  :#{type} の判定  #{from} → #{to}"
        end
        change.changed_evidence.each do |type|
          sources = change.changed_type_sources[type]
          detail = sources ? "  #{sources.first.inspect} → #{sources.last.inspect}" : ""
          lines << "  :#{type} の根拠が変わりました#{detail}"
        end
        change.changed_method_sources.each do |method, (old, current)|
          lines << "  #{method} の出典  #{old.inspect} → #{current.inspect}"
        end
        change.added_negatives.each { |prop, value| lines << "  :#{prop} の #{value.inspect} を否定" }
        change.removed_negatives.each { |prop, value| lines << "  :#{prop} の #{value.inspect} の否定を撤回" }
        change.changed_properties.each do |property, (old_value, new_value)|
          lines << "  :#{property}  #{old_value.inspect} → #{new_value.inspect}"
        end
        change.changed_inferred_properties.each do |property, (old_value, new_value)|
          lines << "  推論した :#{property}  #{old_value.inspect} → #{new_value.inspect}"
        end
        change.changed_method_owners.each do |method, (old_type, new_type)|
          lines << "  #{method} の提供元  :#{old_type} → :#{new_type}"
        end
        change.changed_method_conflicts.each do |method, pair|
          states = pair.map { |types| types ? types.map(&:inspect).join("、") : "なし" }
          lines << "  #{method} の競合  #{states.join(' → ')}"
        end
        change.deltas.each do |label, names|
          lines << "  #{label}  #{names.join(', ')}" unless names.empty?
        end
        next if change.status == :removed

        change.removed_types.each do |type|
          lines << @after.explain(id, type) if @after.schema.concepts.key?(type)
        end
      end
      lines.join("\n")
    end

    class IndividualChange
      attr_reader :changed_fact_sources
      attr_reader :changed_evidence, :changed_type_sources, :changed_method_sources
      attr_reader :added_negative_types, :removed_negative_types
      attr_reader :changed_classifications, :newly_refuted_types, :no_longer_refuted_types
      attr_reader :status, :added_types, :removed_types, :retained_types,
                  :added_methods, :removed_methods, :changed_method_owners, :changed_method_conflicts,
                  :changed_properties, :changed_inferred_properties, :added_assertions, :removed_assertions,
                  :closed_properties, :opened_properties, :added_negatives, :removed_negatives

      def initialize(before, after, id, index = EvidenceIndex.new)
        old_record = before.records[id]
        new_record = after.records[id]
        @changed_fact_sources = changed_values(old_record&.fact_sources || {}, new_record&.fact_sources || {})
        old_types = before.types_map[id].to_a
        new_types = after.types_map[id].to_a
        @added_types = (new_types - old_types).freeze
        @removed_types = (old_types - new_types).freeze
        @retained_types = (old_types & new_types).freeze
        old_negatives, new_negatives = old_record&.negative_assertions.to_a, new_record&.negative_assertions.to_a
        @added_negatives = (new_negatives - old_negatives).freeze
        @removed_negatives = (old_negatives - new_negatives).freeze
        @added_assertions = (new_record&.asserted_types.to_a - old_record&.asserted_types.to_a).freeze
        @removed_assertions = (old_record&.asserted_types.to_a - new_record&.asserted_types.to_a).freeze
        @added_negative_types = (new_record&.negative_types.to_a - old_record&.negative_types.to_a).freeze
        @removed_negative_types = (old_record&.negative_types.to_a - new_record&.negative_types.to_a).freeze
        @closed_properties = (new_record&.closed_properties.to_a - old_record&.closed_properties.to_a).freeze
        @opened_properties = (old_record&.closed_properties.to_a - new_record&.closed_properties.to_a).freeze
        @changed_properties = changed_values(old_record&.props || {}, new_record&.props || {})
        @changed_inferred_properties = changed_values(before.inferred_properties(id), after.inferred_properties(id))

        @changed_evidence = []
        @changed_type_sources = {}
        @changed_classifications = compare_classifications(before, after, id, index)
        @changed_evidence.freeze
        @changed_type_sources.freeze
        @newly_refuted_types = @changed_classifications.filter_map { |k, (_, to)| k if to == :refuted }.freeze
        @no_longer_refuted_types = @changed_classifications.filter_map { |k, (from, _)| k if from == :refuted }.freeze
        compare_methods(before, after, id)
        @status = status_for(old_record, new_record)
        freeze
      end

      def changed?
        status != :unchanged
      end

      def deltas
        {
          "明示した型" => added_assertions, "明示を撤回した型" => removed_assertions,
          "非所属を明示した型" => added_negative_types, "非所属を撤回した型" => removed_negative_types,
          "閉鎖" => closed_properties, "閉鎖を解除" => opened_properties,
          "追加された型" => added_types, "失われた型" => removed_types,
          "追加されたメソッド" => added_methods, "失われたメソッド" => removed_methods
        }
      end

      private

      def compare_classifications(before, after, id, index)
        return {}.freeze unless before.records.key?(id) && after.records.key?(id)

        old = before.known_classifications(id)
        current = after.known_classifications(id)
        (old.keys | current.keys).sort.each_with_object({}) do |type, changes|
          next unless before.schema.concepts.key?(type) && after.schema.concepts.key?(type)

          from, to = old.fetch(type, :unknown), current.fetch(type, :unknown)
          if from != to
            changes[type] = [from, to].freeze
            next
          end

          left, right = before.evidence(id, type), after.evidence(id, type)
          next if index.key(left) == index.key(right)

          @changed_evidence << type
          sources = [left.sources, right.sources]
          @changed_type_sources[type] = sources.freeze unless sources.first == sources.last
        end.freeze
      end

      def compare_methods(before, after, id)
        # 同じスキーマで所属する型が同じなら、概念の合成順も同じ。
        if before.schema.equal?(after.schema) && added_types.empty? && removed_types.empty? && changed_type_sources.empty?
          @added_methods = @removed_methods = [].freeze
          @changed_method_sources = @changed_method_owners = @changed_method_conflicts = {}.freeze
          return
        end

        previous = resolution(before, id)
        current = resolution(after, id)
        old_owners = previous&.owners || {}
        new_owners = current&.owners || {}
        @added_methods = (new_owners.keys - old_owners.keys).sort.freeze
        @removed_methods = (old_owners.keys - new_owners.keys).sort.freeze
        shared = old_owners.keys & new_owners.keys
        @changed_method_owners = changed_values(old_owners, new_owners, shared)
        @changed_method_sources = shared.each_with_object({}) do |method, changes|
          old = before.method_evidence(id, method).sources
          new_sources = after.method_evidence(id, method).sources
          changes[method] = [old, new_sources].freeze unless old == new_sources
        end.freeze
        @changed_method_conflicts = changed_values(previous&.conflicts || {}, current&.conflicts || {})
      end

      def resolution(snapshot, id)
        item = snapshot.individuals[id]
        MethodResolution.new(item, snapshot.schema) if item
      end

      def changed_values(before, after, keys = before.keys | after.keys)
        keys.each_with_object({}) do |key, changes|
          changes[key] = [before[key], after[key]].freeze unless before[key] == after[key]
        end.freeze
      end

      def status_for(old_record, new_record)
        return :added unless old_record
        return :removed unless new_record
        return :changed unless changed_fact_sources.empty?
        return :changed unless changed_classifications.empty? && changed_evidence.empty? && changed_method_sources.empty?
        return :changed unless added_types.empty? && removed_types.empty?
        return :changed unless added_methods.empty? && removed_methods.empty? &&
                               changed_method_owners.empty? && changed_method_conflicts.empty?
        return :changed unless old_record.asserted_types == new_record.asserted_types
        return :changed unless added_negative_types.empty? && removed_negative_types.empty?
        return :changed unless old_record.closed_properties == new_record.closed_properties
        return :changed unless added_negatives.empty? && removed_negatives.empty?

        changed_properties.empty? && changed_inferred_properties.empty? ? :unchanged : :changed
      end
    end
  end
end
