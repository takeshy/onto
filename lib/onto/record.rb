# frozen_string_literal: true

module Onto
  # 編集は代入で行う。配列・文字列は入力時にコピーし、入れ物も値も凍結する。
  # 編集のたびに該当する入れ物を交換するので、過去の Record と安全に共有できる。
  class Record
    include FactSources

    NO_NEGATIVES = Set.new.freeze
    private_constant :NO_NEGATIVES

    attr_reader :id, :props, :asserted_types, :closed_properties, :negative_assertions, :negative_types

    # 差分推論と編集の競合検査で同じ明示事実を比較する。
    def self.same_facts?(a, b)
      a && b && a.id == b.id && a.props == b.props && a.asserted_types.to_a == b.asserted_types.to_a &&
        a.closed_properties == b.closed_properties && a.negative_types == b.negative_types &&
        a.negative_assertions == b.negative_assertions && a.fact_sources == b.fact_sources
    end

    def initialize(id:, schema:, asserted_types: [], registry: {}.freeze)
      @registry = registry
      @fact_sources = {}.freeze
      @id = Onto.name!(id)
      @schema = schema
      @props = {}.freeze
      @closed_properties = Set.new.freeze
      @negative_assertions = NO_NEGATIVES
      @negative_types = NO_NEGATIVES
      @asserted_types = Set.new(Array(asserted_types)).freeze
      @asserted_types.each { |t| schema.ancestors_of(t) }
    end

    def assert_type!(name, source: nil)
      @schema.ancestors_of(name)
      attach_sources(:type, name, nil, source_ids(source)) unless source.nil?
      @asserted_types = (@asserted_types | [name]).freeze
    end

    def retract_type!(name)
      forget_sources(:type, name)
      @asserted_types = (@asserted_types - [name]).freeze
    end

    def assert_not_type!(name, source: nil)
      @schema.ancestors_of(name)
      attach_sources(:not_a, name, nil, source_ids(source)) unless source.nil?
      @negative_types = (@negative_types | [name]).freeze
    end

    def retract_not_type!(name)
      @schema.ancestors_of(name)
      forget_sources(:not_a, name)
      @negative_types = (@negative_types - [name]).freeze
    end

    def assert_not!(prop, value, source: nil)
      pair = [prop, ValueMatch.new(@schema, prop, value).expected].freeze
      attach_sources(:negative, prop, pair.last, source_ids(source)) unless source.nil?
      @negative_assertions = (@negative_assertions | [pair]).freeze
    end

    def retract_not!(prop, value)
      pair = [prop, ValueMatch.new(@schema, prop, value).expected].freeze
      forget_sources(:negative, prop, pair.last)
      @negative_assertions = (@negative_assertions - [pair]).freeze
    end

    def close_property!(prop, source: nil)
      @schema.object_property!(prop)
      attach_sources(:closed, prop, nil, source_ids(source)) unless source.nil?
      @closed_properties = (@closed_properties | [prop]).freeze
    end

    def open_property!(prop)
      @schema.object_property!(prop)
      forget_sources(:closed, prop)
      @closed_properties = (@closed_properties - [prop]).freeze
    end

    def closed?(prop)
      @closed_properties.include?(prop)
    end

    def copy_with_sources(registry)
      dup.tap { |copy| copy.instance_variable_set(:@registry, registry) }
    end

    def dup_frozen(registry = @registry.dup.freeze)
      copy_with_sources(registry).freeze
    end

    # 一覧の置換と違い、値の撤回後に列挙が完全である保証はない。
    def retract_value!(prop, raw)
      value = ValueMatch.new(@schema, prop, raw).expected
      current = @props[prop]
      return self unless Array(current).include?(value)

      remaining = current.is_a?(Array) ? current.reject { |item| item == value }.freeze : nil
      open_property!(prop) if closed?(prop)
      forget_sources(:value, prop, value)
      @props = @props.merge(prop => remaining).freeze
      self
    end

    def set!(prop, raw, source: nil)
      value = @schema.property!(prop).normalize(raw)
      ids = source_ids(source) unless source.nil?
      replace_value_sources(prop, value, ids)
      @props = @props.merge(prop => value).freeze
      value
    end

    def method_missing(mid, *args, &block)
      return super if block
      if args.empty? && @schema.properties.key?(mid)
        return @props[mid]
      end
      if args.size == 1 && mid.to_s.end_with?("=")
        key = mid.to_s.delete_suffix("=").to_sym
        return set!(key, args.first) if @schema.properties.key?(key)
      end
      super
    end

    def respond_to_missing?(mid, include_private = false)
      @schema.properties.key?(mid.to_s.delete_suffix("=").to_sym) || super
    end
  end
end
