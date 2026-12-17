# frozen_string_literal: true

module Onto
  module Axioms
    class SomeValuesFrom
      attr_reader :prop, :required

      def initialize(prop, required)
        @prop = Onto.name!(prop)
        @required = required.is_a?(SomeValuesFrom) ? required : Filler.normalize(required)
        freeze
      end

      def validate!(schema)
        schema.object_property!(@prop)
        Filler.validate!(schema, @required)
      end

      def type_dependencies
        [@prop]
      end

      def dependency_path
        @required.is_a?(SomeValuesFrom) ? [@prop, *@required.dependency_path] : [@prop]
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

      def requirement(membership)
        Evidence.new(:some_values_from, membership.subject, @prop, Filler.key(@required), [membership])
      end

      def imposed_on(value, facts)
        Evidence.new(:nested_some, value, @prop, Filler.key(@required), facts)
      end

      # 既知の値が条件に合わないだけでは反例にならない。
      def refutation(ctx, id)
        limit = ctx.upper_bound(id, @prop, 0, qualifier: @required)
        Evidence.new(:impossible_some, id, @prop, Filler.key(@required), [limit]) if limit
      end

      # 閉鎖された候補のうち、存在条件を満たせる個体が一つに限られる場合。
      def each_consequence(ctx, id, membership)
        return if witness(ctx, id)

        ctx.each_closed_bound(id, @prop, 1, @required) do |bound, candidates|
          next unless candidates.one? && ctx.records.key?(candidates.first)

          value = candidates.first
          next if Filler.matches?(ctx, value, @required)

          facts = [requirement(membership), bound]
          case @required
          when SomeValuesFrom then yield @required.imposed_on(value, facts)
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

        return [":#{@prop} に #{description} に属する既知の値がありません。"] unless @required.is_a?(SomeValuesFrom)

        details = values(ctx, id).uniq.map do |value|
          next ":#{value} は未登録です。" unless ctx.records.key?(value)

          failed = @required.refutation(ctx, value)
          failed ? failed.label : ":#{value} について #{description} は未確定です。"
        end
        [":#{@prop} で #{description} を満たす参照先があるかは未確定です。", *details]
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

        ctx.closed_lists(id, @prop).filter_map do |prop, candidates|
          if candidates.empty?
            "反例: :#{prop} は空の値集合で閉鎖されています。"
          elsif @required.is_a?(SomeValuesFrom)
            failures = candidates.map { |value| (known = ctx.registered_alias(value)) && @required.refutation(ctx, known) }
            if failures.all?
              "反例: 閉鎖された :#{prop} の全候補で存在条件が成立しません。#{failures.map(&:label).join}"
            end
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
          label = !@required.is_a?(SomeValuesFrom) && witness?(ctx, value) ? ":#{@prop} (所属: #{description})" : ":#{@prop}"
          %Q(  i_#{id} -->|"#{label}"| i_#{value}["#{value}"])
        end
        if @required.is_a?(SomeValuesFrom)
          satisfied = satisfied?(ctx, id)
          values(ctx, id).uniq.each do |value|
            next unless ctx.records.key?(value)
            next if satisfied && !witness?(ctx, value)

            lines.concat(@required.to_mermaid_lines(ctx, value, target))
          end
        end
        if !witness(ctx, id) && (facts = guaranteed_by(ctx, id, target))
          facts.each do |fact|
            if %i[upper_bound nested_some same_some].include?(fact.kind)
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
        ctx.minimum_evidence(id, @prop, 1, @required, except: except)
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
