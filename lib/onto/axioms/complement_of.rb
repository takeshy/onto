# frozen_string_literal: true

module Onto
  module Axioms
    class ComplementOf < ClassExpression
      attr_reader :name

      def initialize(name)
        @name = Onto.name!(name)
        freeze
      end

      def validate!(schema) = schema.ancestors_of(@name)
      def schema_key = [:complement_of, @name].freeze
      def satisfied?(ctx, id) = ctx.disjoint_from?(id, @name)

      def evidence(ctx, id, except: nil)
        return unless satisfied?(ctx, id)

        Evidence.new(:complement_of, id, :not_a, @name, [ctx.exclusion_evidence(id, @name)])
      end

      def each_violation(ctx, id)
        return unless ctx.instance_of?(id, @name)

        yield "反例: :#{id} は :#{@name} に属するため、その補集合には属せません。", ctx.evidence(id, @name)
      end

      def explain_failure(ctx, id)
        return [] if satisfied?(ctx, id)

        reasons = contradictions(ctx, id)
        reasons.empty? ? [":#{id} が :#{@name} に属さないかは未確定です。"] : reasons
      end

      def to_turtle_expr = "[ a owl:Class ; owl:complementOf :#{@name} ]"

      private

      def refutation(ctx, id, owner)
        return unless ctx.instance_of?(id, @name)

        Evidence.new(:complement_excluded, id, :not_a, owner, [ctx.evidence(id, @name)])
      end

      def require_true(ctx, id, membership)
        return if ctx.disjoint_from?(id, @name)

        yield Evidence.new(:complement_excluded, id, :not_a, @name, [membership])
      end

      def require_false(ctx, id, facts)
        return if ctx.instance_of?(id, @name)

        yield Evidence.new(:double_negation, id, :type, @name, facts)
      end
    end
  end
end
