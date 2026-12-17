# frozen_string_literal: true

module Onto
  module Axioms
    class AllValuesFromNot
      attr_reader :prop, :forbidden

      def initialize(prop, forbidden)
        @prop = Onto.name!(prop)
        @forbidden = Onto.name!(forbidden)
        freeze
      end

      def validate!(schema)
        schema.object_property!(@prop)
        schema.ancestors_of(@forbidden)
      end

      def type_dependencies
        [@prop]
      end

      # 所属済みの個体には全称制約が必要条件として働く。既知の値への適用には閉鎖不要。
      def each_exclusion(ctx, id, membership)
        Array(ctx.property_value(id, @prop)).each do |value|
          next unless ctx.records.key?(value)

          edge = ctx.value_evidence(id, @prop, value)
          yield value, @forbidden, Evidence.new(:excluded, value, :not_a, @forbidden, [membership, edge])
        end
      end

      def schema_key
        [:all_values_from_not, @prop, @forbidden].freeze
      end

      def satisfied?(ctx, id)
        each_failure(ctx, id) { return false }
        true
      end

      def explain_failure(ctx, id)
        each_failure(ctx, id).map { |_, message| message }
      end

      def evidence(ctx, id)
        premises = [Evidence.new(:closed, id, @prop, true)]
        Array(ctx.property_value(id, @prop)).uniq.each do |value|
          exclusion = ctx.exclusion_evidence(value, @forbidden)
          premises << ctx.value_evidence(id, @prop, value, [exclusion])
        end
        Evidence.new(:all_values_from_not, id, @prop, @forbidden, premises)
      end

      def to_turtle_expr
        "[ a owl:Restriction ; owl:onProperty :#{@prop} ; " \
          "owl:allValuesFrom [ a owl:Class ; owl:complementOf :#{@forbidden} ] ]"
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

      # 既にこの型に属する場合は、未閉鎖でも既知の反例と両立しない。
      def contradictions(ctx, id)
        counterexamples(ctx, id).map do |v|
          ":#{@prop} の値 :#{v} が禁止された :#{@forbidden} に属します。"
        end
      end

      def counterexamples(ctx, id)
        Array(ctx.property_value(id, @prop)).select do |v|
          ctx.records.key?(v) && ctx.instance_of?(v, @forbidden)
        end
      end

      private

      # 推論中は肯定的な証拠だけで成立を判定する。矛盾は不動点で別途調べる。
      def each_failure(ctx, id)
        return enum_for(__method__, ctx, id) unless block_given?

        rec = ctx.records.fetch(id)
        yield id, ":#{@prop} が未閉鎖です。" unless rec.closed?(@prop)
        Array(ctx.property_value(id, @prop)).each do |v|
          unless ctx.records.key?(v)
            yield v, ":#{@prop} の値 :#{v} は未登録です。"
            next
          end
          next if ctx.disjoint_from?(v, @forbidden)

          if ctx.instance_of?(v, @forbidden)
            yield v, "反例: :#{v} は :#{@forbidden} に属します。"
          else
            yield v, ":#{v} と :#{@forbidden} の排他性が未確定です。"
          end
        end
      end
    end
  end
end
