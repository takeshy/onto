# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shop"

class ValidRepairsTest < Minitest::Test
  def setup
    @shop = ShopDemo.world
    @reward = Onto.contract(@shop.schema) { responds_to :order, :points, provided_by: :Reward }
    @options = { add: [[:type, :aya, :Member], [:value, :order, :pickup, "12:30"]],
                 validate: ShopDemo::Checkout, retract: [], max_changes: 2 }
  end

  def test_valid_superset_is_not_pruned_by_invalid_subset
    @shop[:aya].retract_type!(:Member)
    soft = @shop.repairs_for(@reward, **@options)
    assert_equal [:required_if], soft.candidates.first.violations.map(&:rule)
    refute soft.apply_to(@shop, soft.candidates.first).committed?

    report = @shop.repairs_for(@reward, **@options, require_valid: true)
    assert_equal 1, report.candidates.size
    assert_equal %i[responds_to required_if], report.violations.map(&:rule)
    candidate = report.candidates.first
    assert_equal %i[add_type add_value], candidate.edits.map(&:kind)
    assert_empty candidate.violations
    assert_nil @shop[:order].pickup
    check = report.recheck(@shop, candidate)
    assert check.matched?
    assert check.apply_to(@shop).committed?
    assert_equal "12:30", @shop[:order].pickup
    assert_equal 10, @shop.reason[:order].points
  end

  def test_profile_alone_can_trigger_search_and_resolution
    assert @shop.repairs_for(@reward, **@options).resolved?
    report = @shop.repairs_for(@reward, **@options, require_valid: true)
    refute report.resolved?
    assert_equal [:required_if], report.violations.map(&:rule)
    choice = report.candidates.fetch(0)
    assert_equal [:pickup], choice.edits.map(&:field)
    @shop[:order].pickup = "11:30"
    assert_equal :resolved, report.recheck(@shop, choice).status
  end

  def test_inconsistencies_protection_and_argument_guards
    @shop.assert_not_type!(:order, :Order)
    options = { validate: ShopDemo::Checkout, protect_types: { order: [:Order] },
                protect_facts: [[:value, :order, :takeout, true]], require_valid: true }
    assert_empty @shop.repairs(**options).candidates
    report = @shop.repairs_for(@reward, **@options.merge(options).except(:retract))
    assert_equal [%i[not_a add_value]], report.candidates.map { |c| c.edits.map(&:kind) }
    assert_raises(ArgumentError) { @shop.repairs(require_valid: 1) }
  end
end
