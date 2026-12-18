# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shop"
require "tmpdir"

class ApplyRepairTest < CafeTest
  def setup
    @shop = ShopDemo.world
    @shop[:order].pickup = "12:00"
    @shop.source(:registry, name: "Registry")
    @shop.source(:staff, name: "Staff")
    @shop[:aya].assert_type!(:Member, source: :registry)
    @before = @shop.reason
    @shop.assert_not_type!(:aya, :Member, source: :staff)
    @report = @shop.repairs(protect_sources: [:registry], validate: ShopDemo::Checkout)
    @choice = @report.candidates.fetch(0)
  end

  def test_apply_reasons_again_and_rejects_a_second_application
    old_record = @shop[:aya]
    result = @report.apply_to(@shop, @choice, strict_methods: true)
    assert result.committed?
    refute result.stale?
    refute_same @choice.snapshot, result.snapshot
    assert @choice.snapshot.diff(result.snapshot).empty?
    assert @before.diff(@shop.reason).empty?
    assert_equal 10, @shop.reason[:order].points
    assert_equal [:registry], result.snapshot.evidence(:aya, :Member).sources
    assert_includes old_record.negative_types, :Member
    refute @shop[:order].asserted_types.include?(:Reward)
    again = @report.apply_to(@shop, @choice)
    assert again.stale?
    refute again.committed?
    assert @before.diff(@shop.reason).empty?
  end

  def test_unrelated_edits_and_source_changes_are_not_overwritten
    changes = [
      ->(w) { w[:coffee].price = 650 },
      ->(w) { w[:order].close_property!(:items) },
      ->(w) { w[:order].set!(:pickup, "12:00", source: :staff) },
      ->(w) { w[:aya].assert_not_type!(:Member, source: :registry) },
      ->(w) { w.assert_not!(:order, :takeout, false) },
      ->(w) { w.assert_different!(:coffee, :aya) },
      ->(w) { w.assert_same!(:aya, :alias) },
      ->(w) { w.source(:extra, name: "Other") },
      ->(w) { w.individual(:new_order) }
    ]
    changes.each do |edit|
      target = @shop.dup
      edit.call(target)
      edited = target.dup
      result = @report.apply_to(target, @choice)
      assert result.stale?
      assert_kind_of Onto::StaleWorldError, result.error
      assert_nil result.snapshot
      assert target.same_facts?(edited)
      assert_includes target[:aya].negative_types, :Member
    end
  end

  def test_round_trip_of_inconsistent_inputs
    Dir.mktmpdir do |dir|
      path = File.join(dir, "shop.json")
      @shop.save(path)
      copy = ShopDemo::Shop.load_world(path)
      assert @shop.same_facts?(copy)
      assert @report.apply_to(copy, @choice).committed?
      assert @before.diff(copy.reason).empty?
      assert_raises(Onto::InconsistencyError) { @shop.reason }
    end
  end

  def test_cannot_bypass_search_validation_or_substitute_another_choice
    @shop[:order].pickup = nil
    report = @shop.repairs(validate: ShopDemo::Checkout, require_valid: false)
    choice = report.candidates.first
    result = report.apply_to(@shop, choice, validate: [])
    refute result.committed?
    assert_equal [:pickup], result.violations.map(&:property)
    assert_raises(Onto::InconsistencyError) { @shop.reason }
    assert_raises(ArgumentError) { @report.apply_to(@shop, choice) }
    assert_raises(ArgumentError) { @report.apply_to(@shop, @choice.with(edits: [])) }
    assert_raises(ArgumentError) { @report.apply_to(Cafe.new_world, @choice) }
    assert_raises(ArgumentError) { @report.apply_to(@shop, nil) }
  end

  def test_extra_validation_and_conflict_check_rollback
    low_prices = Onto.profile(ShopDemo::Shop) { target(:Product) { max_value :price, 400 } }
    result = @report.apply_to(@shop, @choice, validate: low_prices)
    refute result.committed?
    assert_equal [:price], result.violations.map(&:property)
    assert_raises(Onto::InconsistencyError) { @shop.reason }

    schema = Onto.define(prefix: "urn:repair:") do
      concept(:A) { def badge = :a }
      concept(:B) { def badge = :b }
    end
    w = schema.new_world
    w.individual(:x, type: %i[A B]).assert_not_type!(:A)
    report = w.repairs
    choice = report.candidates.find { |c| c.edits.first.kind == :not_a }
    result = report.apply_to(w, choice, strict_methods: true)
    refute result.committed?
    assert_equal %i[A B], result.method_conflicts[:x][:badge].sort
    assert_raises(Onto::InconsistencyError) { w.reason }
    assert report.apply_to(w, choice).committed?
  end

  def test_combined_edits_are_applied_together
    w = Cafe.new_world
    w.assert_same!(:left, :right)
    w.assert_different!(:left, :right)
    r = w.individual(:latte, type: :Drink)
    r.ingredients = %i[milk oat milk]
    r.assert_not!(:ingredients, :milk)
    report = w.repairs(max_changes: 2)
    choice = report.candidates.find { |c| c.edits.map(&:kind).sort == %i[same value] }
    result = report.apply_to(w, choice)
    assert result.committed?
    assert_equal [:oat], w[:latte].ingredients
    assert_empty w.asserted_identity_pairs
    assert choice.snapshot.diff(w.reason).empty?
  end
end
