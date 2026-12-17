# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/members"
require_relative "../examples/offers"
require_relative "../examples/shifts"

class WhatIfTest < CafeTest
  def test_what_if_reasons_on_copied_facts_and_reports_indirect_effects
    CafeDemo.close_ingredients(@world)
    original = @world.reason
    trial = @world.what_if { |copy| copy[:oat_milk].open_property!(:made_from) }
    assert trial.success?, trial.explain
    assert_predicate trial, :frozen?
    assert_same trial.after, trial.snapshot
    assert_empty trial.issues
    assert_empty trial.conflicts
    assert_equal [:oat_latte, :oat_milk], trial.diff.changed_ids.sort
    assert_equal [:allergy_badge], trial.diff[:oat_latte].removed_methods
    assert_equal [:NonDairyIngredient], trial.diff[:oat_milk].removed_types
    assert_includes trial.explain, ":made_from が未閉鎖"
    assert_respond_to trial.before[:oat_latte], :allergy_badge
    refute_respond_to trial.after[:oat_latte], :allergy_badge
    assert_same trial.after[:oat_milk], trial.after[:oat_latte].ingredients.last
    refute_same trial.before[:oat_milk], trial.after[:oat_milk]
    assert original.diff(@world.reason).empty?
    assert @world[:oat_milk].closed?(:made_from)
  end

  def test_snapshot_trials_do_not_follow_subsequent_edits_and_can_be_branched
    CafeDemo.close_ingredients(@world)
    source = @world.reason
    @world[:oat_latte].ingredients = [:cow_milk]
    captured = nil
    trial = source.what_if do |copy|
      captured = copy
      copy[:oat_latte].note = "first"
      copy.individual(:bonus, type: :Drink)
    end
    assert_same source, trial.before
    captured[:oat_latte].note = "edited again"
    assert_equal "first", trial.after[:oat_latte].note
    assert_equal :added, trial.diff[:bonus].status
    assert_respond_to trial.after[:oat_latte], :allergy_badge
    refute_respond_to @world.reason[:oat_latte], :allergy_badge
    assert_raises(KeyError) { @world[:bonus] }
    branch = trial.after.what_if { |copy| copy[:oat_latte].ingredients = [:espresso, :cow_milk] }
    assert_same trial.after, branch.before
    refute_respond_to branch.after[:oat_latte], :allergy_badge
    assert_equal "first", branch.after[:oat_latte].note
    assert_respond_to source[:oat_latte], :allergy_badge
    assert_equal [:cow_milk], @world[:oat_latte].ingredients
  end

  def test_to_world_preserves_only_asserted_identity_edges_and_types
    w = MembersDemo.new_world
    w.assert_same!(:extra, :alias)
    w.assert_different!(:app, :entry)
    w.assert_not!(:app, :number, "C")
    s = w.reason
    copy = s.to_world
    assert_equal s.facts_to_turtle, copy.reason.facts_to_turtle
    assert_equal Set[[:alias, :extra]], copy.asserted_identity_pairs
    assert_equal Set[:Member], copy[:store].asserted_types
    assert_equal [:west], copy[:store].shop
    assert_empty copy[:store].negative_assertions
    assert_equal Set[[:number, "C"]], copy[:app].negative_assertions
    refute_same s.records[:store], copy[:store]
    copy[:store].number = "B"
    copy.retract_same!(:extra, :alias)
    copy.retract_different!(:app, :entry)
    copy.retract_not!(:app, :number, "C")
    after = copy.reason
    refute after.same_as?(:app, :store)
    refute after.same_as?(:alias, :extra)
    refute after.different?(:app, :entry)
    refute_respond_to after[:store], :gold_badge
    assert_equal :unknown, after.classify_value(:app, :number, "C")
    assert_respond_to s[:store], :gold_badge
    assert s.diff(w.reason).empty?
    assert_raises(ArgumentError) { Onto::World.new(Cafe, source: s) }
  end

  def test_conflicts_are_explained_without_returning_a_partial_snapshot
    w = ShiftsDemo.new_world
    result = w.what_if { |copy| copy[:aya].assigned = :morning }
    refute result.success?
    assert_nil result.diff
    assert_nil result.after
    assert_nil result.snapshot
    assert_equal :reasoning, result.issues.first.stage
    assert_equal [:negative_property, :requirement], result.conflicts.map(&:kind)
    assert_equal result.conflicts.map(&:message).join("\n"), result.explain
    assert_includes result.conflicts.first.to_mermaid, "明示した否定"
    assert_raises(FrozenError) { result.issues.first.message.clear }
    assert_raises(FrozenError) { result.conflicts.clear }
    assert_equal :refuted, w.reason.classify(:aya, :Opener)
    repair = result.before.what_if do |copy|
      copy.retract_not!(:aya, :assigned, :morning)
      copy[:aya].assigned = :morning
    end
    assert_equal "開店準備", repair.snapshot[:aya].duty
    assert_equal [[:assigned, :morning]], repair.diff[:aya].removed_negatives
  end

  def test_projection_failure_is_separate_from_an_ontology_conflict
    s = Onto.define(prefix: "urn:whatif:") do
      concept(:Node) { property :link, multiple: false }
    end
    w = s.new_world
    w.individual(:a).link = :x
    w.individual(:b).link = :y
    result = w.what_if { |copy| copy.assert_same!(:a, :b) }
    refute result.success?
    assert_nil result.after
    assert_nil result.diff
    assert_empty result.conflicts
    assert_equal :reasoning, result.issues.first.stage
    assert_includes result.explain, "multiple: true"
    assert_empty w.asserted_identity_pairs
  end

  def test_bad_edits_propagate_and_a_bad_baseline_does_not_run_the_block
    source = @world.reason
    assert_raises(ArgumentError) { @world.what_if }
    assert_raises(ArgumentError) { source.what_if }
    assert_raises(KeyError) { @world.what_if { |copy| copy[:absent].note = "x" } }
    error = assert_raises(ArgumentError) do
      source.what_if do |copy|
        copy[:oat_latte].note = "pending"
        raise ArgumentError, "bad edit"
      end
    end
    assert_equal "bad edit", error.message
    assert source.diff(@world.reason).empty?
    @world.assert_not!(:oat_latte, :ingredients, :espresso)
    assert_raises(Onto::InconsistencyError) { @world.what_if { flunk "invalid baseline" } }
  end

  def test_method_collision_is_a_successful_trial_and_can_be_removed
    w = OffersDemo.new_world
    trial = w.what_if { |copy| copy[:order].coupon = "SPRING" }
    assert trial.success?
    assert_empty trial.conflicts
    assert_equal "会員割引", trial.before[:order].offer
    assert_equal "春のクーポン", trial.after[:order].offer
    assert_equal [:MemberOffer, :CouponOffer], trial.diff[:order].changed_method_owners[:offer]
    providers = %i[CouponOffer MemberOffer]
    assert_equal [nil, providers], trial.diff[:order].changed_method_conflicts[:offer]
    assert_raises(FrozenError) { trial.diff[:order].changed_method_conflicts[:offer].clear }
    assert_raises(Onto::MethodConflictError) { trial.after.check_method_conflicts! }
    resolved = trial.after.what_if { |copy| copy[:order].member = false }
    assert_empty resolved.diff[:order].changed_method_owners
    assert_equal [providers, nil], resolved.diff[:order].changed_method_conflicts[:offer]
    assert_empty resolved.after.method_conflicts
    assert_nil w[:order].coupon
  end

  def test_noop_does_not_promote_derived_values_or_repeat_projection_of_the_baseline
    hooks = []
    s = Onto.define(prefix: "urn:whatif:") do
      concept :Node do
        property :tag, type: :string
        sub_class_of has_value(:tag, "inferred")
        define_singleton_method(:extended) { |_| hooks << :node }
      end
    end
    w = s.new_world
    w.individual(:x, type: :Node)
    before = w.reason
    trial = before.what_if { |copy| assert_nil copy[:x].tag }
    assert_equal [:node, :node], hooks
    assert_equal "inferred", trial.after[:x].tag
    assert trial.diff.empty?
    assert_empty trial.explain
    assert_equal before.to_turtle, trial.after.to_turtle
  end
end
