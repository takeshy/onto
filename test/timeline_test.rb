# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shop"

class TimelineTest < CafeTest
  def setup
    @world = ShopDemo.world
    @world[:aya].retract_type!(:Member)
    @world.source(:db, name: "Members")
    @world.source(:staff, name: "Staff")
    @timeline = @world.timeline
    @date = Date.new(2027, 1, 1)
    @reward = Onto.contract(@world.schema) { responds_to :order, :points, provided_by: :Reward }
  end

  def test_half_open_membership_price_override_and_history_isolation
    membership = @timeline.assert_type(:aya, :Member, valid_from: @date - 1, valid_until: @date, source: :db)
    @timeline.set(:coffee, :price, 650, valid_from: @date, valid_until: @date + 1)
    @world[:coffee].price = 990
    assert_equal :unknown, @timeline.reason(at: @date - 2).classify(:aya, :Member)
    before = @timeline.reason(at: @date - 1)
    assert_equal 10, before[:order].points
    assert_equal 500, before[:coffee].price
    assert_same before[:aya], before[:order].buyer
    assert_equal [:db], before.method_evidence(:order, :points).sources
    after = @timeline.reason(at: @date, previous: before)
    assert_equal 650, after[:order].items.first.price
    assert_equal :unknown, after.classify(:aya, :Member)
    assert_equal :unknown, after.classify(:order, :Reward)
    refute_respond_to after[:order], :points
    assert_equal 500, @timeline.world_at(at: @date + 1)[:coffee].price
    @timeline.remove(membership)
    refute_respond_to @timeline.reason(at: @date - 1)[:order], :points
    assert_equal 10, before[:order].points
    assert_equal 990, @world[:coffee].price
  end

  def test_time_zones_subseconds_and_immutable_boundaries
    first = Time.new(2027, 1, 1, 9, 0, 0, "+09:00")
    last = first + Rational(1, 1000)
    fact = @timeline.assert_type(:aya, :Member, valid_from: first, valid_until: last)
    assert fact.valid_from.utc?
    assert fact.valid_until.frozen?
    refute first.frozen?
    assert_equal [fact], @timeline.active_facts(at: DateTime.iso8601("2027-01-01T00:00:00Z"))
    assert_empty @timeline.active_facts(at: last)
    assert_raises(ArgumentError) { @timeline.reason(at: @date) }
    assert_raises(ArgumentError) { @timeline.set(:coffee, :price, 200, valid_until: @date) }
  end

  def test_sources_are_independent_and_untimed_facts_survive_withdrawal
    @timeline.assert_type(:aya, :Member, valid_until: @date + 1, source: :db)
    @timeline.assert_type(:aya, :Member, valid_from: @date, source: :staff)
    assert_equal %i[db staff], @timeline.reason(at: @date).method_evidence(:order, :points).sources
    assert_equal [:staff], @timeline.reason(at: @date + 1).method_evidence(:order, :points).sources
    copy = @timeline.without_source(:db)
    refute_respond_to copy.reason(at: @date - 1)[:order], :points
    assert_equal 10, copy.reason(at: @date)[:order].points
    assert_equal 10, @timeline.reason(at: @date - 1)[:order].points
    @timeline.assert_type(:coffee, :Coffee, valid_from: @date, source: :db)
    assert_equal :entailed, @timeline.without_source(:db).reason(at: @date).classify(:coffee, :Coffee)
    @timeline.set(:coffee, :price, 600, valid_from: @date, source: [:db, :staff])
    assert_equal 600, @timeline.without_source(:db).world_at(at: @date)[:coffee].price
    assert_equal 500, @timeline.without_source(:db).without_source(:staff).world_at(at: @date)[:coffee].price
  end

  def test_adjacent_intervals_merge_evidence_and_reject_conflicting_assignments_in_either_order
    [[500, 700], [700, 500]].each do |a, b|
      t = @world.timeline
      t.set(:coffee, :price, a, valid_until: @date)
      t.set(:coffee, :price, b, valid_from: @date, source: :staff)
      t.set(:coffee, :price, b, valid_from: @date + 1, source: :db)
      assert_equal a, t.world_at(at: @date - 1)[:coffee].price
      assert_equal b, t.world_at(at: @date)[:coffee].price
      assert_equal %i[db staff], t.reason(at: @date + 1).value_evidence(:coffee, :price, b).sources.sort
      assert_raises(ArgumentError) { t.set(:coffee, :price, a, valid_from: @date - 1, valid_until: @date + 1) }
      assert_equal 3, t.facts.size
    end
  end

  def test_changed_enumeration_needs_its_own_closure
    w = Cafe.new_world
    w.individual(:milk, type: :Dairy)
    d = w.individual(:latte, type: :Drink)
    d.ingredients = [:milk]
    d.close_property!(:ingredients)
    t = w.timeline
    t.set(:latte, :ingredients, [], valid_until: @date)
    t.set(:latte, :ingredients, [], closed: true, valid_from: @date, valid_until: @date + 1)
    assert_equal :unknown, t.reason(at: @date - 1).classify(:latte, :DairyFree)
    assert_equal :entailed, t.reason(at: @date).classify(:latte, :DairyFree)
    assert_equal :refuted, t.reason(at: @date + 1).classify(:latte, :DairyFree)
    assert d.closed?(:ingredients)
  end

  def test_diff_reports_all_intermediate_boundaries_even_if_endpoints_match
    @timeline.assert_type(:aya, :Member, valid_from: @date, valid_until: @date + 1, source: :db)
    diff = @timeline.diff(from: @date - 1, to: @date + 1)
    refute diff.empty?
    assert_empty diff.changed_ids
    assert_equal %i[start end], diff.events.map(&:kind)
    assert_includes diff.explain, ":db"
    loss = @timeline.diff(from: @date, to: @date + 1)
    assert_equal [:points], loss[:order].removed_methods
    assert_includes loss.explain, "points"
    assert @timeline.diff(from: @date, to: @date).empty?
  end

  def test_temporarily_reopening_an_unchanged_list_does_not_leak_into_other_dates
    w = Cafe.new_world
    d = w.individual(:latte, type: :Drink)
    d.ingredients = []
    d.close_property!(:ingredients)
    t = w.timeline
    t.set(:latte, :ingredients, [], valid_from: @date, valid_until: @date + 1)
    before = t.reason(at: @date - 1)
    during = t.reason(at: @date, previous: before)
    after = t.reason(at: @date + 1, previous: during)
    assert_respond_to before[:latte], :allergy_badge
    refute_respond_to during[:latte], :allergy_badge
    assert_respond_to after[:latte], :allergy_badge
    assert_equal :unknown, during.classify(:latte, :DairyFree)
    assert_equal :entailed, before.classify(:latte, :DairyFree)
  end

  def test_simultaneous_end_and_start_are_checked_as_one_change
    @timeline.assert_type(:aya, :Member, valid_from: @date, source: :staff)
    @timeline.assert_type(:aya, :Member, valid_until: @date, source: :db)
    diff = @timeline.diff(from: @date - 1, to: @date)
    assert_equal %i[end start], diff.events.map(&:kind)
    assert_empty diff[:order].removed_methods
    report = @timeline.validate(@reward, during: (@date - 1)..(@date + 1))
    assert_equal [@date - 1, @date], report.checked_at
    assert report.valid?
    assert_nil report.first_failure
  end

  def test_boundary_validation_checks_start_exclusive_end_and_inconsistency
    @timeline.assert_type(:aya, :Member, valid_until: @date)
    @timeline.assert_not_type(:aya, :Member, valid_from: @date, source: :db)
    before = @timeline.validate(@reward, during: (@date - 1000)...@date)
    assert before.valid?
    assert_equal [@date - 1000], before.checked_at
    result = @timeline.validate(@reward, during: (@date - 1000)..@date)
    assert_equal @date, result.first_failure.at
    assert_equal [:responds_to], result.first_failure.violations.map(&:rule)
    assert_equal :refuted, @timeline.reason(at: @date).classify(:aya, :Member)
    @timeline.assert_type(:aya, :Member, valid_from: @date, valid_until: @date + 1)
    assert_raises(Onto::InconsistencyError) { @timeline.reason(at: @date) }
    report = @timeline.validate(@reward, during: @date..(@date + 10), validate: ShopDemo::Checkout)
    assert_equal [@date, @date + 1], report.checked_at
    assert_kind_of Onto::InconsistencyError, report.first_failure.error
    assert_equal %i[responds_to required_if], report.failures.last.violations.map(&:rule)
  end

  def test_invalid_inputs_do_not_change_history
    t = @timeline
    assert_raises(ArgumentError) { t.assert_type(:aya, :Member) }
    assert_raises(ArgumentError) { t.assert_type(:aya, :Member, valid_from: @date, valid_until: @date) }
    assert_raises(ArgumentError) { t.assert_type(:aya, :Member, valid_from: @date, valid_until: Time.now) }
    assert_raises(ArgumentError) { t.assert_type(:missing, :Member, valid_from: @date) }
    assert_raises(ArgumentError) { t.assert_type(:aya, :Missing, valid_from: @date) }
    assert_raises(ArgumentError) { t.assert_type(:aya, :Member, valid_from: @date, source: :missing) }
    assert_raises(ArgumentError) { t.set(:coffee, :price, 650, valid_from: @date, closed: true) }
    assert_raises(ArgumentError) { t.set(:coffee, :price, nil, valid_from: @date) }
    assert_raises(ArgumentError) { t.diff(from: @date, to: @date - 1) }
    assert_raises(ArgumentError) { t.validate(@reward, during: @date...@date) }
    assert_raises(ArgumentError) { t.reason(at: "2027-01-01") }
    assert_empty t.facts
  end
end
