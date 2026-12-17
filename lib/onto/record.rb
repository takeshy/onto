# frozen_string_literal: true

module Onto
  # 編集は代入で行う。配列・文字列は入力時にコピーし、入れ物も値も凍結する。
  # 編集のたびに該当する入れ物を交換するので、過去の Record と安全に共有できる。
  class Record
    NO_NEGATIVES = Set.new.freeze
    private_constant :NO_NEGATIVES

    attr_reader :id, :props, :asserted_types, :closed_properties, :negative_assertions, :negative_types

    def initialize(id:, schema:, asserted_types: [])
      @id = Onto.name!(id)
      @schema = schema
      @props = {}.freeze
      @closed_properties = Set.new.freeze
      @negative_assertions = NO_NEGATIVES
      @negative_types = NO_NEGATIVES
      @asserted_types = Set.new(Array(asserted_types)).freeze
      @asserted_types.each { |t| schema.ancestors_of(t) }
    end

    def assert_type!(name)
      @schema.ancestors_of(name)
      @asserted_types = (@asserted_types | [name]).freeze
    end

    def retract_type!(name)
      @asserted_types = (@asserted_types - [name]).freeze
    end

    def assert_not_type!(name)
      @schema.ancestors_of(name)
      @negative_types = (@negative_types | [name]).freeze
    end

    def retract_not_type!(name)
      @schema.ancestors_of(name)
      @negative_types = (@negative_types - [name]).freeze
    end

    def assert_not!(prop, value)
      pair = [prop, ValueMatch.new(@schema, prop, value).expected].freeze
      @negative_assertions = (@negative_assertions | [pair]).freeze
    end

    def retract_not!(prop, value)
      pair = [prop, ValueMatch.new(@schema, prop, value).expected].freeze
      @negative_assertions = (@negative_assertions - [pair]).freeze
    end

    def close_property!(prop)
      @schema.object_property!(prop)
      @closed_properties = (@closed_properties | [prop]).freeze
    end

    def open_property!(prop)
      @schema.object_property!(prop)
      @closed_properties = (@closed_properties - [prop]).freeze
    end

    def closed?(prop)
      @closed_properties.include?(prop)
    end

    def dup_frozen
      dup.freeze
    end

    def method_missing(mid, *args, &block)
      return super if block
      if args.empty? && @schema.properties.key?(mid)
        return @props[mid]
      end
      if args.size == 1 && mid.to_s.end_with?("=")
        key = mid.to_s.delete_suffix("=").to_sym
        if (spec = @schema.properties[key])
          @props = @props.merge(key => spec.normalize(args.first)).freeze
          return @props[key]
        end
      end
      super
    end

    def respond_to_missing?(mid, include_private = false)
      @schema.properties.key?(mid.to_s.delete_suffix("=").to_sym) || super
    end
  end
end
