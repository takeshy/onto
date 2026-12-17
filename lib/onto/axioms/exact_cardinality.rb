# frozen_string_literal: true

module Onto
  module Axioms
    # 下限と上限は別々の証拠で成立してよい。
    class ExactCardinality
      attr_reader :prop, :minimum
      alias maximum minimum

      def initialize(prop, count)
        @bounds = [MinCardinality.new(prop, count), MaxCardinality.new(prop, count)].freeze
        @prop, @minimum = prop, count
        freeze
      end

      def validate!(schema)
        schema.object_property!(@prop)
      end

      def type_dependencies = [@prop]
      def schema_key = [:exact_cardinality, @prop, @minimum]

      def satisfied?(ctx, id)
        @bounds.all? { |bound| bound.satisfied?(ctx, id) }
      end

      def evidence(ctx, id)
        Evidence.new(:exact_cardinality, id, @prop, @minimum, @bounds.map { |bound| bound.evidence(ctx, id) })
      end

      def contradictions(ctx, id)
        @bounds.flat_map { |bound| bound.contradictions(ctx, id) }
      end

      def explain_failure(ctx, id)
        @bounds.flat_map { |bound| bound.explain_failure(ctx, id) }
      end

      def to_turtle_expr
        %Q([ a owl:Restriction ; owl:onProperty :#{@prop} ; owl:cardinality "#{@minimum}"^^xsd:nonNegativeInteger ])
      end

      def to_mermaid_lines(ctx, id, target)
        @bounds.flat_map { |bound| bound.to_mermaid_lines(ctx, id, target) }
      end
    end
  end
end
