# frozen_string_literal: true

module Onto
  module Axioms
    # オブジェクトプロパティの値に課す条件。匿名式に Ruby の定数や個体の型を割り当てない。
    module Filler
      module_function

      def restriction?(type)
        counted?(type) || type.is_a?(Universal) || type.is_a?(DeniedRestriction)
      end

      RESTRICTIONS = %i[some_values_from all_values_from all_values_from_not
                        min_cardinality max_cardinality exact_cardinality not_restriction].freeze

      def restriction_key?(key)
        key.is_a?(Array) && RESTRICTIONS.include?(key.first)
      end

      def normalize(type)
        type.is_a?(ClassExpression) ? type : Onto.name!(type)
      end

      def condition?(type)
        restriction?(type) || type.is_a?(HasValue) || type.is_a?(DataValuesFrom) || type.is_a?(DataCardinality)
      end

      def operand_type(type)
        condition?(type) ? type : normalize(type)
      end

      # 式内の制約は複数の参照経路を持てる。単一経路の依存索引は使わない。
      def mixed?(type)
        case type
        when CompoundExpression then type.names.any? { |part| condition?(part) || mixed?(part) }
        when ComplementOf then condition?(type.name) || mixed?(type.name)
        when SomeValuesFrom, Cardinality then mixed?(scope(type))
        when Universal then mixed?(type.target)
        else false
        end
      end

      def validate!(schema, type)
        return schema.ancestors_of(type) if type.is_a?(Symbol)

        type.validate!(schema)
        type.freeze
      end

      def key(type)
        type.is_a?(Symbol) ? type : type.schema_key
      end

      def describe(key)
        case key
        in [:has_value, prop, value, *]
          literal = value.is_a?(String) ? JSON.generate(value) : value.inspect
          "「:#{prop} に #{literal} がある」という条件"
        in [:data_some_values_from | :data_all_values_from => kind, prop, type, low, high]
          scope = kind == :data_some_values_from ? "いずれか" : "すべて"
          unit = type == :string ? "文字" : ""
          limits = [low && "#{low}#{unit}以上", high && "#{high}#{unit}以下"].compact
          "「:#{prop} の#{scope}が #{limits.join('かつ')}」という条件"
        in [:not_restriction, inner] then "「#{describe(inner)}を満たさない」という条件"
        in [:some_values_from, prop, inner] if restriction_key?(inner)
          "「:#{prop} に#{describe(inner)}を満たす個体が存在する」という条件"
        in [:some_values_from, prop, required] then "「:#{prop} に #{describe(required)} が存在する」という条件"
        in [:all_values_from, prop, inner] if restriction_key?(inner)
          "「:#{prop} の全要素が#{describe(inner)}を満たす」という条件"
        in [:all_values_from, prop, required] then "「:#{prop} の全要素が #{describe(required)} に属する」という条件"
        in [:all_values_from_not, prop, forbidden] then "「:#{prop} の全要素が :#{forbidden} と排他的」という条件"
        in [:data_min_cardinality | :data_max_cardinality | :data_exact_cardinality => kind, prop, count]
          size = { data_min_cardinality: "最低", data_max_cardinality: "最大", data_exact_cardinality: "ちょうど" }
          "「:#{prop} の異なる値が#{size.fetch(kind)} #{count} 個」という条件"
        in [:min_cardinality | :max_cardinality | :exact_cardinality => kind, prop, count, *scope]
          values = scope.empty? ? ":#{prop} の値" : counted_values(":#{prop}", scope.first)
          size = case kind
                 when :min_cardinality then "#{count} 個以上"
                 when :max_cardinality then "#{count} 個以下"
                 else "ちょうど #{count} 個"
                 end
          "「#{values}が #{size}」という条件"
        in [:union_of, names] then names.map { |part| operand(part) }.join(" または ")
        in [:intersection_of, parts] then parts.map { |part| operand(part) }.join(" かつ ")
        in [:complement_of, name] then "#{operand(name)} の補集合"
        else ":#{key}"
        end
      end

      def operand(key)
        key.is_a?(Array) ? "（#{describe(key)}）" : describe(key)
      end

      def counted_values(scope, key)
        restriction_key?(key) ? "#{scope} のうち#{describe(key)}を満たす値" : "#{scope} のうち #{describe(key)} に属する値"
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
        when SomeValuesFrom, Universal, Cardinality, DeniedRestriction, HasValue, DataValuesFrom, DataCardinality
          type.refutation(ctx, id)
        when ClassExpression then type.exclusion(ctx, id)
        else
          ctx.exclusion_evidence(id, type) if ctx.disjoint_from?(id, type)
        end
      end

      # 必要な下限や上限を別の条件へ引き継げる包含関係だけを判定する。
      def covers?(schema, general, specific)
        return true unless general
        return true if general.is_a?(MinCardinality) && general.minimum.zero?
        return false unless specific
        return true if general.equal?(specific)
        if general.is_a?(UnionOf) && condition?(specific)
          return general.names.any? { |part| covers?(schema, part, specific) }
        end
        return disjoint?(schema, general.original, specific) if general.is_a?(DeniedRestriction)
        if counted?(general) || counted?(specific)
          return false unless counted?(general) && counted?(specific)

          # 下限は広い範囲へ、上限は狭い範囲へ引き継げる。厳密個数には両方が必要。
          lower = minimum(general)
          upper = maximum(general)
          return false if lower.positive? && (minimum(specific) < lower || !includes_scope?(schema, general, specific))

          return true unless upper

          limit = maximum(specific)
          return !limit.nil? && limit <= upper && includes_scope?(schema, specific, general)
        end
        if general.is_a?(Universal) || specific.is_a?(Universal)
          # 上位プロパティの全値を制限すれば、下位の全値も同じ制限を満たす。
          return general.is_a?(Universal) && specific.is_a?(Universal) &&
                 schema.super_properties_of(general.prop).include?(specific.prop) &&
                 specific.implies?(schema, general.scope)
        end
        return true if key(general) == key(specific)
        return specific.names.all? { |part| covers?(schema, general, part) } if specific.is_a?(UnionOf)
        return general.names.all? { |part| covers?(schema, part, specific) } if general.is_a?(IntersectionOf)
        return true if specific.is_a?(IntersectionOf) && specific.names.any? { |part| covers?(schema, general, part) }
        return true if general.is_a?(UnionOf) && general.names.any? { |part| covers?(schema, part, specific) }
        return disjoint?(schema, specific, general.name) if general.is_a?(ComplementOf)
        if specific.is_a?(ComplementOf) && specific.name.is_a?(ComplementOf)
          return covers?(schema, general, specific.name.name)
        end

        general.is_a?(Symbol) && specific.is_a?(Symbol) && schema.ancestors_of(specific).include?(general)
      end

      def disjoint?(schema, left, right)
        return covers?(schema, left.original, right) if left.is_a?(DeniedRestriction)
        return covers?(schema, right.original, left) if right.is_a?(DeniedRestriction)
        if counted?(left) && counted?(right)
          return exceeds?(schema, left, right) || exceeds?(schema, right, left)
        end
        # 存在条件は別々の値で満たせるが、全称条件は必要な値すべてに適用される。
        if left.is_a?(Universal) && counted?(right)
          return minimum(right).positive? && !scope(right).nil? &&
                 schema.super_properties_of(right.prop).include?(left.prop) && left.excludes?(schema, scope(right))
        end
        return disjoint?(schema, right, left) if right.is_a?(Universal) && counted?(left)
        return false if restriction?(left) || restriction?(right)

        return left.names.all? { |name| disjoint?(schema, name, right) } if left.is_a?(UnionOf)
        return right.names.all? { |name| disjoint?(schema, left, name) } if right.is_a?(UnionOf)
        return true if left.is_a?(IntersectionOf) && left.names.any? { |part| disjoint?(schema, part, right) }
        return true if right.is_a?(IntersectionOf) && right.names.any? { |part| disjoint?(schema, left, part) }
        return covers?(schema, left.name, right) if left.is_a?(ComplementOf)
        return covers?(schema, right.name, left) if right.is_a?(ComplementOf)

        left.is_a?(Symbol) && right.is_a?(Symbol) && schema.concepts_disjoint?(left, right)
      end

      # 存在制約は同じ対象についての下限 1 として比較できる。
      def counted?(rule) = rule.is_a?(Cardinality) || rule.is_a?(SomeValuesFrom)
      def minimum(rule)
        return 1 if rule.is_a?(SomeValuesFrom)

        rule.respond_to?(:minimum) ? rule.minimum : 0
      end

      def maximum(rule) = rule.respond_to?(:maximum) ? rule.maximum : nil
      def scope(rule) = rule.is_a?(SomeValuesFrom) ? rule.required : rule.qualifier

      def includes_scope?(schema, wide, narrow)
        schema.super_properties_of(narrow.prop).include?(wide.prop) && covers?(schema, scope(wide), scope(narrow))
      end

      def exceeds?(schema, lower, upper)
        limit = maximum(upper)
        !limit.nil? && minimum(lower) > limit && includes_scope?(schema, upper, lower)
      end
    end
  end
end
