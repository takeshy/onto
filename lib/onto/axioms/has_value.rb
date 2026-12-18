# frozen_string_literal: true

module Onto
  module Axioms
    class HasValue
      include Contradictions

      attr_reader :prop, :candidates

      def initialize(prop, value, include_narrower: false)
        @prop = Onto.name!(prop)
        @value = value.is_a?(String) ? String.new(value).freeze : value
        @include_narrower = include_narrower
      end

      # 参照先のプロパティと語彙は定義がすべて揃ってから解決する。
      def validate!(schema)
        return if @schema.equal?(schema)

        @match = ValueMatch.new(schema, @prop, @value, include_narrower: @include_narrower)
        @candidates = @match.candidates.freeze
        @value = @match.expected
        @schema = schema
      end

      def type_dependencies
        reference ? @schema.super_properties_of(@prop) : []
      end

      def reference = @match.property.object? ? @value : nil

      def schema_key
        key = [:has_value, @prop, @value]
        key << { include_narrower: true, candidates: @candidates&.sort&.freeze }.freeze if @include_narrower
        key.freeze
      end

      def satisfied?(ctx, id)
        !@match.witness(ctx, id).nil?
      end

      # 下位語を含む選択肢が複数ある場合、どれか一つを選ぶことはできない。
      def each_required_value(ctx, id, membership)
        return unless @candidates.size == 1
        return if satisfied?(ctx, id)

        yield Evidence.new(:required_value, id, @prop, @value, [membership])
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

      def each_violation(ctx, id)
        failure = refutation(ctx, id)
        yield failure.label, failure if failure
      end

      def refutation(ctx, id)
        denial = ctx.denial_evidence(id, self)
        return denial if denial

        if (negative = ctx.negative_property_proof(id, @prop, @value))
          return negative unless @include_narrower

          negatives = @candidates.map { |value| ctx.negative_property_proof(id, @prop, value) }
          return Evidence.new(:excluded_candidates, id, @prop, @value, negatives) if negatives.all?
        end
        if @match.property.literal? && !satisfied?(ctx, id)
          limits = ctx.data_bounds(id, @prop)
          known = Array(ctx.property_value(id, @prop)).uniq
          if limits.upper && known.size >= limits.upper
            facts = limits.upper_proofs + known.map { |v| ctx.value_evidence(id, @prop, v) }
            return Evidence.new(:data_limit, id, @prop, @value, facts)
          end
        end
        if %i[integer string].include?(@match.property.type)
          ctx.each_data_requirement(id, @prop) do |rule, proof|
            next if rule.some? || rule.range.include?(@value)

            return Evidence.new(:forbidden_value, id, @prop, @value, [proof])
          end
          source = ctx.requirement_source(id) do |rule|
            rule.is_a?(DataValuesFrom) && !rule.some? && rule.prop == @prop && !rule.range.include?(@value)
          end
          return Evidence.new(:forbidden_value, id, @prop, @value, [ctx.evidence(id, source)]) if source
        end
        return unless @match.property.object?

        proof = direct_refutation(ctx, id, @prop, @value)
        return proof if proof

        # 逆向きの辺を仮定して直接の制約に反するかを調べる。逆関係を再帰しない。
        owner = ctx.registered_alias(@value)
        return unless owner

        type_dependencies.each do |name|
          reverse = @schema.inverses[name]
          reverse ||= name if @schema.property!(name).symmetric
          next unless reverse

          denial = direct_refutation(ctx, owner, reverse, id)
          next unless denial

          facts = [denial]
          facts << ctx.identity_evidence(@value, owner) if owner != @value
          kind = reverse == name ? :negative_symmetric : :negative_inverse
          proof = Evidence.new(kind, id, name, @value, facts)
          return name == @prop ? proof : Evidence.new(:negative_sub_property, id, @prop, @value, [proof])
        end
        nil
      end

      private def direct_refutation(ctx, id, property, value)
        # 全称制約の中の has_value が同じ辺の反証を再び要求することがある。
        # その経路だけを未確定として打ち切る。凍結した Snapshot に探索状態を置かない。
        active = Thread.current[:onto_refuting_edges] ||= {}
        key = [ctx.object_id, id, property, value]
        return if active.key?(key)

        active[key] = true
        begin
          refute_edge(ctx, id, property, value)
        ensure
          active.delete(key)
          Thread.current[:onto_refuting_edges] = nil if active.empty?
        end
      end

      private def refute_edge(ctx, id, property, value)
        limit = ctx.required_upper_bound(id, property, 0)
        return Evidence.new(:impossible_value, id, property, value, [limit]) if limit

        full = ctx.reference_limit(id, property, value)
        return full if full

        # 一覧が開いていても、要求する個体が全称制約に反すれば追加できない。
        if (known = ctx.registered_alias(value))
          ctx.each_universal(id) do |rule, source|
            next unless @schema.super_properties_of(property).include?(rule.prop)
            excluded = Filler.exclusion(ctx, known, rule.scope)
            next unless excluded

            facts = [source, excluded]
            facts << ctx.identity_evidence(value, known) if known != value
            return Evidence.new(:forbidden_reference, id, property, value, facts)
          end
        end

        ctx.closed_lists(id, property) do |prop, listed, owner|
          facts = [ctx.closure_evidence(owner, prop)]
          facts << ctx.identity_evidence(id, owner) if id != owner
          distinct = listed.all? do |candidate|
            difference = ctx.difference_evidence(candidate, value)
            next false unless difference

            facts << ctx.value_evidence(owner, prop, candidate) << difference
          end
          return Evidence.new(:impossible_value, id, property, value, facts) if distinct
        end
        nil
      end

      def to_turtle_expr
        terms = @candidates.map do |value|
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
