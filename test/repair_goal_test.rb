# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shop"

class RepairGoalTest < CafeTest
  def setup
    @w = ShopDemo.world
    @reward = Onto.contract(@w.schema) do
      entails :order, :Reward
      responds_to :order, :points, provided_by: :Reward
    end
    @member = [:type, :aya, :Member]
    @coffee = [:value, :order, :items, :coffee]
  end

  def test_consistent_world_needs_permission_to_add_and_decision_to_apply
    @w[:aya].retract_type!(:Member)
    before = @w.reason
    assert_empty @w.repairs(ensure_contract: @reward).candidates
    denied = @w.repairs_for(@reward)
    assert_empty denied.conflicts
    refute denied.resolved?
    assert_equal %i[entails responds_to], denied.violations.map(&:rule)
    assert_empty denied.candidates
    report = @w.repairs_for(@reward, add: [@member, @member], retract: [], baseline: before)
    assert_equal 1, report.trials
    choice = report.candidates.fetch(0)
    assert_equal [:add_type], choice.edits.map(&:kind)
    assert_equal [:points], choice.added_methods[:order]
    assert_includes choice.explain, "Member"
    assert_equal 10, choice.snapshot[:order].points
    refute_respond_to @w.reason[:order], :points
    assert report.apply_to(@w, choice).committed?
    assert_equal 10, @w.reason[:order].points
    assert_equal :resolved, report.recheck(@w, choice).status
    assert @w.repairs_for(@reward).resolved?
  end

  def test_combined_hypotheses_preserve_other_facts_and_sources
    @w.source(:catalog, name: "catalog")
    @w[:order].set!(:items, [:tea], source: :catalog)
    @w[:aya].retract_type!(:Member)
    options = { add: [@member, @coffee], retract: [], protect_sources: [:catalog] }
    assert_empty @w.repairs_for(@reward, **options).candidates
    report = @w.repairs_for(@reward, **options, max_changes: 2)
    choice = report.candidates.fetch(0)
    assert_equal %i[add_type add_value], choice.edits.map(&:kind)
    assert_equal [:tea], @w[:order].items
    assert_empty choice.sources
    assert report.apply_to(@w, choice).committed?
    assert_equal [:tea, :coffee], @w[:order].items
    assert_equal({ [:value, :items, :tea] => [:catalog] }, @w[:order].fact_sources)
  end

  def test_closed_list_needs_explicitly_permitted_withdrawal
    @w[:order].items = []
    @w[:order].close_property!(:items)
    closure = [:closed, :order, :items]
    options = { add: [@coffee], max_changes: 2 }
    assert_empty @w.repairs_for(@reward, **options, retract: []).candidates
    assert_empty @w.repairs_for(@reward, **options, protect_facts: [closure]).candidates
    report = @w.repairs_for(@reward, **options, retract: [closure])
    choice = report.candidates.fetch(0)
    assert_equal %i[closed add_value], choice.edits.map(&:kind)
    assert_equal [[:order, :items]], choice.opened_properties
    assert report.apply_to(@w, choice).committed?
    refute @w[:order].closed?(:items)
    assert_equal [:coffee], @w[:order].items
  end

  def test_no_silent_scalar_overwrite_and_boolean_false
    contract = Onto.contract(@w.schema) { entails_value :order, :takeout, false }
    old = [:value, :order, :takeout, true]
    options = { add: [[:value, :order, :takeout, false]], max_changes: 2 }
    assert_empty @w.repairs_for(contract, **options, retract: []).candidates
    assert_empty @w.repairs_for(contract, **options, protect_facts: [old]).candidates
    report = @w.repairs_for(contract, **options, retract: [old])
    assert_equal %i[value add_value], report.candidates.first.edits.map(&:kind)
    assert report.apply_to(@w, report.candidates.first).committed?
    assert_equal false, @w[:order].takeout
  end

  def test_withdrawal_alone_can_restore_unknown_and_requires_recheck
    @w.assert_not!(:order, :items, :milk)
    c = Onto.contract(@w.schema) { unknown_value :order, :items, :milk }
    report = @w.repairs_for(c)
    choice = report.candidates.fetch(0)
    assert_equal [:negative], choice.edits.map(&:kind)
    @w[:coffee].price = 700
    assert report.apply_to(@w, choice).stale?
    check = report.recheck(@w, choice)
    assert check.matched?
    assert check.apply_to(@w).committed?
    assert_equal 700, @w[:coffee].price
  end

  def test_no_candidate_for_unapproved_or_inconsistent_hypothesis
    @w[:aya].retract_type!(:Member)
    @w.assert_not_type!(:aya, :Member)
    options = { add: [@member], max_changes: 2 }
    assert_empty @w.repairs_for(@reward, **options, retract: []).candidates
    assert_empty @w.repairs_for(@reward, **options, protect_facts: [[:not_a, :aya, :Member]]).candidates
    report = @w.repairs_for(@reward, **options)
    assert_equal %i[not_a add_type], report.candidates.first.edits.map(&:kind)
    @w[:aya].assert_type!(:Member)
    repair = @w.repairs_for(@reward, **options)
    refute_empty repair.conflicts
    assert_empty repair.violations
    assert_equal [:not_a], repair.candidates.map { |item| item.edits.first.kind }
  end

  def test_recheck_preserves_options_and_apply_checks_profiles_and_contracts
    @w[:aya].retract_type!(:Member)
    report = @w.repairs_for(@reward, add: [@member], retract: [], validate: ShopDemo::Checkout,
                            require_valid: false)
    @member.clear
    choice = report.candidates.first
    assert_equal [:required_if], choice.violations.map(&:rule)
    refute report.apply_to(@w, choice).committed?
    @w[:order].pickup = "12:30"
    check = report.recheck(@w, choice)
    assert check.matched?
    forbid = Onto.contract(@w.schema) { refutes :aya, :Member }
    refute check.apply_to(@w, ensure_contract: forbid).committed?
    assert check.apply_to(@w).committed?
  end

  def test_search_limits_and_invalid_hypotheses
    @w[:aya].retract_type!(:Member)
    limited = @w.repairs_for(@reward, add: [[:type, :aya, :Customer], @member], max_trials: 1)
    assert limited.truncated?
    assert_equal 1, limited.trials
    assert_empty limited.candidates
    assert_raises(ArgumentError) { @w.repairs_for(nil) }
    assert_raises(ArgumentError) { @w.repairs_for(Onto.contract(Cafe) { entails :x, :Drink }) }
    assert_raises(ArgumentError) { @w.repairs_for(@reward, add: [[:closed, :order, :items]]) }
    assert_raises(ArgumentError) { @w.repairs_for(@reward, add: [[:value, :coffee, :price, "0"]]) }
    assert_raises(ArgumentError) { @w.repairs_for(@reward, retract: true) }
    assert_raises(ArgumentError) { @w.repairs_for(@reward, max_changes: 0) }
  end
end
