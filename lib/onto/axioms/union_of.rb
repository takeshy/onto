# frozen_string_literal: true

module Onto
  module Axioms
    class UnionOf < ClassExpression
      attr_reader :names

      def initialize(*names)
        @names = names.map { |name| Onto.name!(name) }.uniq.sort.freeze
        raise ArgumentError, "union_of には異なる概念が 2 個以上必要です" if @names.size < 2

        freeze
      end

      def validate!(schema) = @names.each { |name| schema.ancestors_of(name) }
      def schema_key = [:union_of, @names].freeze

      def satisfied?(ctx, id)
        !source(ctx, id).nil?
      end

      def evidence(ctx, id, except: nil)
        facts = source(ctx, id, except: except)
        Evidence.new(:union_of, id, :type, @names, facts) if facts
      end

      def contradictions(ctx, id)
        return [] unless @names.all? { |name| ctx.disjoint_from?(id, name) }

        ["反例: :#{id} は和集合の候補 #{@names.map(&:inspect).join('、')} のどれにも属せません。"]
      end

      def explain_failure(ctx, id)
        return [] if satisfied?(ctx, id)

        errors = contradictions(ctx, id)
        return errors unless errors.empty?

        @names.map do |name|
          ctx.disjoint_from?(id, name) ? ":#{name} は候補から除外されます。" : ":#{name} への所属は未確定です。"
        end
      end

      def to_turtle_expr
        "[ a owl:Class ; owl:unionOf ( #{@names.map { |name| ":#{name}" }.join(' ')} ) ]"
      end

      private

      def source(ctx, id, except: nil)
        member = @names.find { |name| ctx.instance_of?(id, name) }
        return [ctx.evidence(id, member)] if member

        # より狭い和集合への所属だけで、どの枝かを決めずに証明できる。
        ctx.types_map.fetch(id).each do |type|
          next if type == except

          ctx.schema.concepts.fetch(type).requirements.each do |rule|
            next unless rule.is_a?(UnionOf)

            outside = rule.names.reject { |name| @names.any? { |t| ctx.schema.ancestors_of(name).include?(t) } }
            next if outside.size == rule.names.size || !outside.all? { |name| ctx.disjoint_from?(id, name) }

            return [ctx.evidence(id, type), *outside.map { |name| ctx.exclusion_evidence(id, name) }]
          end
        end
        nil
      end

      def refutation(ctx, id, owner)
        return unless @names.all? { |name| ctx.disjoint_from?(id, name) }

        facts = @names.map { |name| ctx.exclusion_evidence(id, name) }
        Evidence.new(:union_excluded, id, :not_a, owner, facts)
      end

      def require_true(ctx, id, membership)
        return if @names.any? { |name| ctx.instance_of?(id, name) }

        excluded, possible = @names.partition { |name| ctx.disjoint_from?(id, name) }
        return if possible.empty?

        common = possible.map { |name| ctx.schema.ancestors_of(name) }.reduce(:&)
        facts = [membership, *excluded.map { |name| ctx.exclusion_evidence(id, name) }]
        common.each do |name|
          next if ctx.instance_of?(id, name)

          kind = possible.one? && name == possible.first ? :union_member : :union_ancestor
          yield Evidence.new(kind, id, :type, name, facts)
        end

        # 排他関係がどの枝でも成り立つときは、枝を選ばずに非所属を証明できる。
        return if possible.one?

        forbidden = possible.map { |name| disjoint_targets(ctx.schema, name) }
        forbidden.flat_map(&:to_a).uniq.each do |target|
          ancestors = ctx.schema.ancestors_of(target)
          next unless forbidden.all? { |types| types.intersect?(ancestors) }
          next if ctx.disjoint_from?(id, target)

          yield Evidence.new(:union_disjoint, id, :not_a, target, facts)
        end
      end

      def disjoint_targets(schema, name)
        ancestors = schema.ancestors_of(name)
        schema.disjoint_pairs.each_with_object(Set.new) do |(left, right), targets|
          targets << right if ancestors.include?(left)
          targets << left if ancestors.include?(right)
        end
      end

      def require_false(ctx, id, facts)
        @names.each do |name|
          next if ctx.disjoint_from?(id, name)

          yield Evidence.new(:union_branch_excluded, id, :not_a, name, facts)
        end
      end
    end
  end
end
