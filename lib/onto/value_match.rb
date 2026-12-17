# frozen_string_literal: true

module Onto
  # 検索と公理で値の正規化、下位語の範囲、判定を共有する。
  class ValueMatch
    attr_reader :expected, :property

    def initialize(schema, prop, value, include_narrower: false)
      @property = schema.property!(prop)
      raise ArgumentError, "値は一つ指定してください" if value.nil? || value.is_a?(Array)
      unless [true, false].include?(include_narrower)
        raise ArgumentError, "include_narrower は真偽値で指定してください"
      end
      if include_narrower && !@property.vocabulary
        raise ArgumentError, "include_narrower には語彙プロパティが必要です"
      end

      @expected = Array(@property.normalize(value)).first
      @parents = { @expected => nil }
      if include_narrower
        schema.vocabulary(@property.vocabulary)[@expected].descendants do |term, parent|
          @parents[term.name] = parent.name
        end
      end
      @parents.freeze
      freeze
    end

    def candidates
      @parents.keys
    end

    # false も一致する値。該当なしは nil のみ。
    def witness(ctx, id)
      Array(ctx.property_value(id, @property.name)).find { |value| @parents.key?(value) }
    end

    def each_step(value)
      while (parent = @parents.fetch(value))
        yield value, parent
        value = parent
      end
    end
  end
end
