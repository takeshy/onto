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

      def satisfied?(ctx, id)
        @bounds.all? { |bound| bound.satisfied?(ctx, id) }
      end

      def evidence(ctx, id)
        proof_for(id, @bounds.map { |bound| bound.evidence(ctx, id) })
      end

      def contradictions(ctx, id)
        @bounds.flat_map { |bound| bound.contradictions(ctx, id) }
      end

      def explain_failure(ctx, id)
        @bounds.flat_map { |bound| bound.explain_failure(ctx, id) }.uniq
      end

      def to_mermaid_lines(ctx, id, target)
        @bounds.flat_map { |bound| bound.to_mermaid_lines(ctx, id, target) }
      end

      private

      def kind = :exact_cardinality
      def count = @minimum
      def plain_predicate = "cardinality"
      def qualified_predicate = "qualifiedCardinality"
    end
  end
end
