# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shop"

class RepairPolicyTest < CafeTest
  def setup
    @w = ShopDemo.world
    @w.source(:government, name: "Registry")
    @w.source(:manual_input, name: "Staff")
    @w[:aya].assert_type!(:Member, source: :government)
    @w[:order].pickup = "12:00"
    @baseline = @w.reason
    @w.assert_not_type!(:aya, :Member, source: :manual_input)
  end

  def test_preference_applies_before_result_limit
    report = @w.repairs(prefer_retracting: [:manual_input], limit: 1)
    assert report.truncated?
    assert_equal 1, report.candidates.size
    candidate = report.candidates.first
    assert_equal [:manual_input], candidate.sources
    assert_equal [:aya], candidate.affected_ids
    assert_nil candidate.lost_types
    assert_nil candidate.lost_methods
    assert_equal 10, candidate.snapshot[:order].points
    assert candidate.rank.frozen?
    assert_raises(Onto::InconsistencyError) { @w.reason }
  end

  def test_baseline_tracks_indirect_method_loss
    safe, costly = @w.repairs(baseline: @baseline, validate: ShopDemo::Checkout).candidates
    assert_empty safe.affected_ids
    assert_empty safe.lost_types
    assert_empty safe.lost_methods
    assert_equal [:government], costly.sources
    assert_equal %i[aya order], costly.affected_ids
    assert_equal({ aya: [:Member], order: [:Reward] }, costly.lost_types)
    assert_equal({ order: [:points] }, costly.lost_methods)
    assert costly.lost_methods.frozen?
    assert_empty costly.violations
    assert_equal [:government], @w.repairs(source_weights: { manual_input: 4 }).candidates.first.sources
  end

  def test_validation_overrides_preference
    w = ShopDemo.world
    w.source(:db, name: "DB")
    w[:order].set!(:pickup, "12:00", source: :db)
    w.assert_not!(:order, :pickup, "12:00")
    options = { validate: ShopDemo::Checkout, prefer_retracting: [:db] }
    strict = w.repairs(**options)
    assert_equal [:negative], strict.candidates.map { |candidate| candidate.edits.first.kind }
    good, bad = w.repairs(**options, require_valid: false).candidates
    assert_empty good.violations
    assert_equal [:pickup], bad.violations.map(&:property)
    assert_equal :negative, good.edits.first.kind
    assert_equal :value, bad.edits.first.kind
  end

  def test_protection_covers_joint_support_and_indirect_loss_of_closure
    assert_equal [[:manual_input]], @w.repairs(protect_sources: [:government]).candidates.map(&:sources)
    @w.assert_not_type!(:aya, :Member, source: :government)
    assert_empty @w.repairs(protect_sources: [:government], prefer_retracting: [:manual_input]).candidates

    w = Cafe.new_world
    w.source(:menu, name: "Menu")
    r = w.individual(:x, type: :Drink)
    r.ingredients = [:milk]
    r.close_property!(:ingredients, source: :menu)
    r.assert_not!(:ingredients, :milk)
    assert_equal [:negative], w.repairs(protect_sources: [:menu]).candidates.map { |c| c.edits.first.kind }
  end

  def test_invalid_options_and_search_bound
    assert_raises(ArgumentError) { @w.repairs(protect_sources: [:unknown]) }
    assert_raises(ArgumentError) { @w.repairs(prefer_retracting: :manual_input) }
    assert_raises(ArgumentError) { @w.repairs(source_weights: { government: -1 }) }
    assert_raises(ArgumentError) { @w.repairs(baseline: Cafe.new_world.reason) }
    assert_raises(ArgumentError) { @w.repairs(validate: Onto.profile(Cafe) {}) }
    report = @w.repairs(max_trials: 1, baseline: @baseline)
    assert report.truncated?
    assert_equal 1, report.trials
  end
end
