# frozen_string_literal: true

module Onto
  module Axioms
    class SomeValuesFrom
      attr_reader :prop, :required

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
        !witness(ctx, id).nil? || !guaranteed_by(ctx, id).nil?
      end

      def evidence(ctx, id)
        value = witness(ctx, id)
        fact = if value
                 ctx.value_evidence(id, @prop, value, [ctx.evidence(value, @required)])
               else
                 ctx.evidence(id, guaranteed_by(ctx, id))
               end
        Evidence.new(:some_values_from, id, @prop, @required, [fact])
      end

      def explain_failure(ctx, id)
        return [] if satisfied?(ctx, id)

        reasons = contradictions(ctx, id)
        return reasons unless reasons.empty?

        [":#{@prop} に :#{@required} に属する既知の値がありません。"]
      end

      def contradictions(ctx, id)
        supers = ctx.schema.super_properties_of(@prop)
        source = ctx.requirement_source(id) do |rule|
          next false unless rule.is_a?(Universal) && supers.include?(rule.prop)

          if rule.is_a?(AllValuesFromNot)
            ctx.schema.ancestors_of(@required).include?(rule.target)
          else
            ctx.schema.concepts_disjoint?(@required, rule.target)
          end
        end
        if source
          return ["反例: :#{source} の全称制約により :#{@prop} に :#{@required} を含められません。"]
        end

        limit = ctx.required_upper_bound(id, @prop, 0)
        return ["反例: #{limit.label}"] if limit

        ctx.closed_lists(id, @prop).filter_map do |prop, candidates|
          if candidates.empty?
            "反例: :#{prop} は空の値集合で閉鎖されています。"
          elsif candidates.all? { |value| (known = ctx.registered_alias(value)) && ctx.disjoint_from?(known, @required) }
            "反例: 閉鎖された :#{prop} のすべての値が :#{@required} と排他的です。"
          end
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
        if !witness(ctx, id) && (source = guaranteed_by(ctx, id, target))
          lines << %Q(  i_#{id} -->|":#{@prop} の存在を保証"| c_#{source}["#{source}"])
        end
        explain_failure(ctx, id).each do |message|
          lines << %Q(  i_#{id} -.->|"#{message}"| c_#{target})
        end
        lines
      end

      private

      def guaranteed_by(ctx, id, except = nil)
        ctx.requirement_source(id, except: except) do |rule|
          rule.is_a?(SomeValuesFrom) && ctx.schema.super_properties_of(rule.prop).include?(@prop) &&
            ctx.schema.ancestors_of(rule.required).include?(@required)
        end
      end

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
