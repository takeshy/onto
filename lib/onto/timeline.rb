# frozen_string_literal: true

require "date"
require "time"

module Onto
  # 有効期間で明示事実を選ぶ。推論は通常の World に委ねる。
  class Timeline
    Fact = Data.define(:kind, :id, :field, :value, :valid_from, :valid_until, :sources, :closed) do
      def active?(at)
        (!valid_from || valid_from <= at) && (!valid_until || at < valid_until)
      end

      def overlaps?(other)
        !(valid_until && other.valid_from && valid_until <= other.valid_from) &&
          !(other.valid_until && valid_from && other.valid_until <= valid_from)
      end

      def explain
        text = case kind
               when :type then ":#{id} の :#{field} への所属"
               when :not_a then ":#{id} の :#{field} への非所属"
               when :value then ":#{id} の :#{field} = #{value.inspect}"
               when :negative then ":#{id} の :#{field} に対する #{value.inspect} の否定"
               end
        sources.empty? ? text : "#{text}（出典 #{sources.inspect}）"
      end
    end

    attr_reader :schema, :facts

    def self.iso(point)
      point.is_a?(Time) ? point.iso8601(point.nsec.zero? ? 0 : 9) : point.iso8601
    end

    def initialize(world)
      raise ArgumentError, "基準の World が必要です" unless world.is_a?(World)

      @schema = world.schema
      @base = world.dup
      @facts = [].freeze
    end

    def base_world = @base.dup
    def sources = @base.sources
    def source(id, name:, url: nil) = @base.source(id, name: name, url: url)

    def assert_type(id, type, **period)
      schema.ancestors_of(type)
      register(:type, id, type, nil, **period)
    end

    def assert_not_type(id, type, **period)
      schema.ancestors_of(type)
      register(:not_a, id, type, nil, **period)
    end

    def assert_not(id, prop, value, **period)
      register(:negative, id, prop, ValueMatch.new(schema, prop, value).expected, **period)
    end

    # 一つの期間の値は一覧ごと指定する。異なる値の重複期間は拒否する。
    def set(id, prop, value, closed: false, **period)
      raise ArgumentError, "closed は真偽値で指定してください" unless [true, false].include?(closed)
      raise ArgumentError, "値が必要です" if value.nil?

      schema.object_property!(prop) if closed
      register(:value, id, prop, schema.property!(prop).normalize(value), closed: closed, **period)
    end

    def remove(fact)
      raise ArgumentError, "未登録の期間付き事実です" unless facts.include?(fact)

      @facts = (facts - [fact]).freeze
      self
    end

    def without_source(id)
      copy = dup
      copy.retract_source!(id)
    end

    def retract_source!(id)
      @base.retract_source!(id)
      @facts = facts.filter_map do |fact|
        next fact unless fact.sources.include?(id)

        remaining = (fact.sources - [id]).freeze
        fact.with(sources: remaining) unless remaining.empty?
      end.uniq.freeze
      self
    end

    def active_facts(at:)
      point = normalize(at)
      facts.select { |fact| fact.active?(point) }.freeze
    end

    def world_at(at:)
      world = base_world
      active_facts(at: at).each do |fact|
        record = world[fact.id]
        source = fact.sources.empty? ? nil : fact.sources
        case fact.kind
        when :type then record.assert_type!(fact.field, source: source)
        when :not_a then record.assert_not_type!(fact.field, source: source)
        when :negative then record.assert_not!(fact.field, fact.value, source: source)
        when :value then apply_value(record, fact, source)
        end
      end
      world
    end

    def reason(at:, **options) = world_at(at: at).reason(**options)

    def facts_to_turtle(at:) = world_at(at: at).facts_to_turtle

    def to_turtle(at: nil)
      return world_at(at: at).to_turtle unless at.nil?

      Exporters::TimelineTurtle.render(self)
    end

    def save(path) = TimelineStorage.save(path, self)

    private

    def initialize_copy(other)
      super
      @base = other.base_world
    end

    def apply_value(record, fact, source)
      prop = fact.field
      record.open_property!(prop) if record.closed?(prop) && (!fact.closed || record.props[prop] != fact.value)
      if record.props[prop] == fact.value
        Array(fact.value).each { |value| record.cite!(:value, prop, value, source) } if source
      else
        record.set!(prop, fact.value, source: source)
      end
      record.close_property!(prop, source: source) if fact.closed
    end

    def register(kind, id, field, value, valid_from: nil, valid_until: nil, source: nil, closed: false)
      raise ArgumentError, "開始か終了の指定が必要です" if valid_from.nil? && valid_until.nil?
      raise ArgumentError, "閉鎖は値の一覧にだけ指定できます" if kind != :value && closed != false
      begin
        @base[Onto.name!(id)]
      rescue KeyError
        raise ArgumentError, "未登録の個体 :#{id} です"
      end

      first = normalize(valid_from) unless valid_from.nil?
      last = normalize(valid_until, first) unless valid_until.nil?
      raise ArgumentError, "終了は開始より後にしてください" if first && last && first >= last

      ids = Array(source).uniq
      if (!source.nil? && ids.empty?) || !ids.all? { |key| sources.key?(key) }
        raise ArgumentError, "登録済みの出典 ID を指定してください"
      end
      fact = Fact.new(kind, id, field, value, first, last, ids.sort.freeze, closed)
      if kind == :value && facts.any? { |f| f.kind == :value && f.id == id && f.field == field &&
                                            f.overlaps?(fact) && (f.value != value || f.closed != closed) }
        raise ArgumentError, ":#{id} の :#{field} に異なる値または閉鎖状態の期間が重複しています"
      end

      @facts = (facts | [fact]).freeze
      fact
    end

    def normalize(point, reference = nil)
      case point
      when Time, DateTime
        point = point.to_time.getutc
        raise ArgumentError, "時刻はナノ秒まで指定できます" unless (point.to_r * 1_000_000_000).denominator == 1
      when Date
        point = Date.new(point.year, point.month, point.day, Date::GREGORIAN)
      else
        raise ArgumentError, "Date、Time または DateTime を指定してください"
      end
      reference ||= facts.first&.valid_from || facts.first&.valid_until
      raise ArgumentError, "日付と時刻は混在できません" if reference && reference.class != point.class
      raise ArgumentError, "年は 1〜9999 で指定してください" unless (1..9999).cover?(point.year)

      point.freeze
    end
  end
end
