# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shop"

class ContractTest < CafeTest
  def setup
    @shop = ShopDemo.world
    @reward = Onto.contract(ShopDemo::Shop) do
      entails :order, :Order
      entails :order, :Reward
      responds_to :order, :points
    end
  end

  def test_three_valued_requirements_are_distinct_from_missing_individuals
    w = Cafe.new_world
    w.individual(:x, type: :Plant)
    c = Onto.contract(Cafe) do
      refutes :x, :Dairy
      unknown :x, :CoffeeBean
      unknown :missing, :Dairy
    end
    assert c.frozen?
    result = c.validate(w.reason)
    assert_equal [:missing], result.violations.map(&:value)
    assert result.violations.frozen?
    w.individual(:missing)
    assert c.validate(w.reason).valid?
    w[:x].assert_type!(:CoffeeBean)
    assert_equal [:entailed], c.validate(w.reason).violations.map(&:value)
  end

  def test_transaction_aggregates_business_and_inference_failures
    before = @shop.reason
    failure = @shop.transaction(validate: ShopDemo::Checkout, ensure_contract: @reward) do |w|
      w[:aya].retract_type!(:Member)
    end
    refute failure.committed?
    assert_nil failure.error
    assert_equal %i[required_if entails responds_to], failure.violations.map(&:rule)
    assert_equal [:unknown, false], failure.violations.drop(1).map(&:value)
    assert before.diff(@shop.reason).empty?
    assert @shop.transaction(validate: ShopDemo::Checkout, ensure_contract: [@reward]) { |d| d[:order].pickup = "12:30" }.committed?
  end

  def test_contract_filters_search_and_is_checked_on_recheck_and_apply
    @shop.assert_not_type!(:aya, :Member)
    report = @shop.repairs(ensure_contract: @reward)
    assert_equal [:not_a], report.candidates.map { |c| c.edits.first.kind }
    check = report.recheck(@shop, report.candidates.first)
    assert_equal 1, check.report.candidates.size
    extra = Onto.contract(ShopDemo::Shop) { refutes :aya, :Member }
    refute check.apply_to(@shop, ensure_contract: extra).committed?
    assert check.apply_to(@shop).committed?
  end

  def test_contract_checks_diffs_and_does_not_invoke_behavior
    proposal = @shop.dup
    proposal[:order].items = []
    refute @shop.fact_diff(proposal).apply_to(@shop, ensure_contract: @reward).committed?
    schema = Onto.define(prefix: "urn:contract:") { concept(:A) { def badge = raise("called") } }
    w = schema.new_world
    w.individual(:x, type: :A)
    assert Onto.contract(schema) { responds_to :x, :badge }.validate(w.reason).valid?
  end

  def test_rejects_wrong_schema_empty_and_invalid_definitions
    assert_raises(ArgumentError) { Onto.contract(Cafe) }
    assert_raises(ArgumentError) { Onto.contract(Cafe) {} }
    assert_raises(ArgumentError) { Onto.contract(Cafe) { entails :x, :Missing } }
    assert_raises(ArgumentError) { @reward.validate(Cafe.new_world.reason) }
    assert_raises(ArgumentError) { Cafe.new_world.transaction(ensure_contract: @reward) { flunk } }
    assert_raises(ArgumentError) { @shop.repairs(ensure_contract: ShopDemo::Checkout) }
  end
end
