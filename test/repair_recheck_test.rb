# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shop"

class RepairRecheckTest < CafeTest
  def setup
    @shop = ShopDemo.world
    @shop[:order].pickup = "12:00"
    @shop.source(:registry, name: "Registry")
    @shop.source(:staff, name: "Staff")
    @shop[:aya].assert_type!(:Member, source: :registry)
    @baseline = @shop.reason
    @shop.assert_not_type!(:aya, :Member, source: :staff)
    @protected = [:registry]
    @profiles = [ShopDemo::Checkout]
    @report = @shop.repairs(protect_sources: @protected, validate: @profiles, baseline: @baseline)
    @choice = @report.candidates.fetch(0)
  end

  def test_price_edit_is_preserved_and_previous_result_stays_stale
    @shop[:coffee].price = 650
    rejected = @report.apply_to(@shop, @choice)
    assert rejected.stale?
    assert_equal [500, 650], rejected.input_diff[:coffee].changed_properties[:price]
    check = @report.recheck(@shop, @choice)
    assert check.frozen?
    assert check.matched?
    assert_equal :matched, check.status
    assert_same @choice, check.previous
    refute_same @choice, check.candidate
    assert_equal [:coffee], check.diff.changed_ids
    assert_equal [500, 650], check.diff[:coffee].changed_properties[:price]
    assert_equal [:coffee], check.candidate.affected_ids
    assert_equal 1, check.explain.scan("500 → 650").size
    assert_equal rejected.input_diff.explain, check.input_diff.explain
    assert_equal 500, @choice.snapshot[:coffee].price
    assert_raises(Onto::InconsistencyError) { @shop.reason }
    result = check.apply_to(@shop, strict_methods: true)
    assert result.committed?
    assert_equal 10, result.snapshot[:order].points
    assert_equal 650, @shop[:coffee].price
    assert @report.apply_to(@shop, @choice).stale?
    assert check.apply_to(@shop).stale?
  end

  def test_subsequent_change_requires_fresh_review
    check = @report.recheck(@shop, @choice)
    assert check.diff.empty?
    assert check.input_diff.empty?
    @shop[:coffee].price = 610
    assert check.apply_to(@shop).stale?
    assert_raises(Onto::InconsistencyError) { @shop.reason }
    newer = check.report.recheck(@shop, check.candidate)
    assert newer.apply_to(@shop).committed?
  end

  def test_changed_rank_and_sources_do_not_select_another_edit
    weights = { staff: 3, registry: 2 }
    @shop.source(:lab, name: "Lab")
    weights[:lab] = 8
    report = @shop.repairs(source_weights: weights)
    original = report.candidates.first
    assert_equal :type, original.edits.first.kind
    weights.clear
    @shop[:aya].assert_type!(:Member, source: :lab)
    check = report.recheck(@shop, original)
    assert_same check.report.candidates.last, check.candidate
    assert_equal original.edits, check.candidate.edits
    assert_equal %i[lab registry], check.candidate.sources
    assert_includes check.explain, "撤回する事実の出典"
    assert_equal 10, check.candidate.rank[2]
    assert_equal :refuted, check.candidate.snapshot.classify(:aya, :Member)
  end

  def test_rechecks_original_profiles_and_accepts_extra_constraints
    soft = @shop.repairs(protect_sources: @protected, validate: @profiles, require_valid: false)
    @profiles.clear
    @shop[:order].pickup = nil
    assert_equal :not_found, @report.recheck(@shop, @choice).status
    check = soft.recheck(@shop, soft.candidates.fetch(0))
    assert check.matched?
    assert_equal [:pickup], check.candidate.violations.map(&:property)
    assert_includes check.explain, check.candidate.violations.first.message
    strict_price = Onto.profile(ShopDemo::Shop) { target(:Product) { max_value :price, 400 } }
    failure = check.apply_to(@shop, validate: strict_price)
    refute failure.committed?
    assert_equal %i[pickup price], failure.violations.map(&:property).sort
    assert_raises(Onto::InconsistencyError) { @shop.reason }
  end

  def test_protection_cannot_be_removed_by_mutating_the_options
    @protected.clear
    @shop.assert_not_type!(:aya, :Member, source: :registry)
    check = @report.recheck(@shop, @choice)
    assert_equal :not_found, check.status
    assert_equal [[:staff], %i[registry staff]], check.input_diff[:aya].changed_fact_sources[[:not_a, :Member, nil]]
    assert_includes check.explain, "registry"
    refute check.matched?
    assert_empty check.report.candidates
    assert_nil check.candidate
    assert_nil check.diff
    assert_raises(ArgumentError) { check.apply_to(@shop) }
    assert_raises(Onto::InconsistencyError) { @shop.reason }
  end

  def test_missing_source_in_policy_blocks_search
    @shop.retract_source!(:registry)
    check = @report.recheck(@shop, @choice)
    assert_equal :missing_sources, check.status
    assert_equal [:registry], check.input_diff.changed_sources
    assert_equal [:Member], check.input_diff[:aya].removed_assertions
    assert_equal [:registry], check.missing_sources
    assert check.missing_sources.frozen?
    assert_nil check.report
    assert_includes check.explain, "registry"
    assert_raises(ArgumentError) { check.apply_to(@shop) }
  end

  def test_resolved_conflict_does_not_trigger_a_retraction
    @shop.retract_not_type!(:aya, :Member)
    check = @report.recheck(@shop, @choice)
    assert_equal :resolved, check.status
    assert_nil check.diff
    assert_equal [:Member], check.input_diff[:aya].removed_negative_types
    assert_includes check.explain, "非所属を撤回した型"
    assert_empty check.report.conflicts
    assert_raises(ArgumentError) { check.apply_to(@shop) }
    assert @baseline.diff(@shop.reason).empty?
  end

  def test_truncated_search_is_not_reported_as_absence
    report = @shop.repairs(limit: 1, prefer_retracting: [:staff], source_weights: { registry: 2 })
    original = report.candidates.first
    assert_equal :not_a, original.edits.first.kind
    @shop.assert_not_type!(:aya, :Member, source: :registry)
    @shop[:aya].retract_type!(:Member)
    @shop[:aya].assert_type!(:Member)
    check = report.recheck(@shop, original)
    assert_equal :truncated, check.status
    assert check.report.truncated?
    assert_equal :type, check.report.candidates.first.edits.first.kind
    assert_nil check.candidate
    assert_raises(ArgumentError) { check.apply_to(@shop) }
  end

  def test_trial_budget_is_reused_when_new_conflicts_appear
    report = @shop.repairs(max_trials: 1)
    original = report.candidates.fetch(0)
    @shop.assert_not_type!(:coffee, :Coffee)
    check = report.recheck(@shop, original)
    assert_equal :truncated, check.status
    assert_equal 1, check.report.trials
    assert_equal [:Coffee], check.input_diff[:coffee].added_negative_types
    assert_empty check.report.candidates
  end

  def test_combined_edits_can_match_in_a_different_order
    build = lambda do |ids|
      w = Cafe.new_world
      ids.each { |id| w.individual(id, type: %i[Plant Dairy]) }
      w
    end
    report = build.call(%i[a b]).repairs(max_changes: 2)
    original = report.candidates.first
    reversed = build.call(%i[b a])
    check = report.recheck(reversed, original)
    assert check.matched?
    assert_equal original.edits.reverse, check.candidate.edits
    assert check.apply_to(reversed).committed?
  end

  def test_citation_on_the_retracted_fact_is_only_in_the_input_diff
    @shop.source(:lab, name: "Lab")
    report = @shop.repairs(protect_sources: [:registry])
    @shop.assert_not_type!(:aya, :Member, source: :lab)
    check = report.recheck(@shop, report.candidates.first)
    assert check.matched?
    assert check.diff.empty?
    assert_equal [[:staff], %i[lab staff]], check.input_diff[:aya].changed_fact_sources[[:not_a, :Member, nil]]
    @shop.retract_source!(:lab)
    assert_includes check.explain, "[:not_a, :Member, nil]"
  end

  def test_rejects_unrelated_schema_and_foreign_candidates
    assert_raises(ArgumentError) { @report.recheck(Cafe.new_world, @choice) }
    assert_raises(ArgumentError) { @report.recheck(@shop, @shop.repairs.candidates.first) }
    assert_raises(ArgumentError) { @report.recheck(@shop, nil) }
  end
end
