# frozen_string_literal: true

module Onto
  module Axioms
    class ComplementOf < ClassExpression
      attr_reader :name, :schema_key

      def initialize(name)
        @name = Filler.operand_type(name)
        @schema_key = [:complement_of, Filler.key(@name)].freeze
        freeze unless Filler.mixed?(self)
      end

      def validate!(schema)
        Filler.validate!(schema, @name)
        @schema_key = [:complement_of, Filler.key(@name)].freeze unless frozen?
        freeze
      end
      def satisfied?(ctx, id) = !Filler.exclusion(ctx, id, @name).nil?

      def evidence(ctx, id, except: nil)
        proof = Filler.exclusion(ctx, id, @name)
        Evidence.new(:complement_of, id, :not_a, @schema_key.last, [proof]) if proof
      end

      def exclusion(ctx, id)
        Filler.proof(ctx, id, @name) if Filler.matches?(ctx, id, @name)
      end

      def each_violation(ctx, id)
        proof = exclusion(ctx, id)
        return unless proof

        yield "反例: :#{id} は #{Filler.describe(@schema_key.last)} に属するため、その補集合には属せません。", proof
      end

      def explain_failure(ctx, id)
        return [] if satisfied?(ctx, id)

        reasons = contradictions(ctx, id)
        reasons.empty? ? [":#{id} が #{Filler.describe(@schema_key.last)} に属さないかは未確定です。"] : reasons
      end

      def to_turtle_expr = "[ a owl:Class ; owl:complementOf #{Filler.turtle(@name)} ]"

      def require_true(ctx, id, membership, &block)
        if @name.is_a?(Symbol) || Filler.condition?(@name)
          impose(ctx, id, @name, :not_a, :complement_excluded, [membership], &block)
        else
          @name.require_false(ctx, id, [membership], &block)
        end
      end

      def require_false(ctx, id, facts, &block)
        impose(ctx, id, @name, :type, :double_negation, facts, &block)
      end

      private

      def refutation(ctx, id, owner)
        proof = exclusion(ctx, id)
        Evidence.new(:complement_excluded, id, :not_a, owner, [proof]) if proof
      end
    end
  end
end
