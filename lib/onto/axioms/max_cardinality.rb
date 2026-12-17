# frozen_string_literal: true

module Onto
  module Axioms
    class MaxCardinality
      attr_reader :prop, :maximum

      def initialize(prop, maximum)
        @prop = Onto.name!(prop)
        unless maximum.is_a?(Integer) && maximum >= 0
          raise ArgumentError, "最大個数は 0 以上の整数で指定してください"
        end

        @maximum = maximum
        @overflow = MinCardinality.new(@prop, maximum + 1)
        freeze
      end

      def validate!(schema)
        schema.object_property!(@prop)
      end

      def type_dependencies = [@prop]
      def schema_key = [:max_cardinality, @prop, @maximum]

      def satisfied?(ctx, id)
        !ctx.upper_bound(id, @prop, @maximum).nil?
      end

      def evidence(ctx, id)
        limit = ctx.upper_bound(id, @prop, @maximum)
        Evidence.new(:max_cardinality, id, @prop, @maximum, [limit])
      end

      def contradictions(ctx, id)
        return [] unless @overflow.satisfied?(ctx, id)

        ["反例: :#{@prop} に異なる値が #{@maximum + 1} 個以上あり、上限 #{@maximum} 個を超えます。"]
      end

      def explain_failure(ctx, id)
        return [] if satisfied?(ctx, id)

        reasons = contradictions(ctx, id)
        return reasons unless reasons.empty?

        [":#{@prop} が #{@maximum} 個以下であることは未確定です。閉鎖または上限の根拠が必要です。"]
      end

      def to_turtle_expr
        %Q([ a owl:Restriction ; owl:onProperty :#{@prop} ; owl:maxCardinality "#{@maximum}"^^xsd:nonNegativeInteger ])
      end

      def to_mermaid_lines(ctx, id, target)
        limit = ctx.upper_bound(id, @prop, @maximum, except: target)
        if limit
          [%Q(  i_#{id} --> bound_#{id}_#{@prop}_#{@maximum}["#{limit.label}"])]
        else
          explain_failure(ctx, id).map { |msg| %Q(  i_#{id} -.->|"#{msg}"| c_#{target}) }
        end
      end
    end
  end
end
