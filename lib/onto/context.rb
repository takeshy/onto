# frozen_string_literal: true

module Onto
  # 推論中と確定後で同じ問い合わせを使う。
  class Context
    include Distinctness

    attr_reader :schema, :records, :types_map, :different_pairs

    def initialize(schema, records, types_map, different_pairs = Set.new.freeze, relations: nil, exclusions: {}.freeze,
                   identity: Identity.new, count_differences: {}.freeze, unions: {}.freeze)
      @schema, @records, @types_map = schema, records, types_map
      @identity = identity
      @different_pairs = different_pairs
      @count_differences = count_differences
      @exclusions = exclusions
      @unions = unions
      @relations = relations || Relations.new(schema, records, identity: identity)
      @universal_rules = {}
      schema.concepts.each do |type, meta|
        rules = meta.requirements.grep(Axioms::Universal)
        @universal_rules[type] = rules.freeze unless rules.empty?
      end
      @universal_rules.freeze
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
        functional = @schema.super_properties_of(prop).find { |name| @schema.property!(name).functional }
        return Evidence.new(:functional, id, functional, 1) if functional
      end
      each_closed_bound(id, prop, threshold, qualifier) { |bound, _| return bound }
      required_upper_bound(id, prop, threshold, qualifier: qualifier, except: except)
    end

    def each_closed_bound(id, prop, threshold, qualifier)
      closed_lists(id, prop) do |name, listed, owner|
        groups = listed.group_by { |value| @identity.members(value).first }
        next if !qualifier && groups.size > threshold

        facts = [Evidence.new(:closed, owner, name, true)]
        facts << identity_evidence(owner, id) if owner != id
        possible = []
        groups.each_value do |values|
          facts << value_evidence(owner, name, values.first)
          values.drop(1).each { |other| facts << identity_evidence(values.first, other) }
          # 型が不明な値は上限に残す。対象外だと証明できる値だけを引く。
          known = registered_alias(values.first) if qualifier
          facts << identity_evidence(values.first, known) if known && known != values.first
          if known && (exclusion = Axioms::Filler.exclusion(self, known, qualifier))
            facts << exclusion
          else
            possible << (known || values.first)
          end
        end
        next if possible.size > threshold

        yield Evidence.cardinality(:upper_bound, id, name, possible.size, qualifier, facts), possible
      end
    end

    # 上位のプロパティ・型に対する上限は、その部分集合にも適用できる。
    def required_upper_bound(id, prop, threshold, qualifier: nil, except: nil)
      supers = @schema.super_properties_of(prop)
      @types_map.fetch(id).each do |type|
        next if type == except

        @schema.concepts.fetch(type).requirements.each do |rule|
          case rule
          when Axioms::MaxCardinality, Axioms::ExactCardinality
            next unless rule.maximum <= threshold && supers.include?(rule.prop)
            next unless covers_type?(rule.qualifier, qualifier)

            return Evidence.cardinality(:upper_bound, id, rule.prop, rule.maximum, rule.qualifier, [evidence(id, type)])
          when Axioms::Universal
            next unless qualifier && supers.include?(rule.prop) && rule.excludes?(@schema, qualifier)

            return Evidence.cardinality(:upper_bound, id, rule.prop, 0, qualifier, [evidence(id, type)])
          end
        end
      end
      nil
    end

    # 下限は逆に、下位プロパティや下位概念の存在を根拠にできる。
    def minimum_source(id, prop, minimum, qualifier, except: nil)
      requirement_source(id, except: except) do |rule|
        case rule
        when Axioms::MinCardinality, Axioms::ExactCardinality
          count, type = rule.minimum, rule.qualifier
        when Axioms::SomeValuesFrom
          count, type = 1, rule.required
        else
          next false
        end
        count >= minimum && covers_type?(qualifier, type) && @schema.super_properties_of(rule.prop).include?(prop)
      end
    end

    def inferred_properties(id)
      @relations.inferred(id)
    end

    def relation_evidence(id, prop, value)
      @schema.object_property!(prop)
      value_evidence(id, prop, value)
    end

    def value_evidence(id, prop, value)
      @schema.property!(prop)
      record = @records.fetch(id)
      proof = @relations.proof(id, prop, value)
      return proof if proof
      return unless Array(record.props[prop]).include?(value)

      Evidence.new(:value, id, prop, value)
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

    def each_union(id, except: nil)
      @unions[id]&.each_value { |rule, proof| yield rule, proof }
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

    def covers_type?(general, specific)
      Axioms::Filler.covers?(@schema, general, specific)
    end

    def excluded_type(id, types)
      exclusions = @exclusions[id]
      types.find { |type| exclusions.key?(type) } if exclusions
    end

    # 型集合は祖先を含む。宣言された排他ペアを引数に対応する向きで返す。
    def disjoint_pair(left_types, right_types)
      @schema.disjoint_pairs.each do |a, b|
        return [a, b] if left_types.include?(a) && right_types.include?(b)
        return [b, a] if left_types.include?(b) && right_types.include?(a)
      end
      nil
    end
  end
end
