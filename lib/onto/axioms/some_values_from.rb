# frozen_string_literal: true

module Onto
  module Axioms
    class SomeValuesFrom
      include Contradictions

      attr_reader :prop, :required

      def initialize(prop, required)
        @prop = Onto.name!(prop)
        @required = Filler.restriction?(required) ? required : Filler.normalize(required)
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
        Filler.restriction?(@required) ? [@prop, *@required.dependency_path] : [@prop]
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

      # 閉鎖から候補が一つに限られる場合と、全候補に同じ参照がある場合。
      def each_consequence(ctx, id, membership)
        return if witness(ctx, id)

        threshold = @required.is_a?(Universal) ? Float::INFINITY : 1
        ctx.each_closed_bound(id, @prop, threshold, @required) do |bound, candidates|
          if candidates.size > 1
            @required.each_common_consequence(ctx, candidates, [requirement(membership), bound]) do |proof|
              yield proof, @required.target
            end
            next
          end
          next unless candidates.one? && ctx.records.key?(candidates.first)

          value = candidates.first
          next if Filler.matches?(ctx, value, @required)

          facts = [requirement(membership), bound]
          case @required
          when SomeValuesFrom, Universal, Cardinality then yield @required.imposed_on(value, facts), @required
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

        return [":#{@prop} に #{description} に属する既知の値がありません。"] unless Filler.restriction?(@required)

        details = values(ctx, id).uniq.map do |value|
          next ":#{value} は未登録です。" unless ctx.records.key?(value)

          # 個々の候補の棄却と、存在条件全体の反例を区別する。
          if @required.refutation(ctx, value)
            ":#{value} は#{description}を満たせません。"
          elsif @required.is_a?(Universal) || @required.is_a?(Cardinality)
            ":#{value} の判定: #{@required.explain_failure(ctx, value).join}"
          else
            ":#{value} について#{description}は未確定です。"
          end
        end
        [":#{@prop} で#{description}を満たす参照先があるかは未確定です。", *details]
      end

      def each_violation(ctx, id)
        supers = ctx.schema.super_properties_of(@prop)
        ctx.types_map.fetch(id).each do |type|
          meta = ctx.schema.concepts.fetch(type)
          universal = meta.requirements.find do |rule|
            rule.is_a?(Universal) && supers.include?(rule.prop) && rule.excludes?(ctx.schema, @required)
          end
          next unless universal

          proof = universal.requirement_evidence(ctx.evidence(id, type), meta)
          yield "反例: :#{type} の全称制約により :#{@prop} に #{description} を含められません。", proof
          return
        end
        if (limit = ctx.required_upper_bound(id, @prop, 0, qualifier: @required))
          yield "反例: #{limit.label}", limit
          return
        end

        ctx.closed_lists(id, @prop) do |prop, candidates, owner|
          facts = [Evidence.new(:closed, owner, prop, true)]
          facts << ctx.identity_evidence(owner, id) if owner != id
          failures = candidates.map do |value|
            known = ctx.registered_alias(value)
            break unless known && (excluded = Filler.exclusion(ctx, known, @required))

            facts << ctx.value_evidence(owner, prop, value)
            facts << ctx.identity_evidence(value, known) if known != value
            facts << excluded
            excluded
          end
          next unless failures

          bound = Evidence.cardinality(:upper_bound, id, prop, 0, @required, facts)
          proof = Evidence.new(:impossible_some, id, @prop, Filler.key(@required), [bound])
          message = proof.label
          message += failures.map(&:label).join if Filler.restriction?(@required)
          yield message, proof
        end
      end

      def to_turtle_expr
        "[ a owl:Restriction ; owl:onProperty :#{@prop} ; owl:someValuesFrom #{Filler.turtle(@required)} ]"
      end

      def to_mermaid_lines(ctx, id, target)
        lines = values(ctx, id).map do |value|
          label = !Filler.restriction?(@required) && witness?(ctx, value) ? ":#{@prop} (所属: #{description})" : ":#{@prop}"
          %Q(  i_#{id} -->|"#{label}"| i_#{value}["#{value}"])
        end
        if Filler.restriction?(@required)
          satisfied = satisfied?(ctx, id)
          values(ctx, id).uniq.each do |value|
            next unless ctx.records.key?(value)
            next if satisfied && !witness?(ctx, value)

            lines.concat(@required.to_mermaid_lines(ctx, value, target))
          end
        end
        if !witness(ctx, id) && (facts = guaranteed_by(ctx, id, target))
          facts.each do |fact|
            if %i[upper_bound nested_some same_some nested_all same_all nested_count same_count exact_witness].include?(fact.kind)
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
        proof = ctx.minimum_evidence(id, @prop, 1, @required, except: except)
        return proof if proof || !@required.is_a?(ExactCardinality)

        @required.existence_evidence(ctx, id, @prop, except: except)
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
