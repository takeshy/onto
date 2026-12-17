# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/combinations"

class CombinedExpressionTest < Minitest::Test
  Menu = CombinationDemo::Menu

  def test_direct_constraints_and_evidence
    s = CombinationDemo.world.reason
    assert_equal "special", s[:latte].badge
    assert_equal :refuted, s.classify(:latte, :Plain)
    assert_equal :entailed, s.classify(:latte, :Small)
    assert_equal :entailed, s.classify(:latte, :Choice)
    assert_includes s.explain(:latte, :Special), ":promo"
    assert_includes s.to_mermaid(:latte, :Special), "inferred"
    assert_includes s.to_turtle, "owl:hasValue true"
    assert_includes s.to_turtle, "owl:someValuesFrom :Bean"
    trial = s.what_if { |w| w[:latte].promo = nil }
    assert_equal :unknown, trial.after.classify(:latte, :Special)
    refute_respond_to trial.after[:latte], :badge
  end

  def test_reverse_inference_waits_for_other_branches_and_shares_with_alias
    w = Menu.new_world
    w.individual(:x, type: :Special)
    w.individual(:y)
    w.assert_same!(:x, :y)
    assert_equal :unknown, w.reason.classify_value(:x, :promo, true)
    w.assert_not_type!(:y, :Seasonal)
    s = w.reason
    assert_equal true, s[:x].promo
    assert_equal true, s[:y].promo
    refute_includes s.facts_to_turtle, ":promo true"
    w[:x].assert_type!(:Plain)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_negated_value_and_universal
    w = Menu.new_world
    w.individual(:d, type: [:Plain, :Choice]).items = [:bean]
    w.individual(:bean)
    assert_equal :unknown, w.reason.classify(:bean, :Bean)
    w.assert_not_type!(:d, :Seasonal)
    s = w.reason
    assert_equal :entailed, s.classify(:bean, :Bean)
    assert_equal :refuted, s.classify_value(:d, :promo, true)
    assert_equal :refuted, s.classify(:d, :Special)
    refute_includes s.facts_to_turtle, "NegativePropertyAssertion"
  end

  def test_denied_existential_with_negative_value_filler
    schema = Onto.define(prefix: "urn:denied:") do
      concept :AllEnabled do
        property :items
        property :enabled, type: :boolean
        equivalent_to complement_of(some_values_from(:items, is_a: complement_of(has_value(:enabled, true))))
      end
    end
    w = schema.new_world
    w.individual(:group, type: :AllEnabled).items = :item
    w.individual(:item)
    assert_equal :entailed, w.reason.classify_value(:item, :enabled, true)
    w.assert_not!(:item, :enabled, true)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_nested_reference_and_data_constraints
    schema = Onto.define(prefix: "urn:combo:") do
      concept(:Order) do
        property :items
        property :price, type: :integer
        equivalent_to some_values_from(:items, is_a: intersection_of(:Product, data_some_values_from(:price, lt: 500)))
      end
      concept(:Product)
      concept(:Cheap) { sub_class_of intersection_of(:Product, data_all_values_from(:price, lt: 500)) }
      concept(:High) { equivalent_to has_value(:price, 700) }
    end
    w = schema.new_world
    w.individual(:o).items = :p
    w.individual(:p, type: :Cheap).price = 450
    s = w.reason
    assert_equal :entailed, s.classify(:o, :Order)
    assert_equal :refuted, s.classify(:p, :High)
    w[:p].price = 700
    assert_raises(Onto::InconsistencyError) { w.reason }
  end
end
