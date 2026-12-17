# frozen_string_literal: true

module Onto
  module Axioms
    # 同じプロパティの全称条件はすべての値を制限する。存在条件ごとに証人は異なってよい。
    class DataValuesFrom
      attr_reader :prop, :range

      def initialize(quantifier, prop, **options)
        raise ArgumentError, "未対応の量化子です" unless %i[some all].include?(quantifier)

        @quantifier = quantifier
        @prop = Onto.name!(prop)
        @range = DataRange.new(options)
        freeze
      end

      def validate!(schema)
        return if schema.property!(@prop).type == @range.type

        raise ArgumentError, ":#{@prop} の範囲条件には :#{@range.type} プロパティが必要です"
      end

      def some? = @quantifier == :some
      def type_dependencies = []
      def schema_key = [kind, @prop, @range.type, @range.interval.lower, @range.interval.upper]

      def satisfied?(ctx, id)
        !proof(ctx, id).nil?
      end

      def evidence(ctx, id)
        proof(ctx, id)
      end

      def requirement(membership)
        Evidence.new(kind, membership.subject, @prop, @range.facets, [membership])
      end

      # 全称条件で絞っても候補が複数あれば、特定の値を作らない。
      def required_value(ctx, id, membership)
        return unless some?
        return if witness(ctx, id)

        all, = restrictions(ctx, id)
        value = @range.unique_value(allowed(all).intersect(@range.interval))
        return if value.nil?

        facts = [requirement(membership), *premises(ctx, id, all)]
        Evidence.new(:range_value, id, @prop, value, facts)
      end

      def contradictions(ctx, id)
        all, some = restrictions(ctx, id)
        bounds = allowed(all).intersect(@range.interval)
        if some?
          return [] unless bounds.empty?

          return ["反例: :#{@prop} の全称制約と「#{description}」を同時に満たす値がありません。"]
        end

        errors = values(ctx, id).filter_map do |value|
          "反例: :#{@prop} の #{value.inspect} は「#{description}」の範囲外です。" unless @range.include?(value)
        end
        some.each do |type, rule|
          next unless bounds.intersect(rule.range.interval).empty?

          errors << "反例: :#{@prop} の「#{description}」は :#{type} が必要とする「#{rule.description}」と両立しません。"
        end
        errors
      end

      def explain_failure(ctx, id)
        return [] if satisfied?(ctx, id)

        errors = contradictions(ctx, id)
        return errors unless errors.empty?

        if some?
          known = values(ctx, id)
          reason = known.empty? ? "値が未入力です。" : "既知の値 #{known.inspect} は範囲外です。"
          [":#{@prop} に「#{description}」の値があるかは未確定です。#{reason}"]
        else
          [":#{@prop} の全値が「#{description}」かは未確定です。既知の値だけでは全称条件を証明できません。"]
        end
      end

      def to_turtle_expr
        predicate = some? ? "someValuesFrom" : "allValuesFrom"
        "[ a owl:Restriction ; owl:onProperty :#{@prop} ; owl:#{predicate} #{@range.to_turtle_expr} ]"
      end

      def to_mermaid_lines(ctx, id, target)
        evidence = proof(ctx, id, except: target)
        messages = if evidence
                     [evidence.label, *evidence.premises.map(&:label)]
                   else
                     explain_failure(ctx, id)
                   end
        messages.map { |message| %Q(  i_#{id} -.->|"#{Exporters::Mermaid.escape(message)}"| c_#{target}) }
      end

      def description = DataRange.describe(@range.facets)

      private

      def kind = some? ? :data_some_values_from : :data_all_values_from

      def values(ctx, id)
        Array(ctx.property_value(id, @prop))
      end

      def witness(ctx, id)
        values(ctx, id).find { |value| @range.include?(value) }
      end

      def restrictions(ctx, id, except: nil)
        all, some = [], []
        ctx.types_map.fetch(id).each do |type|
          next if type == except

          ctx.schema.concepts.fetch(type).requirements.each do |rule|
            next unless rule.is_a?(DataValuesFrom) && rule.prop == @prop

            (rule.some? ? some : all) << [type, rule]
          end
        end
        [all, some]
      end

      def allowed(all)
        all.reduce(@range.unrestricted) { |bounds, (_, rule)| bounds.intersect(rule.range.interval) }
      end

      def premises(ctx, id, rules)
        rules.map { |type, rule| rule.requirement(ctx.evidence(id, type)) }
      end

      def proof(ctx, id, except: nil)
        if some? && (value = witness(ctx, id))
          return Evidence.new(kind, id, @prop, @range.facets, [ctx.value_evidence(id, @prop, value)])
        end

        all, some = restrictions(ctx, id, except: except)
        bounds = allowed(all)
        if some?
          source = some.find do |_, rule|
            possible = bounds.intersect(rule.range.interval)
            !possible.empty? && @range.interval.covers?(possible)
          end
          return unless source

          all << source
        else
          return unless @range.interval.covers?(bounds)
        end
        Evidence.new(kind, id, @prop, @range.facets, premises(ctx, id, all))
      end
    end
  end
end
