# frozen_string_literal: true

module Onto
  module Axioms
    class HasValue
      def initialize(prop, value, include_narrower: false)
        @prop = Onto.name!(prop)
        @value = value.is_a?(String) ? String.new(value).freeze : value
        @include_narrower = include_narrower
      end

      # 参照先のプロパティと語彙は定義がすべて揃ってから解決する。
      def validate!(schema)
        return if @schema.equal?(schema)

        @match = ValueMatch.new(schema, @prop, @value, include_narrower: @include_narrower)
        @value = @match.expected
        @schema = schema
      end

      def type_dependencies
        []
      end

      def schema_key
        key = [:has_value, @prop, @value]
        key << { include_narrower: true, candidates: @match.candidates.sort.freeze }.freeze if @include_narrower
        key.freeze
      end

      def satisfied?(ctx, id)
        !@match.witness(ctx, id).nil?
      end

      # 下位語を含む選択肢が複数ある場合、どれか一つを選ぶことはできない。
      def required_value(ctx, id, membership)
        return unless @match.candidates.size == 1
        return if satisfied?(ctx, id)

        Evidence.new(:required_value, id, @prop, @value, [membership])
      end

      def evidence(ctx, id)
        value = @match.witness(ctx, id)
        premises = [ctx.value_evidence(id, @prop, value)]
        @match.each_step(value) do |child, parent|
          premises << Evidence.new(:broader, child, :broader, parent)
        end
        Evidence.new(@include_narrower ? :has_term : :has_value, id, @prop, @value, premises)
      end

      def explain_failure(ctx, id)
        return [] if satisfied?(ctx, id)

        reasons = contradictions(ctx, id)
        return reasons unless reasons.empty?

        expected = @include_narrower ? ":#{@value} またはその下位語" : @value.inspect
        [":#{@prop} に #{expected} が含まれるか未確定です。"]
      end

      def contradictions(ctx, id)
        if %i[integer string].include?(@match.property.type)
          source = ctx.requirement_source(id) do |rule|
            rule.is_a?(DataValuesFrom) && !rule.some? && rule.prop == @prop && !rule.range.include?(@value)
          end
          return ["反例: :#{source} の全称制約により :#{@prop} に #{@value.inspect} を含められません。"] if source
        end
        return [] unless @match.property.object?

        limit = ctx.required_upper_bound(id, @prop, 0)
        return ["反例: #{limit.label}"] if limit

        ctx.closed_lists(id, @prop).filter_map do |prop, listed|
          if listed.empty?
            "反例: :#{prop} は空の値集合で閉鎖されています。"
          elsif listed.all? { |candidate| ctx.different?(candidate, @value) }
            "反例: 閉鎖された :#{prop} のすべての値が :#{@value} と別個体です。"
          end
        end
      end

      def to_turtle_expr
        terms = @match.candidates.map do |value|
          Exporters::Turtle.property_value(@schema, @match.property, value)
        end
        restriction = if terms.one?
                        "owl:hasValue #{terms.first}"
                      else
                        "owl:someValuesFrom [ a owl:Class ; owl:oneOf ( #{terms.join(' ')} ) ]"
                      end
        "[ a owl:Restriction ; owl:onProperty :#{@prop} ; #{restriction} ]"
      end

      def to_mermaid_lines(ctx, id, target)
        value = @match.witness(ctx, id)
        message = if value.nil?
                    explain_failure(ctx, id).first
                  else
                    path = [value.inspect]
                    @match.each_step(value) { |_, parent| path << parent.inspect }
                    ":#{@prop} に一致 (#{path.join(' → ')})"
                  end
        [%Q(  i_#{id} -.->|"#{Exporters::Mermaid.escape(message)}"| c_#{target})]
      end
    end
  end
end
