# frozen_string_literal: true

module Onto
  module Axioms
    # 整数と文字数は離散値。比較と包含判定には両端を含む区間を使う。
    class DataRange
      Interval = Data.define(:lower, :upper) do
        def intersect(other)
          Interval.new([lower, other.lower].compact.max, [upper, other.upper].compact.min)
        end

        def empty?
          lower && upper && lower > upper
        end

        def covers?(other)
          other.empty? || ((!lower || (other.lower && lower <= other.lower)) &&
                           (!upper || (other.upper && other.upper <= upper)))
        end

        def include?(n)
          (!lower || lower <= n) && (!upper || n <= upper)
        end
      end

      FACETS = {
        gt: "minExclusive", gte: "minInclusive", lt: "maxExclusive", lte: "maxInclusive",
        min_length: "minLength", max_length: "maxLength", length: "length"
      }.freeze
      private_constant :FACETS

      attr_reader :type, :interval, :facets

      def initialize(options)
        raise ArgumentError, "範囲の条件が必要です" if options.empty?
        raise ArgumentError, "範囲の境界は整数で指定してください" unless options.values.all?(Integer)

        @facets = FACETS.keys.intersection(options.keys).to_h { |key| [key, options.fetch(key)] }.freeze
        raise ArgumentError, "未対応の範囲条件です" unless @facets.size == options.size

        @type = (@facets.keys & %i[gt gte lt lte]).empty? ? :string : :integer
        @interval = @type == :integer ? integer_interval : length_interval
        raise ArgumentError, "値が存在しない範囲です" if @interval.empty?

        freeze
      end

      def unrestricted
        Interval.new(@type == :string ? 0 : nil, nil)
      end

      def include?(value)
        @interval.include?(@type == :string ? value.length : value)
      end

      def unique_value(bounds)
        return unless bounds.lower && bounds.lower == bounds.upper
        return bounds.lower if @type == :integer

        "" if bounds.lower.zero?
      end

      def self.describe(facets)
        facets.map do |key, n|
          case key
          when :gt then "#{n} より大きい"
          when :gte then "#{n} 以上"
          when :lt then "#{n} 未満"
          when :lte then "#{n} 以下"
          when :min_length then "#{n} 文字以上"
          when :max_length then "#{n} 文字以下"
          when :length then "ちょうど #{n} 文字"
          end
        end.join("かつ")
      end

      def to_turtle_expr
        restrictions = @facets.map { |key, n| "[ xsd:#{FACETS.fetch(key)} #{n} ]" }
        "[ a rdfs:Datatype ; owl:onDatatype xsd:#{@type} ; owl:withRestrictions ( #{restrictions.join(' ')} ) ]"
      end

      private

      def integer_interval
        raise ArgumentError, "数値と文字数の条件は併用できません" unless (@facets.keys - %i[gt gte lt lte]).empty?
        if (@facets[:gt] && @facets[:gte]) || (@facets[:lt] && @facets[:lte])
          raise ArgumentError, "上限と下限はそれぞれ一つ指定してください"
        end

        Interval.new(@facets[:gte] || @facets[:gt]&.succ, @facets[:lte] || @facets[:lt]&.pred)
      end

      def length_interval
        raise ArgumentError, "文字数は 0 以上で指定してください" if @facets.values.any?(&:negative?)
        if @facets.key?(:length)
          raise ArgumentError, "length は単独で指定してください" unless @facets.one?

          return Interval.new(@facets[:length], @facets[:length])
        end

        Interval.new(@facets.fetch(:min_length, 0), @facets[:max_length])
      end
    end
  end
end
