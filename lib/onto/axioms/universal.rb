# frozen_string_literal: true

module Onto
  module Axioms
    class Universal
      attr_reader :prop, :target

      def initialize(prop, target)
        @prop = Onto.name!(prop)
        @target = Onto.name!(target)
        freeze
      end

      def validate!(schema)
        schema.object_property!(@prop)
        schema.ancestors_of(@target)
      end

      def type_dependencies
        [@prop]
      end

      def excludes?(schema, concept)
        if is_a?(AllValuesFromNot)
          schema.ancestors_of(concept).include?(@target)
        else
          schema.concepts_disjoint?(concept, @target)
        end
      end

      # 所属済みの個体には全称制約が必要条件として働く。既知の値への適用には閉鎖不要。
      def each_consequence(ctx, id, membership)
        Array(ctx.property_value(id, @prop)).uniq.each do |value|
          next unless ctx.records.key?(value)

          edge = ctx.value_evidence(id, @prop, value)
          yield consequence(value, [membership, edge])
        end
      end

      def schema_key
        [kind, @prop, @target].freeze
      end

      def satisfied?(ctx, id)
        each_failure(ctx, id) { return false }
        true
      end

      def explain_failure(ctx, id)
        each_failure(ctx, id).map { |_, message| message }
      end

      def evidence(ctx, id)
        owner = ctx.closure_owner(id, @prop)
        premises = [Evidence.new(:closed, owner, @prop, true)]
        premises << ctx.identity_evidence(id, owner) if owner != id
        Array(ctx.property_value(id, @prop)).uniq.each do |value|
          # 別名の型がこの全称条件から初めて分かる場合は、証明に自分自身を含めない。
          next unless ctx.records.key?(value) && matches?(ctx, value)

          premises << ctx.value_evidence(id, @prop, value, [value_proof(ctx, value)])
        end
        Evidence.new(kind, id, @prop, @target, premises)
      end

      def to_turtle_expr
        "[ a owl:Restriction ; owl:onProperty :#{@prop} ; owl:allValuesFrom #{filler} ]"
      end

      def to_mermaid_lines(ctx, id, target)
        lines = Array(ctx.property_value(id, @prop)).map do |v|
          %Q(  i_#{id} -->|":#{@prop}"| i_#{v}["#{v}"])
        end
        each_failure(ctx, id) do |source, message|
          lines << %Q(  i_#{source} -.->|"#{message}"| c_#{target})
        end
        lines
      end

      def conflict_with(ctx, owner, type, other)
        value = counterexamples(ctx, other).first
        return unless value

        facts = [ctx.evidence(owner, type), ctx.relation_evidence(other, @prop, value), counterexample_proof(ctx, value)]
        Evidence.new(conflict_kind, owner, @prop, @target, facts)
      end

      private

      def counterexamples(ctx, id)
        Array(ctx.property_value(id, @prop)).select do |value|
          ctx.records.key?(value) && counterexample?(ctx, value)
        end
      end

      # 推論中は肯定的な証拠だけで成立を判定する。矛盾は不動点で別途調べる。
      def each_failure(ctx, id)
        return enum_for(__method__, ctx, id) unless block_given?

        owner = ctx.closure_owner(id, @prop)
        yield id, ":#{@prop} が未閉鎖です。" unless owner
        # 閉鎖の上限は明示リスト。後から推論した辺は同じ候補への別名であり得る。
        # 全候補と別個体だと確定した場合は不動点で閉鎖違反を検出する。
        inferred = ctx.inferred_properties(owner)[@prop] if owner
        Array(ctx.property_value(owner || id, @prop)).each do |v|
          registered = ctx.registered_alias(v)
          unless registered
            next if inferred&.include?(v)

            yield v, ":#{@prop} の値 :#{v} は未登録です。"
            next
          end
          next if matches?(ctx, registered)

          refuted = counterexample?(ctx, registered)
          next if !refuted && inferred&.include?(v)

          yield v, failure(v, refuted)
        end
      end
    end
  end
end
