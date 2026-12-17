# frozen_string_literal: true

module Onto
  module Axioms
    # オブジェクトプロパティの値に課す条件。匿名式に Ruby の定数や個体の型を割り当てない。
    module Filler
      module_function

      def normalize(type)
        type.is_a?(UnionOf) || type.is_a?(ComplementOf) ? type : Onto.name!(type)
      end

      def validate!(schema, type)
        type.is_a?(Symbol) ? schema.ancestors_of(type) : type.validate!(schema)
      end

      def key(type)
        type.is_a?(Symbol) ? type : type.schema_key
      end

      def describe(key)
        case key
        in [:union_of, names] then names.map(&:inspect).join(" または ")
        in [:complement_of, name] then ":#{name} の補集合"
        else ":#{key}"
        end
      end

      def turtle(type)
        type.is_a?(Symbol) ? ":#{type}" : type.to_turtle_expr
      end

      def matches?(ctx, id, type)
        type.is_a?(Symbol) ? ctx.instance_of?(id, type) : type.satisfied?(ctx, id)
      end

      def proof(ctx, id, type)
        type.is_a?(Symbol) ? ctx.evidence(id, type) : type.evidence(ctx, id)
      end

      def exclusion(ctx, id, type)
        case type
        when UnionOf
          return unless type.names.all? { |name| ctx.disjoint_from?(id, name) }

          facts = type.names.map { |name| ctx.exclusion_evidence(id, name) }
          Evidence.new(:not_union, id, :not_a, type.names, facts)
        when ComplementOf
          ctx.evidence(id, type.name) if ctx.instance_of?(id, type.name)
        else
          ctx.exclusion_evidence(id, type) if ctx.disjoint_from?(id, type)
        end
      end

      # 必要な下限や上限を別の条件へ引き継げる包含関係だけを判定する。
      def covers?(schema, general, specific)
        return true unless general
        return false unless specific
        if specific.is_a?(UnionOf)
          return specific.names.all? { |name| covers?(schema, general, name) }
        end
        if specific.is_a?(ComplementOf)
          return general.is_a?(ComplementOf) && schema.ancestors_of(general.name).include?(specific.name)
        end

        case general
        when UnionOf then general.names.any? { |name| schema.ancestors_of(specific).include?(name) }
        when ComplementOf then schema.concepts_disjoint?(specific, general.name)
        else schema.ancestors_of(specific).include?(general)
        end
      end

      def disjoint?(schema, left, right)
        return left.names.all? { |name| disjoint?(schema, name, right) } if left.is_a?(UnionOf)
        return right.names.all? { |name| disjoint?(schema, left, name) } if right.is_a?(UnionOf)
        return covers?(schema, left.name, right) if left.is_a?(ComplementOf)
        return covers?(schema, right.name, left) if right.is_a?(ComplementOf)

        schema.concepts_disjoint?(left, right)
      end
    end
  end
end
