# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/timeline"
require_relative "../examples/classification"

class TimelineIntervalsTest < Minitest::Test
  def setup
    @time = TimelineDemo.build
    @d = TimelineDemo::ChangeDate
  end

  def test_multiple_periods_join_adjacent_sources_and_clip_to_query
    @time.assert_type(:aya, :Member, valid_from: @d, valid_until: @d + 2)
    @time.set(:coffee, :price, 700, valid_until: @d)
    @time.assert_type(:aya, :Member, valid_from: @d + 4)
    span = (@d - 2)...(@d + 8)
    result = @time.intervals(:order, type: :Reward, during: span)
    assert_equal [(@d - 2)...(@d + 2), (@d + 4)...(@d + 8)], result
    assert_equal result, @time.intervals(:order, responds_to: :points, provided_by: :Reward, during: span)
    assert_empty @time.intervals(:order, responds_to: :points, provided_by: :Order, during: span)
    assert result.frozen?
    assert result.all?(&:frozen?)
    assert_equal [(@d + 2)...(@d + 4)], @time.intervals(:order, type: :Reward, status: :unknown, during: span)
  end

  def test_refutation_is_distinct_from_missing_membership_and_closed_endpoint
    @time.assert_not_type(:aya, :Member, valid_from: @d + 1)
    span = (@d - 2)..(@d + 1)
    assert_equal [(@d - 2)...@d], @time.intervals(:aya, type: :Member, during: span)
    assert_equal [@d...(@d + 1)], @time.intervals(:aya, type: :Member, status: :unknown, during: span)
    assert_equal [(@d + 1)..(@d + 1)], @time.intervals(:aya, type: :Member, status: :refuted, during: span)
    assert_empty @time.intervals(:aya, type: :Member, status: :refuted, during: @d...(@d + 1))
  end

  def test_price_tag_and_functional_price_at_nanosecond_boundaries
    w = ClassificationDemo::Menu.new_world
    w.individual(:coffee, type: :Product)
    time = w.timeline
    date = Time.utc(2027, 1, 1)
    tick = Rational(1, 10**9)
    time.set(:coffee, :price, 480, valid_from: date, valid_until: date + tick)
    time.set(:coffee, :price, 650, valid_from: date + tick)
    span = (date - 1)..(date + 1)
    assert_equal [date...(date + tick)], time.intervals(:coffee, type: :Cheap, during: span)
    assert_equal [(date + tick)..(date + 1)], time.intervals(:coffee, type: :Cheap, status: :refuted, during: span)
    assert_equal [date..(date + 1)], time.intervals(:coffee, responds_to: :price_tag, during: span)
    assert_equal 650, time.reason(at: date + tick)[:coffee].price
  end

  def test_invalid_queries_and_inconsistent_intermediate_state
    span = (@d - 1)..@d
    [{}, { type: :Reward, responds_to: :points }, { type: :Missing }, { type: :Reward, status: :false },
     { responds_to: "points" }, { responds_to: :points, status: :unknown }, { type: :Reward, provided_by: :Order }].each do |args|
      assert_raises(ArgumentError) { @time.intervals(:order, during: span, **args) }
    end
    assert_raises(ArgumentError) { @time.intervals(:order, type: :Reward, during: @d...@d) }
    @time.assert_not_type(:aya, :Member, valid_from: @d - 1, valid_until: @d)
    assert_raises(Onto::InconsistencyError) { @time.intervals(:order, type: :Reward, during: (@d - 2)..@d) }
  end
end
