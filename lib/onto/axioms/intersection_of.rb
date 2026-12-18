# frozen_string_literal: true

module Onto
  module Axioms
    class IntersectionOf < CompoundExpression
      def satisfied?(ctx, id)
        @names.all? { |part| Filler.matches?(ctx, id, part) }
      end

      def evidence(ctx, id, except: nil)
        return unless satisfied?(ctx, id)

        facts = @names.map { |part| Filler.proof(ctx, id, part) }
        Evidence.new(:intersection_of, id, :type, @keys, facts)
      end

      # 排他的な二条件を要求する積集合には、未知の個体も所属できない。
      def incompatibility(schema)
        @names.combination(2) do |left, right|
          next unless Filler.disjoint?(schema, left, right)

          return Evidence.new(:incompatible_classes, Filler.key(left), :disjoint_with, Filler.key(right))
        end
        nil
      end

      # 一つの反例で積集合全体を否定できる。条件が未確定なだけでは否定しない。
      def exclusion(ctx, id)
        @names.each do |part|
          proof = Filler.exclusion(ctx, id, part)
          return Evidence.new(:not_intersection, id, :not_a, @keys, [proof]) if proof
        end
        proof = incompatibility(ctx.schema)
        return Evidence.new(:not_intersection, id, :not_a, @keys, [proof]) if proof

        # 同じ積集合で要求する辺が、同時に要求する全称条件に反する場合。
        @names.grep(HasValue).each do |edge|
          next unless edge.reference && (known = ctx.registered_alias(edge.reference))

          @names.grep(Universal).each do |all|
            next unless all.scope.is_a?(Symbol) && ctx.schema.super_properties_of(edge.prop).include?(all.prop)
            next unless (excluded = Filler.exclusion(ctx, known, all.scope))

            facts = [excluded]
            facts << ctx.identity_evidence(edge.reference, known) if edge.reference != known
            return Evidence.new(:not_intersection, id, :not_a, @keys, facts)
          end
        end

        ctx.expression_evidence(id, [:complement_of, schema_key])
      end

      def each_violation(ctx, id)
        proof = exclusion(ctx, id)
        return unless proof

        yield "反例: :#{id} は積集合 #{Filler.describe(schema_key)} に属せません。", proof
      end

      def explain_failure(ctx, id)
        return [] if satisfied?(ctx, id)
        proof = exclusion(ctx, id)
        return [proof.label] if proof

        @names.filter_map do |part|
          next if Filler.matches?(ctx, id, part)

          ":#{id} の #{Filler.describe(Filler.key(part))} への所属は未確定です。"
        end
      end

      def require_true(ctx, id, membership, &block)
        @names.each { |part| impose(ctx, id, part, :type, :intersection_member, [membership], &block) }
      end

      def require_false(ctx, id, facts, &block)
        # ¬(A ∧ B) は ¬A と ¬B の両方を意味しない。残りがすべて成立した場合だけ絞る。
        impose(ctx, id, self, :not_a, nil, facts, &block)
        known, rest = @names.partition { |part| Filler.matches?(ctx, id, part) }
        return unless rest.one?

        reasons = facts + known.map { |part| Filler.proof(ctx, id, part) }
        impose(ctx, id, rest.first, :not_a, :intersection_branch_excluded, reasons, &block)
      end

      private

      def kind = :intersection_of
      def owl_predicate = "intersectionOf"

      def refutation(ctx, id, owner)
        proof = exclusion(ctx, id)
        Evidence.new(:intersection_excluded, id, :not_a, owner, [proof]) if proof
      end
    end
  end
end
