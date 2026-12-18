# frozen_string_literal: true

module Onto
  class Repairs
    # 順位や列挙順が変わっても、追加・撤回する明示事実の組が同じ候補だけを照合する。
    class Recheck
      attr_reader :previous, :report, :candidate, :status, :diff, :missing_sources, :input_diff

      def initialize(previous, report, missing_sources, input_diff)
        @previous, @report = previous, report
        @input_diff = input_diff
        @missing_sources = missing_sources.sort.freeze
        @status = match
        @diff = previous.snapshot.diff(candidate.snapshot) if matched?
        freeze
      end

      def matched? = status == :matched

      def apply_to(world, validate: nil, strict_methods: false, ensure_contract: nil, confirmed_by: nil)
        raise ArgumentError, explain unless matched?

        report.apply_to(world, candidate, validate: validate, strict_methods: strict_methods,
                         ensure_contract: ensure_contract, confirmed_by: confirmed_by)
      end

      def explain
        lines = [summary]
        input = input_diff.explain
        output = diff&.explain
        lines << "探索時からの入力の変更\n#{input}" unless input.empty?
        lines << "修正後の差分\n#{output}" if output && !output.empty? && output != input
        lines.join("\n")
      end

      private

      def summary
        case status
        when :missing_sources then "探索条件の出典が未登録です。#{missing_sources.inspect}"
        when :resolved then "現在の World は探索の条件を満たしています。"
        when :truncated then "探索上限に達し、同じ修正案を確認できませんでした。"
        when :not_found then "現在の探索条件で同じ修正案は見つかりませんでした。"
        when :matched
          lines = [candidate.explain]
          if previous.sources != candidate.sources
            lines << "撤回する事実の出典  #{previous.sources.inspect} → #{candidate.sources.inspect}"
          end
          lines.concat(candidate.violations.map(&:message)).join("\n")
        end
      end

      def match
        return :missing_sources unless missing_sources.empty?
        return :resolved if report.resolved?

        edits = previous.edits.to_set
        @candidate = report.candidates.find { |item| item.edits.to_set == edits }
        return :matched if candidate

        report.truncated? ? :truncated : :not_found
      end
    end
  end
end
