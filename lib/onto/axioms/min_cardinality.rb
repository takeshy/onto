# frozen_string_literal: true

module Onto
  module Axioms
    class MinCardinality
      include Cardinality
      attr_reader :minimum

      Witnesses = Data.define(:values, :conflict)
      private_constant :Witnesses

      def initialize(prop, minimum, **options)
        initialize_scope(prop, **options)
        unless minimum.is_a?(Integer) && minimum >= 0
          raise ArgumentError, "最小個数は 0 以上の整数で指定してください"
        end

        @minimum = minimum
        freeze
      end

      def satisfied?(ctx, id)
        !witnesses(ctx, matching_values(ctx, id)).nil? || !guaranteed_by(ctx, id).nil?
      end

      def evidence(ctx, id)
        witness_evidence(ctx, id, matching_values(ctx, id)) || proof_for(id, guaranteed_by(ctx, id))
      end

      # 上限に達したときの非所属の証明にも、同じ相異性検査を使う。
      def witness_evidence(ctx, id, candidates)
        proof = witnesses(ctx, candidates)
        return unless proof

        # 全員の同一視が矛盾するだけでは、特定の二者の相異性は保証できない。
        yield proof.values if block_given? && !proof.conflict
        premises = proof.values.map { |value| matching_evidence(ctx, id, value) }
        if proof.conflict
          premises << proof.conflict
        else
          proof.values.combination(2) { |left, right| premises << ctx.difference_evidence(left, right) }
        end
        proof_for(id, premises)
      end

      def explain_failure(ctx, id)
        return [] if satisfied?(ctx, id)

        failure(ctx, id)
      end

      # 必要数と閉鎖された候補の数が等しいときだけ、全候補の所属と相異性が確定する。
      def each_consequence(ctx, id, membership)
        return unless @minimum.positive?

        threshold = @qualifier.is_a?(Universal) ? Float::INFINITY : @minimum
        ctx.each_candidate_bound(id, @prop, threshold, @qualifier) do |limit, candidates|
          if candidates.size > @minimum
            @qualifier.each_common_consequence(ctx, candidates, [proof_for(id, [membership]), limit]) do |proof|
              yield proof, @qualifier.target
            end
            next
          end
          next unless candidates.size == @minimum

          reasons = [proof_for(id, [membership]), limit]
          candidates.each do |value|
            next unless @qualifier && ctx.records.key?(value)
            next if Filler.matches?(ctx, value, @qualifier)

            if Filler.restriction?(@qualifier)
              yield @qualifier.imposed_on(value, reasons), @qualifier
            elsif @qualifier.is_a?(ClassExpression)
              yield @qualifier.imposed_on(value, reasons, :count), @qualifier
            else
              yield Evidence.new(:required_member, value, :type, @qualifier, reasons)
            end
          end
          candidates.combination(2) do |a, b|
            next if ctx.different?(a, b)

            yield Evidence.new(:count_difference, a, :different_from, b, reasons)
          end
        end
      end

      def each_violation(ctx, id)
        limit = violation(ctx, id)
        return unless limit

        yield "反例: #{limit.label} #{description}に必要な #{@minimum} 個に届きません。", limit
      end

      def to_mermaid_lines(ctx, id, target)
        candidates = matching_values(ctx, id)
        proof = witnesses(ctx, candidates)
        lines = candidates.map do |value|
          %Q(  i_#{id} -->|"#{description}"| i_#{value}["#{value}"])
        end
        if proof&.conflict
          lines << %Q(  i_#{id} -->|"#{proof.conflict.label}"| c_#{target})
        elsif proof
          proof.values.combination(2) do |left, right|
            lines << %Q(  i_#{left} ---|"別個体"| i_#{right})
          end
        elsif (facts = guaranteed_by(ctx, id, target))
          facts.each do |fact|
            if %i[upper_bound disjoint_minimum outside_minimum combined_minimum property_minimum range_minimum
                  remaining_minimum filled_total filled_union nested_some same_some nested_all same_all
                  nested_count same_count exact_witness].include?(fact.kind)
              lines << %Q(  i_#{id} -.->|"#{Exporters::Mermaid.escape(fact.label)}"| c_#{target})
            else
              lines << %Q(  i_#{id} -->|"#{description} が #{@minimum} 個以上"| c_#{fact.object}["#{fact.object}"])
            end
          end
        else
          failure(ctx, id).each do |message|
            lines << %Q(  i_#{id} -.->|"#{message}"| c_#{target})
          end
        end
        lines.concat(nested_lines(ctx, id, target, proof&.values))
      end

      private

      def violation(ctx, id)
        ctx.upper_bound(id, @prop, @minimum - 1, qualifier: @qualifier)
      end

      def kind = :min_cardinality
      def count = @minimum
      def plain_predicate = "minCardinality"
      def qualified_predicate = "minQualifiedCardinality"

      def guaranteed_by(ctx, id, except = nil)
        facts = ctx.minimum_evidence(id, @prop, @minimum, @qualifier, except: except)
        return facts if facts || !@qualifier.is_a?(ExactCardinality)

        @qualifier.existence_evidence(ctx, id, @prop, minimum: @minimum, except: except)
      end

      def failure(ctx, id)
        reasons = contradictions(ctx, id)
        return reasons unless reasons.empty?

        if @qualifier
          return ["#{description}が互いに異なる #{@minimum} 個以上あるかは未確定です。", *unknown_types(ctx, id)]
        end

        [":#{@prop} に互いに異なる #{@minimum} 個の値があることは未確定です。"]
      end

      # 候補は選んだ値のすべてと相異性が確認できる値に絞る。
      def witnesses(ctx, values)
        if @minimum == 2
          values.combination(2) do |left, right|
            return Witnesses.new([left, right], nil) if ctx.different?(left, right)
          end
          # 特定の二者を区別できなくても全員が同一ではあり得ない場合がある。
          conflict = ctx.coincidence_conflict(values) if values.size > 2
          return conflict && Witnesses.new(values, conflict)
        end

        pending = [[[], values]]
        until pending.empty?
          chosen, candidates = pending.pop
          needed = @minimum - chosen.size
          return Witnesses.new(chosen, nil) if needed.zero?
          next if candidates.size < needed

          first, *rest = candidates
          return Witnesses.new(chosen + [first], nil) if needed == 1

          pending << [chosen, rest] if rest.size >= needed
          compatible = rest.select { |value| ctx.different?(first, value) }
          pending << [chosen + [first], compatible] if compatible.size >= needed - 1
        end
        nil
      end
    end
  end
end
