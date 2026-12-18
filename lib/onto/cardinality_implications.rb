# frozen_string_literal: true

module Onto
  # スキーマと個体に同じ計算を適用する。導出した制約も次の計算の前提にできる。
  class CardinalityImplications
    Filler = Axioms::Filler

    def self.describe(kind, key, lower_key)
      case kind
      when :range_minimum then "値域（range）と必要数から、#{Filler.describe(key)}が成立します。"
      when :property_minimum then "排他的な下位プロパティの必要数を合計すると、#{Filler.describe(key)}が成立します。"
      when :property_maximum then "上位の上限から排他的なプロパティの必要数を引くと、#{Filler.describe(key)}が成立します。"
      when :filled_total then "型の必要数が全体の上限に達するため、#{Filler.describe(key)}が成立します。"
      when :remaining_maximum then "全体の上限から型の必要数を引くと、#{Filler.describe(key)}が成立します。"
      when :remaining_minimum
        count = case lower_key
                in Integer => n then n
                in { count: n } then n
                in [:some_values_from, *] then 1
                else lower_key.fetch(2)
                end
        "和集合で最低 #{count} 個、他の候補は最大 #{count - key.fetch(2)} 個なので、#{Filler.describe(key)}が成立します。"
      when :filled_union then "排他的な型の必要数の合計が上限に達するため、#{Filler.describe(key)}が成立します。"
      when :combined_minimum then "排他的な型の個数を合計すると、#{Filler.describe(key)}が成立します。"
      end
    end

    def self.each(taxonomy, rules, &block)
      return unless rules.any? { |r| Filler.counted?(r) && Filler.minimum(r).positive? }

      new(taxonomy, rules).derive(&block)
    end

    def initialize(taxonomy, rules)
      @taxonomy = taxonomy
      @known = {}
      rules.each do |rule|
        next unless Filler.counted?(rule) || rule.is_a?(Axioms::Universal)

        @known[rule.schema_key] ||= rule
      end
    end

    def derive
      loop do
        before = @known.size
        counts = @known.values.select { |r| Filler.counted?(r) }
        minima = counts.select { |r| Filler.minimum(r).positive? }
        maxima = counts.select { |r| Filler.maximum(r) }
        # 既に反例のある上下限から、さらに強い条件を連鎖的に作らない。
        # 不整合そのものは他の公理と同じく不動点で報告する。
        return if minima.any? { |lo| maxima.any? { |hi| Filler.exceeds?(@taxonomy, lo, hi) } }
        unless @taxonomy.schema.disjoint_property_pairs.empty?
          PropertyBounds.new(@taxonomy.schema, minima).each_consequence(@taxonomy, maxima) do |kind, rule, parts|
            add(rule) { yield kind, rule, parts }
          end
        end
        covers = @known.values.select { |r| r.is_a?(Axioms::AllValuesFrom) && r.scope.is_a?(Axioms::UnionOf) }
        maxima.each do |limit|
          next if limit.qualifier || limit.maximum.zero?

          named = minima.select { |r| Filler.scope(r).is_a?(Symbol) && includes?(limit.prop, r.prop) }
          # 上限超過が既に証明できる場合は、上限と同数の部分集合を列挙しない。
          if (overflow = ObjectBounds.disjoint_minima(@taxonomy, named, limit.prop, limit.maximum + 1))
            # 既知の値から得た下限も、矛盾検査に使えるよう全体の下限に残す。
            total = overflow.sum { |r| Filler.minimum(r) }
            rule = Axioms::MinCardinality.new(limit.prop, total)
            add(rule) { yield :combined_minimum, rule, overflow }
            next
          end

          named.each do |lower|
            scope = Filler.scope(lower)
            remaining = limit.maximum - Filler.minimum(lower)
            if remaining.zero?
              rule = Axioms::AllValuesFrom.new(limit.prop, scope).freeze
              add(rule) { yield :filled_total, rule, [limit, lower] }
            elsif remaining.positive?
              # 補集合への上限なら、排他的な型をすべて列挙する必要がない。
              outside = Axioms::ComplementOf.new(scope)
              rule = Axioms::MaxCardinality.new(limit.prop, remaining, is_a: outside)
              add(rule) { yield :remaining_maximum, rule, [limit, lower] }
            end
          end
          ObjectBounds.disjoint_minima(@taxonomy, named, limit.prop, limit.maximum) do |parts|
            next unless parts.sum { |r| Filler.minimum(r) } == limit.maximum

            union = Axioms::UnionOf.new(*parts.map { |r| Filler.scope(r) })
            rule = Axioms::AllValuesFrom.new(limit.prop, union).freeze
            add(rule) { yield :filled_union, rule, [limit, *parts] }
          end
        end
        minima.each do |lower|
          @taxonomy.super_properties_of(lower.prop).each do |prop|
            range = @taxonomy.schema.property!(prop).range
            next unless range && range != Filler.scope(lower)

            rule = Axioms::MinCardinality.new(lower.prop, Filler.minimum(lower), is_a: range)
            add(rule) { yield :range_minimum, rule, [lower] }
          end
          covers.each do |cover|
            next unless includes?(cover.prop, lower.prop)

            each_remainder(lower, cover.scope, maxima) do |rule, limits|
              add(rule) { yield :remaining_minimum, rule, [lower, cover, *limits] }
            end
          end
          scope = Filler.scope(lower)
          next unless scope.is_a?(Axioms::UnionOf)

          each_remainder(lower, scope, maxima) do |rule, limits|
            add(rule) { yield :remaining_minimum, rule, [lower, *limits] }
          end
        end
        break if before == @known.size
      end
    end

    private

    # 和集合の枝が重なっても、他の枝の上限の和は安全な上限になる。
    # 一つでも上限の分からない枝があれば、その分は差し引けない。
    def each_remainder(lower, union, maxima)
      return unless union.names.all?(Symbol)

      bounds = union.names.to_h do |name|
        limit = maxima.select do |rule|
          rule.qualifier && includes?(rule.prop, lower.prop) && Filler.covers?(@taxonomy, rule.qualifier, name)
        end.min_by(&:maximum)
        [name, limit]
      end
      union.names.each do |name|
        limits = bounds.except(name).values
        next if limits.include?(nil)

        limits.uniq!
        count = Filler.minimum(lower) - limits.sum(&:maximum)
        next unless count.positive?
        # 既にこの型の下限が十分なら、同じ値域を繰り返し減算しない。
        next if @known.each_value.any? do |known|
          Filler.counted?(known) && known.prop == lower.prop && Filler.scope(known) == name &&
            Filler.minimum(known) >= count
        end

        yield Axioms::MinCardinality.new(lower.prop, count, is_a: name), limits
      end
    end

    def includes?(parent, child)
      @taxonomy.super_properties_of(child).include?(parent)
    end

    def add(rule)
      key = rule.schema_key
      return if @known.key?(key)

      @known[key] = rule
      yield
    end
  end
end
