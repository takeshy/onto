# frozen_string_literal: true

module Onto
  # 同じ主語の辺について、共通の上位プロパティごとに参照先の集合を比較する。
  class PropertyBounds
    Filler = Axioms::Filler

    def initialize(schema, minima)
      @schema = schema
      @minima = minima
      @by_parent = {}
      minima.each do |rule|
        child = rule.prop
        schema.super_properties_of(child).each do |parent|
          next if schema.super_properties_of(parent).include?(child) # 同値なプロパティ
          next if schema.empty_property_proof(child)

          entries = (@by_parent[parent] ||= {})
          old = entries[child]
          entries[child] = rule unless old && Filler.minimum(old) >= Filler.minimum(rule)
        end
      end
    end

    def disjoint?(left, right)
      l = @schema.super_properties_of(left)
      r = @schema.super_properties_of(right)
      @schema.disjoint_property_pairs.any? do |a, b|
        (l.include?(a) && r.include?(b)) || (l.include?(b) && r.include?(a))
      end
    end

    # 全値と型ごとに下限を選び直す。同じ枝の「商品 5 個」が「飲料 2 個」を隠さないようにする。
    def each_consequence(taxonomy, maxima, &block)
      each_bound(maxima.reject(&:qualifier), {}, &block)
      scopes = @minima.flat_map do |rule|
        scope = Filler.scope(rule)
        scope.is_a?(Symbol) ? taxonomy.ancestors_of(scope).to_a : [scope]
      end
      scopes.concat(maxima.map(&:qualifier))
      scopes.compact.uniq { |s| Filler.key(s) }.each do |scope|
        limits = maxima.select { |r| r.qualifier && Filler.key(r.qualifier) == Filler.key(scope) }
        for_scope(taxonomy, scope, minimum: limits.empty? ? 2 : 1)&.each_bound(limits, { is_a: scope }, &block)
      end
    end

    def for_scope(taxonomy, scope, minimum: 1)
      covered = @minima.select { |r| Filler.covers?(taxonomy, scope, Filler.scope(r)) }
      self.class.new(@schema, covered) if covered.size >= minimum
    end

    def each_bound(maxima, options)
      limits = maxima.group_by(&:prop).transform_values { |rs| rs.min_by(&:maximum) }
      each_group do |parent, parts, total|
        if parts.size > 1
          yield :property_minimum, Axioms::MinCardinality.new(parent, total, **options), parts
        end
        limit = limits[parent]
        next unless limit && total <= limit.maximum

        @schema.properties.each_value do |spec|
          next unless spec.object? && @schema.super_properties_of(spec.name).include?(parent)

          # 差し引く条件同士に加え、上限を求める側との排他性も必要。
          outside = parts.select { |r| disjoint?(r.prop, spec.name) }
          next if outside.empty?

          remaining = limit.maximum - outside.sum { |r| Filler.minimum(r) }
          rule = Axioms::MaxCardinality.new(spec.name, remaining, **options)
          yield :property_maximum, rule, [limit, *outside]
        end
      end
    end
    protected :each_bound

    def each_group
      @by_parent.each do |parent, entries|
        names = entries.keys.sort
        neighbors = names.to_h { |name| [name, []] }
        names.combination(2) do |a, b|
          next unless disjoint?(a, b)

          neighbors[a] << b
          neighbors[b] << a
        end
        maximal_groups(neighbors, [], names, []) do |group|
          parts = entries.values_at(*group)
          yield parent, parts, parts.sum { |rule| Filler.minimum(rule) }
        end
      end
    end

    private

    # Bron–Kerbosch 法で互いに排他的な極大集合だけを列挙する。
    # A と B、B と C が排他的でも、A と C は重なる可能性がある。
    def maximal_groups(neighbors, selected, candidates, visited, &block)
      if candidates.empty?
        yield selected if visited.empty?
        return
      end

      pivot = candidates.first
      (candidates - neighbors[pivot]).each do |name|
        adjacent = neighbors[name]
        maximal_groups(neighbors, selected + [name], candidates & adjacent, visited & adjacent, &block)
        candidates.delete(name)
        visited << name
      end
    end
  end
end
