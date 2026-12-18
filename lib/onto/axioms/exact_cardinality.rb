# frozen_string_literal: true

module Onto
  module Axioms
    # 下限と上限は別々の証拠で成立してよい。
    class ExactCardinality
      include Cardinality
      attr_reader :minimum
      alias maximum minimum

      def initialize(prop, count, **options)
        initialize_scope(prop, **options)
        @bounds = [MinCardinality.new(prop, count, **options), MaxCardinality.new(prop, count, **options)].freeze
        @minimum = count
        freeze
      end

      def each_consequence(ctx, id, membership, &block)
        @bounds.each { |bound| bound.each_consequence(ctx, id, membership, &block) }
      end

      def saturation(ctx, id, value)
        @bounds.last.saturation(ctx, id, value)
      end

      def satisfied?(ctx, id)
        @bounds.all? { |bound| bound.satisfied?(ctx, id) }
      end

      def evidence(ctx, id)
        proof_for(id, @bounds.map { |bound| bound.evidence(ctx, id) })
      end

      def each_violation(ctx, id, &block)
        @bounds.each { |bound| bound.each_violation(ctx, id, &block) }
      end

      def explain_failure(ctx, id)
        @bounds.flat_map { |bound| bound.explain_failure(ctx, id) }.uniq
      end

      def to_mermaid_lines(ctx, id, target)
        @bounds.flat_map { |bound| bound.to_mermaid_lines(ctx, id, target) }
      end

      # どの参照先か特定できなくても、下限を満たすものがあり、
      # すべてが同じ上限に従えば、ちょうどその個数の参照先が存在する。
      def existence_evidence(ctx, id, outer, minimum: 1, except: nil)
        lower, upper = @bounds
        facts = ctx.minimum_evidence(id, outer, minimum, lower, except: except)
        if facts && (all = ctx.universal_evidence(id, AllValuesFrom.new(outer, upper), except: except))
          return [*facts, all].uniq
        end
        # 候補間の増分から保証できるのは一つだけ。別々の証人を仮定しない。
        return unless minimum == 1

        owner = ctx.closure_owner(id, outer)
        return unless owner

        candidates = Array(ctx.records.fetch(owner).props[outer]).uniq
        return if candidates.empty? || !candidates.all? { |value| ctx.records.key?(value) }

        unless facts
          known = candidates.find { |value| lower.satisfied?(ctx, value) }
          return unless known

          facts = [lower.evidence(ctx, known)]
        end
        steps = covering_steps(ctx, candidates, upper)
        return unless steps

        reasons = [*facts, ctx.closure_evidence(owner, outer)]
        reasons << ctx.identity_evidence(id, owner) if id != owner
        candidates.each { |value| reasons << ctx.value_evidence(owner, outer, value) }
        [Evidence.new(:exact_witness, id, outer, schema_key, reasons + steps)]
      end

      private

      # 個数が n 以下の候補から始め、増分が高々 1 の辺をたどる。
      # n 以上の候補に至る途中で必ず n になる。各候補の個数自体は確定しない。
      def covering_steps(ctx, candidates, upper)
        queue, pending = candidates.partition { |value| upper.satisfied?(ctx, value) }
        proofs = queue.map { |value| upper.evidence(ctx, value) }
        until queue.empty? || pending.empty?
          from = queue.shift
          known = Array(ctx.property_value(from, @prop))
          pending.delete_if do |to|
            owner = ctx.closure_owner(to, @prop)
            next false unless owner

            listed = Array(ctx.records.fetch(owner).props[@prop]).uniq
            next false if (listed - known).size > 1

            edges = [ctx.closure_evidence(owner, @prop)]
            edges << ctx.identity_evidence(to, owner) if to != owner
            listed.each { |v| edges << ctx.value_evidence(owner, @prop, v) }
            (listed & known).each { |v| edges << ctx.value_evidence(from, @prop, v) }
            proofs << Evidence.new(:count_step, from, @prop, to, edges)
            queue << to
            true
          end
        end
        proofs if pending.empty?
      end

      def violation(ctx, id)
        @bounds.each do |bound|
          proof = bound.refutation(ctx, id)
          return proof.premises.first if proof
        end
        nil
      end

      def kind = :exact_cardinality
      def count = @minimum
      def plain_predicate = "cardinality"
      def qualified_predicate = "qualifiedCardinality"
    end
  end
end
