# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shop"
require_relative "../examples/origins"

class ValueContractTest < Minitest::Test
  def test_derived_relations_and_rollback
    w = OriginsDemo.new_world
    w.individual(:grain)
    w[:oats].made_from = [:grain]
    c = Onto.contract(w.schema) do
      entails_value :latte, :ingredients, :oat_milk
      entails_value :latte, :derived_from, :grain
      entails_value :grain, :source_for, :latte
      entails_value :latte, :pairs_with, :cookie
    end
    assert c.validate(w.reason).valid?
    result = w.transaction(ensure_contract: c) { |d| d[:oats].made_from = [] }
    refute result.committed?
    assert_equal %i[derived_from source_for], result.violations.map(&:property)
    assert_equal [:unknown, :unknown], result.violations.map(&:value)
    assert_equal [:grain], w[:oats].made_from
  end

  def test_missing_subject_open_refuted_and_false_literal
    w = ShopDemo.world
    w[:order].takeout = false
    w.assert_not!(:order, :items, :milk)
    code = +"A12"
    c = Onto.contract(w.schema) do
      entails_value :order, :code, code
      entails_value :order, :takeout, false
      entails_value :coffee, :price, 500
      refutes_value :order, :items, :milk
      unknown_value :order, :items, :sugar
      unknown_value :missing, :items, :coffee
    end
    code.clear
    assert_equal [:missing], c.validate(w.reason).violations.map(&:value)
    w.individual(:missing)
    assert c.validate(w.reason).valid?
    w.retract_not!(:order, :items, :milk)
    w.assert_not!(:order, :items, :sugar)
    assert_equal %i[unknown refuted], c.validate(w.reason).violations.map(&:value)
  end

  def test_spec_and_invalid_input
    result = Onto.spec(ShopDemo::Shop) do
      scenario("value") do
        individual(:o, type: :Order).items = [:c]
        entails_value :o, :items, :c
        unknown_value :o, :items, :other
      end
    end
    assert_equal 2, result.assertions
    [[:items, nil], [:items, [:milk]], [:missing, true], [:price, "10"]].each do |prop, value|
      assert_raises(ArgumentError) { Onto.contract(ShopDemo::Shop) { entails_value :order, prop, value } }
    end
  end
end
