# frozen_string_literal: true

module Onto
  module Axioms
    class SomeValuesFrom
      def initialize(prop, required)
        @prop = Onto.name!(prop)
        @required = Onto.name!(required)
        freeze
      end

      def validate!(schema)
        schema.object_property!(@prop)
        schema.ancestors_of(@required)
      end

      def type_dependencies
        [@prop]
      end

      def schema_key
        [:some_values_from, @prop, @required].freeze
      end

      def satisfied?(ctx, id)
        !witness(ctx, id).nil?
      end

      def evidence(ctx, id)
        value = witness(ctx, id)
        fact = ctx.value_evidence(id, @prop, value, [ctx.evidence(value, @required)])
        Evidence.new(:some_values_from, id, @prop, @required, [fact])
      end

      def explain_failure(ctx, id)
        return [] if satisfied?(ctx, id)

        reasons = contradictions(ctx, id)
        return reasons unless reasons.empty?

        [":#{@prop} に :#{@required} に属する既知の値がありません。"]
      end

      def contradictions(ctx, id)
        return [] unless ctx.records.fetch(id).closed?(@prop)

        candidates = Array(ctx.records.fetch(id).props[@prop])
        return ["反例: :#{@prop} は空の値集合で閉鎖されています。"] if candidates.empty?

        if candidates.all? { |value| ctx.records.key?(value) && ctx.disjoint_from?(value, @required) }
          ["反例: 閉鎖された :#{@prop} のすべての値が :#{@required} と排他的です。"]
        else
          []
        end
      end

      def to_turtle_expr
        "[ a owl:Restriction ; owl:onProperty :#{@prop} ; owl:someValuesFrom :#{@required} ]"
      end

      def to_mermaid_lines(ctx, id, target)
        lines = values(ctx, id).map do |value|
          label = witness?(ctx, value) ? ":#{@prop} (所属: :#{@required})" : ":#{@prop}"
          %Q(  i_#{id} -->|"#{label}"| i_#{value}["#{value}"])
        end
        explain_failure(ctx, id).each do |message|
          lines << %Q(  i_#{id} -.->|"#{message}"| c_#{target})
        end
        lines
      end

      private

      def values(ctx, id)
        Array(ctx.property_value(id, @prop))
      end

      def witness?(ctx, value)
        ctx.records.key?(value) && ctx.instance_of?(value, @required)
      end

      def witness(ctx, id)
        values(ctx, id).find { |value| witness?(ctx, value) }
      end
    end
  end
end
