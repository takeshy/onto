# frozen_string_literal: true

module Onto
  module Axioms
    class SomeValuesFrom
      attr_reader :prop, :required

      def initialize(prop, required)
        @prop = Onto.name!(prop)
        @required = Filler.normalize(required)
        freeze
      end

      def validate!(schema)
        schema.object_property!(@prop)
        Filler.validate!(schema, @required)
      end

      def type_dependencies
        [@prop]
      end

      def schema_key
        [:some_values_from, @prop, Filler.key(@required)].freeze
      end

      def satisfied?(ctx, id)
        !witness(ctx, id).nil? || !guaranteed_by(ctx, id).nil?
      end

      def evidence(ctx, id)
        value = witness(ctx, id)
        facts = if value
                  [ctx.value_evidence(id, @prop, value, [Filler.proof(ctx, value, @required)])]
                else
                  guaranteed_by(ctx, id)
                end
        Evidence.new(:some_values_from, id, @prop, Filler.key(@required), facts)
      end

      # 閉鎖された候補のうち、存在条件を満たせる個体が一つに限られる場合。
      def each_consequence(ctx, id, membership)
        return if witness(ctx, id)

        ctx.each_closed_bound(id, @prop, 1, @required) do |bound, candidates|
          next unless candidates.one? && ctx.records.key?(candidates.first)

          value = candidates.first
          next if Filler.matches?(ctx, value, @required)

          facts = [Evidence.new(:some_values_from, id, @prop, Filler.key(@required), [membership]), bound]
          case @required
          when UnionOf then yield Evidence.new(:required_union, value, :union, @required.names, facts)
          when ComplementOf then yield Evidence.new(:required_exclusion, value, :not_a, @required.name, facts)
          else yield Evidence.new(:required_member, value, :type, @required, facts)
          end
        end
      end

      def explain_failure(ctx, id)
        return [] if satisfied?(ctx, id)

        reasons = contradictions(ctx, id)
        return reasons unless reasons.empty?

        [":#{@prop} に #{description} に属する既知の値がありません。"]
      end

      def contradictions(ctx, id)
        supers = ctx.schema.super_properties_of(@prop)
        source = ctx.requirement_source(id) do |rule|
          next false unless rule.is_a?(Universal) && supers.include?(rule.prop)

          rule.excludes?(ctx.schema, @required)
        end
        if source
          return ["反例: :#{source} の全称制約により :#{@prop} に #{description} を含められません。"]
        end

        limit = ctx.required_upper_bound(id, @prop, 0, qualifier: @required)
        return ["反例: #{limit.label}"] if limit
        if @required.is_a?(UnionOf) && @required.names.all? { |name| ctx.required_upper_bound(id, @prop, 0, qualifier: name) }
          return ["反例: :#{@prop} で #{description} の全候補が禁止されています。"]
        end

        ctx.closed_lists(id, @prop).filter_map do |prop, candidates|
          if candidates.empty?
            "反例: :#{prop} は空の値集合で閉鎖されています。"
          elsif candidates.all? { |value| (known = ctx.registered_alias(value)) && Filler.exclusion(ctx, known, @required) }
            "反例: 閉鎖された :#{prop} のすべての値が #{description} と排他的です。"
          end
        end
      end

      def to_turtle_expr
        "[ a owl:Restriction ; owl:onProperty :#{@prop} ; owl:someValuesFrom #{Filler.turtle(@required)} ]"
      end

      def to_mermaid_lines(ctx, id, target)
        lines = values(ctx, id).map do |value|
          label = witness?(ctx, value) ? ":#{@prop} (所属: #{description})" : ":#{@prop}"
          %Q(  i_#{id} -->|"#{label}"| i_#{value}["#{value}"])
        end
        if !witness(ctx, id) && (facts = guaranteed_by(ctx, id, target))
          facts.each do |fact|
            if fact.kind == :upper_bound
              lines << %Q(  i_#{id} -.->|"#{Exporters::Mermaid.escape(fact.label)}"| c_#{target})
            else
              lines << %Q(  i_#{id} -->|":#{@prop} の存在条件の根拠"| c_#{fact.object}["#{fact.object}"])
            end
          end
        end
        explain_failure(ctx, id).each do |message|
          lines << %Q(  i_#{id} -.->|"#{message}"| c_#{target})
        end
        lines
      end

      private

      def description = Filler.describe(Filler.key(@required))

      def guaranteed_by(ctx, id, except = nil)
        direct = ctx.minimum_source(id, @prop, 1, @required, except: except)
        return [ctx.evidence(id, direct)] if direct

        # 参照先の ID が不明でも、存在と全称条件を別々の型が保証できる。
        exists = ctx.minimum_source(id, @prop, 1, nil, except: except)
        return unless exists

        supers = ctx.schema.super_properties_of(@prop)
        all = ctx.requirement_source(id, except: except) do |rule|
          rule.is_a?(Universal) && supers.include?(rule.prop) && rule.implies?(ctx.schema, @required)
        end
        return [exists, all].uniq.map { |type| ctx.evidence(id, type) } if all

        narrowed_union(ctx, id, except)
      end

      def narrowed_union(ctx, id, except)
        ctx.types_map.fetch(id).each do |type|
          next if type == except

          ctx.schema.concepts.fetch(type).requirements.each do |rule|
            next unless rule.is_a?(SomeValuesFrom) && rule.required.is_a?(UnionOf)
            next unless ctx.schema.super_properties_of(rule.prop).include?(@prop)

            outside = rule.required.names.reject { |name| Filler.covers?(ctx.schema, @required, name) }
            next if outside.size == rule.required.names.size

            limits = outside.map { |name| ctx.required_upper_bound(id, rule.prop, 0, qualifier: name, except: except) }
            return [ctx.evidence(id, type), *limits] if limits.all?
          end
        end
        nil
      end

      def values(ctx, id)
        Array(ctx.property_value(id, @prop))
      end

      def witness?(ctx, value)
        ctx.records.key?(value) && Filler.matches?(ctx, value, @required)
      end

      def witness(ctx, id)
        values(ctx, id).find { |value| witness?(ctx, value) }
      end
    end
  end
end
