# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shop"

class RepairProtectionTest < CafeTest
  def test_cannot_avoid_checkout_by_removing_order
    shop = ShopDemo.world
    shop.assert_not_type!(:order, :Order)
    assert_empty shop.repairs(validate: ShopDemo::Checkout).candidates.first.violations
    options = { validate: ShopDemo::Checkout, protect_types: { order: [:Order] } }
    assert_empty shop.repairs(**options).candidates
    report = shop.repairs(**options, require_valid: false)
    assert_equal [:not_a], report.candidates.map { |c| c.edits.first.kind }
    result = report.apply_to(shop, report.candidates.first)
    assert_equal [:pickup], result.violations.map(&:property)
    refute result.committed?
  end

  def test_protect_inferred_type_and_method_on_dependent_individual
    shop = ShopDemo.world
    shop.assert_not_type!(:aya, :Member)
    methods = { order: [:points] }
    report = shop.repairs(protect_methods: methods, limit: 1)
    choice = report.candidates.first
    assert_equal :not_a, choice.edits.first.kind
    assert_equal 10, choice.snapshot[:order].points
    methods[:order].clear
    check = report.recheck(shop, choice)
    assert check.matched?
    assert_equal [:not_a], check.report.candidates.map { |c| c.edits.first.kind }
    assert_equal [:not_a], shop.repairs(protect_types: { order: [:Reward] }).candidates.map { |c| c.edits.first.kind }
  end

  def test_protect_explicit_facts_and_closure
    w = Cafe.new_world
    d = w.individual(:x, type: :Drink)
    d.ingredients = [:milk]
    d.close_property!(:ingredients)
    d.assert_not!(:ingredients, :milk)
    assert_equal [:negative], w.repairs(protect_facts: [[:closed, :x, :ingredients]]).candidates.map { |c| c.edits.first.kind }
    assert_empty w.repairs(protect_facts: [[:negative, :x, :ingredients, :milk],
                                           [:value, :x, :ingredients, :milk]]).candidates
    w = Cafe.new_world
    w.assert_same!(:a, :b)
    w.assert_different!(:a, :b)
    assert_equal [:different], w.repairs(protect_facts: [[:same, :b, :a]]).candidates.map { |c| c.edits.first.kind }
  end

  def test_cited_facts_and_joint_protections_survive_recheck
    w = ShopDemo.world
    w.source(:db, name: "DB")
    w[:order].set!(:takeout, false, source: :db)
    facts = w.reason.facts_from(:db)
    w.assert_not!(:order, :takeout, false)
    report = w.repairs(protect_facts: facts)
    assert_equal [:negative], report.candidates.map { |c| c.edits.first.kind }
    assert report.recheck(w, report.candidates.first).matched?
    assert_empty w.repairs(protect_facts: [[:type, :aya, :Order]]).candidates
  end

  def test_invalid_options
    w = ShopDemo.world
    assert_raises(ArgumentError) { w.repairs(protect_types: { order: [:Missing] }) }
    assert_raises(ArgumentError) { w.repairs(protect_methods: { order: "points" }) }
    assert_raises(ArgumentError) { w.repairs(protect_facts: [[:value, :order, :pickup]]) }
    assert_raises(ArgumentError) { w.repairs(protect_facts: [[:other, :a, :b]]) }
  end
end
