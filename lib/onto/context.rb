# frozen_string_literal: true

module Onto
  # 推論中と確定後で同じ問い合わせを使う。
  class Context
    include Distinctness

    attr_reader :schema, :records, :types_map, :different_pairs

    def initialize(schema, records, types_map, different_pairs = Set.new.freeze, relations: nil, exclusions: {}.freeze,
                   identity: Identity.new, count_differences: {}.freeze, expressions: {}.freeze, restrictions: {}.freeze)
      @schema, @records, @types_map = schema, records, types_map
      @identity = identity
      @different_pairs = different_pairs
      @count_differences = count_differences
      @exclusions = exclusions
      @expressions = expressions
      @restrictions = restrictions
      @relations = relations || Relations.new(schema, records, identity: identity)
      @universal_rules = schema.definition_index.universal_rules
      @size_rules = schema.definition_index.size_rules
    end

    def property_value(id, prop)
      @relations.value(@records.fetch(id), prop)
    end

    def same_as?(left, right)
      @identity.same?(left, right)
    end

    def identity_evidence(left, right)
      @identity.proof(left, right)
    end

    # 未登録の別名でも、同一性が証明された登録済みの ID があればその型を調べられる。
    def registered_alias(id)
      return id if @records.key?(id)

      @identity.members(id).find { |other| @records.key?(other) }
    end

    def closure_owner(id, prop)
      return id if @records.fetch(id).closed?(prop)

      @identity.members(id).find { |other| @records[other]&.closed?(prop) }
    end

    def closed_lists(id, prop)
      return enum_for(__method__, id, prop) unless block_given?

      @schema.super_properties_of(prop).each do |name|
        @identity.members(id).each do |owner|
          record = @records[owner]
          yield name, Array(record.props[name]).uniq, owner if record&.closed?(name)
        end
      end
    end

    # 閉鎖の上限は明示した候補だけで数える。同一と証明された別名は一つにまとめる。
    def upper_bound(id, prop, threshold, qualifier: nil, except: nil)
      return if threshold.negative?

      if threshold >= 1
        @schema.super_properties_of(prop).each do |name|
          kind, key = ObjectBounds.functional(@schema, name)
          return Evidence.new(kind, id, key, 1) if kind
        end
      end
      each_closed_bound(id, prop, threshold, qualifier) { |bound, _| return bound }
      if threshold.zero? && qualifier
        each_single_target(id, prop, except: except) do |value, facts|
          next unless (excluded = Axioms::Filler.exclusion(self, value, qualifier))

          return Evidence.cardinality(:upper_bound, id, prop, 0, qualifier, [*facts, excluded])
        end
      end
      required_upper_bound(id, prop, threshold, qualifier: qualifier, except: except)
    end

    # 上限 1 と既知の辺を組み合わせる。上限だけでは参照先を追加しない。
    def each_single_target(id, prop, except: nil, registered_only: true)
      @schema.super_properties_of(prop).each do |name|
        raw = property_value(id, name)
        next if raw.nil?

        kind, key = ObjectBounds.functional(@schema, name)
        limit = kind ? Evidence.new(kind, id, key, 1) : required_upper_bound(id, name, 1, except: except)
        next unless limit

        Array(raw).uniq.each do |target|
          value = registered_only ? registered_alias(target) : target
          next unless value

          facts = [limit, value_evidence(id, name, target)]
          facts << identity_evidence(target, value) if value != target
          yield value, facts
        end
      end
    end

    def each_candidate_bound(id, prop, threshold, qualifier, &block)
      each_closed_bound(id, prop, threshold, qualifier, &block)
      return unless qualifier && threshold >= 1

      each_single_target(id, prop) do |value, facts|
        yield Evidence.cardinality(:upper_bound, id, prop, 1, qualifier, facts), [value]
      end
    end

    def each_closed_bound(id, prop, threshold, qualifier)
      closed_lists(id, prop) do |name, listed, owner|
        groups = listed.group_by { |value| @identity.members(value).first }
        next if name == prop && !qualifier && groups.size > threshold

        facts = [closure_evidence(owner, name)]
        facts << identity_evidence(owner, id) if owner != id
        possible = []
        failures = []
        groups.each_value do |values|
          facts << value_evidence(owner, name, values.first)
          values.drop(1).each { |other| facts << identity_evidence(values.first, other) }
          # 上位の一覧にあっても、下位の辺が否定されていれば候補にならない。
          if name != prop && (denial = negative_property_proof(id, prop, values.first))
            facts << denial
            values.each { failures << denial }
            next
          end
          # 型が不明な値は上限に残す。対象外だと証明できる値だけを引く。
          known = registered_alias(values.first) if qualifier
          facts << identity_evidence(values.first, known) if known && known != values.first
          if known && (exclusion = Axioms::Filler.exclusion(self, known, qualifier))
            facts << exclusion
            # 数は同一個体ごと、利用者向けの反例は列挙した名前ごとに残す。
            values.each { failures << exclusion }
          else
            possible << (known || values.first)
          end
        end
        next if possible.size > threshold

        yield Evidence.cardinality(:upper_bound, id, prop, possible.size, qualifier, facts), possible, failures
      end
    end

    # 上位のプロパティ・型に対する上限は、その部分集合にも適用できる。
    def required_upper_bound(id, prop, threshold, qualifier: nil, except: nil)
      if (proof = @schema.empty_property_proof(prop))
        return Evidence.cardinality(:upper_bound, id, prop, 0, qualifier, [proof])
      end
      if qualifier
        @schema.super_properties_of(prop).each do |name|
          range = @schema.property!(name).range
          next unless range && Axioms::Filler.disjoint?(@schema.taxonomy, range, qualifier)

          proof = Evidence.new(:property_range, name, :range, range)
          return Evidence.cardinality(:upper_bound, id, prop, 0, qualifier, [proof])
        end
      end
      if qualifier && (proof = @schema.taxonomy.empty_scope_proof(qualifier))
        return Evidence.cardinality(:upper_bound, id, prop, 0, qualifier, [proof])
      end

      direct = tightest_bound(id, prop, threshold, qualifier, except)
      return direct if direct || !qualifier.is_a?(Axioms::UnionOf)

      # 枝が重なっていても上限の和は安全な上限になる。下限には使えない。
      limits = qualifier.names.map { |name| tightest_bound(id, prop, threshold, name, except) }
      return unless limits.all?

      total = limits.sum { |limit| limit.object.fetch(:count) }
      return if total > threshold

      Evidence.cardinality(:union_upper_bound, id, prop, total, qualifier, limits)
    end

    # 存在条件と個数の下限は、参照先の ID が分からない場合も同じ根拠を使う。
    def minimum_evidence(id, prop, minimum, qualifier, except: nil)
      each_minimum(id, except) do |rule, source, count, scope|
        supers = @schema.super_properties_of(rule.prop)
        next unless supers.include?(prop)
        if count < minimum
          next if count.zero? || rule.prop == prop || !covers_type?(qualifier, scope)

          outside = outside_minimum(id, prop, minimum - count, qualifier, rule.prop)
          next unless outside

          facts = [rule.requirement(source), *outside]
          return [Evidence.cardinality(:outside_minimum, id, prop, minimum, qualifier, facts)]
        end
        return [source] if covers_type?(qualifier, scope)

        # 全称条件は同じ参照先すべてに効くため、必要数を保ったまま範囲を絞れる。
        each_universal(id, except: except) do |constraint, proof|
          next unless supers.include?(constraint.prop) && constraint.implies?(@schema, qualifier)

          return proof.equal?(source) ? [source] : [source, proof]
        end
        next unless scope.is_a?(Axioms::UnionOf)

        outside = scope.names.reject { |name| covers_type?(qualifier, name) }
        next if outside.size == scope.names.size

        limits = outside.map { |name| required_upper_bound(id, rule.prop, 0, qualifier: name, except: except) }
        return [source, *limits] if limits.all?
      end
      proof = disjoint_minimum(id, prop, minimum, qualifier, except: except)
      [proof] if proof
    end

    def disjoint_minimum(id, prop, minimum, qualifier = nil, except: nil)
      return if minimum < 2

      sources = {}
      each_minimum(id, except) { |rule, source, count, scope| sources[rule] = source if scope && count.positive? }
      rules = ObjectBounds.disjoint_minima(@schema.taxonomy, sources.keys, prop, minimum, qualifier)
      return unless rules

      facts = rules.map { |rule| rule.requirement(sources.fetch(rule)) }
      total = rules.sum { |rule| Axioms::Filler.minimum(rule) }
      Evidence.cardinality(:disjoint_minimum, id, prop, total, qualifier, facts)
    end

    def each_universal(id, except: nil)
      @restrictions[id]&.each_value do |rule, proof|
        yield rule, proof if rule.is_a?(Axioms::Universal)
      end
      @types_map.fetch(id).each do |type|
        next if type == except

        @universal_rules[type]&.each { |rule| yield rule, evidence(id, type) }
      end
    end

    # 既知の必要条件だけを使う。定義の成立判定をここから再帰的に呼び出さない。
    def universal_evidence(id, requested, except: nil)
      proof = requested.schema_evidence(@schema.taxonomy)
      return proof if proof

      each_universal(id, except: except) do |rule, proof|
        return proof if covers_type?(requested, rule)
      end
      each_size_rule(id, except) do |rule, proof|
        return rule.requirement(proof) if requested.implied_by_zero?(@schema.taxonomy, rule)
      end
      nil
    end

    def incompatible_minimum(id, universal)
      each_minimum(id, nil) do |rule, proof, count, scope|
        next unless count.positive? && @schema.super_properties_of(rule.prop).include?(universal.prop)

        return proof if scope && universal.excludes?(@schema, scope)

        limit = required_upper_bound(id, rule.prop, count - 1, qualifier: universal.scope)
        if limit
          return Evidence.new(:insufficient_capacity, id, rule.prop, count, [rule.requirement(proof), limit])
        end
      end
      nil
    end

    def inferred_properties(id)
      @relations.inferred(id)
    end

    def negative_property_proof(id, prop, value)
      proof = @relations.negatives.proof(id, prop, value)
      return proof if proof || @schema.property!(prop).literal?
      if (empty = @schema.empty_property_proof(prop))
        return Evidence.new(:impossible_value, id, prop, value, [empty])
      end

      target = registered_alias(value)
      return unless target

      @schema.super_properties_of(prop).each do |name|
        range = @schema.property!(name).range
        next unless range && (excluded = Axioms::Filler.exclusion(self, target, range))

        facts = [Evidence.new(:property_range, name, :range, range), excluded]
        facts << identity_evidence(value, target) unless target == value
        return Evidence.new(:range_refutation, id, prop, value, facts)
      end
      nil
    end

    # 上位の上限を埋める値の全てと、追加候補との相異性を証明する。
    def reference_limit(id, prop, value)
      each_single_target(id, prop, registered_only: false) do |other, facts|
        difference = difference_evidence(other, value)
        return Evidence.new(:reference_limit, id, prop, value, [*facts, difference]) if difference
      end

      supers = @schema.super_properties_of(prop)
      each_size_rule(id) do |rule, source|
        next unless rule.respond_to?(:maximum) && supers.include?(rule.prop)
        next if !rule.qualifier && rule.maximum <= 1

        facts = [rule.requirement(source)]
        if rule.qualifier
          target = registered_alias(value)
          next unless target && Axioms::Filler.matches?(self, target, rule.qualifier)

          facts << identity_evidence(value, target) if value != target
          facts << Axioms::Filler.proof(self, target, rule.qualifier)
        end
        full = rule.saturation(self, id, value)
        return Evidence.new(:reference_limit, id, prop, value, facts + full) if full
      end
      nil
    end

    def relation_evidence(id, prop, value)
      @schema.object_property!(prop)
      value_evidence(id, prop, value)
    end

    def closure_evidence(id, prop)
      Evidence.new(:closed, id, prop, true, @records.fetch(id).source_evidence(:closed, prop))
    end

    def value_evidence(id, prop, value, premises = [])
      @schema.property!(prop)
      record = @records.fetch(id)
      proof = @relations.proof(id, prop, value)
      return proof if proof && premises.empty?
      return unless proof || Array(record.props[prop]).include?(value)

      premises = premises + record.source_evidence(:value, prop, value) unless proof || record.fact_sources.empty?
      Evidence.new(:value, id, prop, value, proof ? [proof, *premises] : premises)
    end

    def instance_of?(id, concept = nil)
      return super(id) if concept.nil? # 1 引数なら Ruby 本来の型検査

      @types_map.fetch(id).include?(concept)
    end

    # 具体的な参照先が不明でも、既知の型から存在や個数が保証されることがある。
    def requirement_source(id, except: nil, &match)
      @types_map.fetch(id).find do |type|
        type != except && @schema.concepts.fetch(type).requirements.any?(&match)
      end
    end

    def expression_evidence(id, key)
      @expressions.dig(id, key)&.last
    end

    def each_data_requirement(id, prop)
      @restrictions[id]&.each_value do |rule, proof|
        yield rule, proof if rule.is_a?(Axioms::DataValuesFrom) && rule.prop == prop
      end
    end

    def data_bounds(id, prop, except: nil)
      values = Array(property_value(id, prop)).uniq.to_h { |v| [v, value_evidence(id, prop, v)] }
      rules = []
      @restrictions[id]&.each_value do |rule, proof|
        rules << [rule, proof] if rule.prop == prop
      end
      @types_map.fetch(id).each do |type|
        next if type == except

        @schema.concepts.fetch(type).requirements.each do |rule|
          next unless rule.is_a?(Axioms::DataCardinality) || rule.is_a?(Axioms::DataValuesFrom)
          next unless rule.prop == prop

          rules << [rule, rule.requirement(evidence(id, type))]
        end
      end
      DataBounds.new(@schema.property!(prop), id, values, rules, data_negatives(id, prop))
    end

    def data_negatives(id, prop)
      @relations.negatives.data_edges(id)&.select { |edge| edge.predicate == prop } || []
    end

    def denial_evidence(id, rule)
      return unless @restrictions.key?(id)

      @restrictions[id][[:not_restriction, rule.schema_key]]&.last
    end

    def each_union(id, except: nil)
      @expressions[id]&.each_value { |rule, proof| yield rule, proof if rule.is_a?(Axioms::UnionOf) }
      @types_map.fetch(id).each do |type|
        next if type == except

        @schema.concepts.fetch(type).requirements.each do |rule|
          yield rule, evidence(id, type) if rule.is_a?(Axioms::UnionOf)
        end
      end
    end

    def disjoint_from?(id, concept)
      ancestors = @schema.ancestors_of(concept)
      !disjoint_pair(@types_map.fetch(id), ancestors).nil? || !excluded_type(id, ancestors).nil?
    end

    def exclusion_evidence(id, forbidden)
      actual, excluded = disjoint_pair(@types_map.fetch(id), @schema.ancestors_of(forbidden))
      return exclusion_proof(id, forbidden) unless actual

      Evidence.new(:disjoint, actual, :disjoint_with, excluded, [evidence(id, actual)])
    end

    def exclusion_proof(id, concept)
      type = excluded_type(id, @schema.ancestors_of(concept))
      return unless type

      proof = @exclusions.fetch(id).fetch(type)
      type == concept ? proof : Evidence.new(:excluded_subclass, id, :not_a, concept, [proof])
    end

    private

    # 下位の辺が否定された既知の値は、その下位の必須数と重ならない。
    # 値同士の相異性は通常の最小個数と同じ基準で検査する。
    def outside_minimum(id, prop, needed, qualifier, child, distinct_from: nil)
      options = qualifier ? { is_a: qualifier } : {}
      minimum = Axioms::MinCardinality.new(prop, needed, **options)
      denied = {}
      minimum.matching_values(self, id).each do |value|
        proof = negative_property_proof(id, child, value)
        next unless proof

        if distinct_from
          difference = difference_evidence(value, distinct_from)
          next unless difference

          denied[value] = [proof, difference]
        else
          denied[value] = [proof]
        end
      end
      return if denied.size < needed

      selected = denied.keys
      witness = minimum.witness_evidence(self, id, selected) { |ids| selected = ids }
      [witness, *denied.values_at(*selected).flatten(1)] if witness
    end

    # 型の必要条件と、参照元から受け取った匿名の制約を同じ証拠として扱う。
    def each_size_rule(id, except = nil)
      @restrictions[id]&.each_value do |rule, proof|
        yield rule, proof if Axioms::Filler.counted?(rule)
      end
      @types_map.fetch(id).each do |type|
        next if type == except

        @size_rules[type]&.each { |rule| yield rule, evidence(id, type) }
      end
    end

    def each_minimum(id, except)
      each_size_rule(id, except) do |rule, proof|
        next if rule.is_a?(Axioms::MaxCardinality)

        yield rule, proof, Axioms::Filler.minimum(rule), Axioms::Filler.scope(rule)
      end
    end

    def tightest_bound(id, prop, threshold, qualifier, except)
      supers = @schema.super_properties_of(prop)
      each_universal(id, except: except) do |rule, proof|
        next unless supers.include?(rule.prop) && rule.excludes?(@schema, qualifier)

        return Evidence.cardinality(:upper_bound, id, rule.prop, 0, qualifier, [proof])
      end
      best = nil
      each_size_rule(id, except) do |rule, proof|
        next unless rule.respond_to?(:maximum) && rule.maximum <= threshold && supers.include?(rule.prop)
        next unless covers_type?(rule.qualifier, qualifier)

        best = Evidence.cardinality(:upper_bound, id, rule.prop, rule.maximum, rule.qualifier, [proof])
        return best if rule.maximum.zero?

        threshold = rule.maximum - 1
      end
      best
    end

    def covers_type?(general, specific)
      Axioms::Filler.covers?(@schema, general, specific)
    end

    def excluded_type(id, types)
      exclusions = @exclusions[id]
      types.find { |type| exclusions.key?(type) } if exclusions
    end

    # 型集合は祖先を含む。宣言された排他ペアを引数に対応する向きで返す。
    def disjoint_pair(left_types, right_types)
      return if @schema.disjoint_pairs.empty?

      @schema.each_disjoint_pair_for(left_types.size <= right_types.size ? left_types : right_types) do |a, b|
        return [a, b] if left_types.include?(a) && right_types.include?(b)
        return [b, a] if left_types.include?(b) && right_types.include?(a)
      end
      nil
    end
  end
end
