# frozen_string_literal: true

module Onto
  class Repairs
    # 全試行の Snapshot は保持せず、各理由の件数と最初の具体例を残す。
    class Diagnostics
      LABELS = {
        missing_fact: "保護対象が未登録", protected_fact: "明示事実を保護", protected_source: "出典を保護",
        not_permitted: "撤回の許可範囲外", missing_subject: "追加先が未登録", already_present: "追加済み",
        superset: "採用案を含む組", blocked: "追加には先に撤回が必要", inconsistent: "論理矛盾",
        projection: "投影できない", contract: "契約・保護条件に違反", validation: "業務検証に違反"
      }.freeze
      attr_reader :excluded, :rejected, :examples, :eligible_count, :stop_reason, :inference_counts

      def initialize
        @excluded = Hash.new(0)
        @rejected = Hash.new(0)
        @examples = {}
        @inference_counts = { full: 0, incremental: 0 }
      end

      def inferred(snapshot)
        @inference_counts[snapshot.incremental? ? :incremental : :full] += 1
      end

      def exclude(reason, edit)
        @excluded[reason] += 1
        @examples[reason] ||= [edit.id, edit.field, edit.value].inspect.freeze
        true
      end

      def reject(reason)
        @rejected[reason] += 1
        @examples[reason] ||= yield.freeze if block_given?
      end

      def finish(eligible_count, stop_reason)
        @eligible_count, @stop_reason = eligible_count, stop_reason
        @excluded.freeze
        @rejected.freeze
        @examples.freeze
        @inference_counts.freeze
        freeze
      end

      def lines
        (@excluded.to_a + @rejected.to_a).map do |kind, count|
          [LABELS.fetch(kind), "#{count} 件", @examples[kind]].compact.join("  ")
        end
      end
    end

    def explain_failure
      return if resolved? || !candidates.empty?

      lines = ["指定した範囲で修正候補が見つかりませんでした。"]
      lines.concat(conflicts.map(&:message)).concat(violations.map(&:message)).concat(@method_hints)
      lines << @goal.permissions if @goal
      lines.concat(diagnostics.lines)
      lines << "対象の編集 #{diagnostics.eligible_count} 件、最大 #{@options[:max_changes]} 件の組、試行 #{trials} 件（上限 #{@options[:max_trials]} 件）"
      lines << case diagnostics.stop_reason
               when :max_trials then "試行上限に達しました。未探索の組があります。"
               when :no_edits then "試せる編集がありません。"
               else "指定した編集数の範囲で探索を終えました。"
               end
      lines.join("\n")
    end

    private

    def method_hints(snapshot)
      return [] unless snapshot

      violations.flat_map do |v|
        next [] unless v.rule == :responds_to && v.value == false

        snapshot.schema.concepts.filter_map do |name, meta|
          next unless meta.mod.public_method_defined?(v.property, false)

          snapshot.explain_not(v.id, name).freeze
        end
      end.uniq
    end
  end
end
