# frozen_string_literal: true

require_relative "test_helper"

class SchemaEntailmentTest < Minitest::Test
  def test_union_common_parent_and_separate_bounds_are_order_independent
    s = Onto.define(prefix: "urn:choices:") do
      concept(:Choice) { equivalent_to union_of(:Coffee, :Tea) }
      concept(:Drink) { property :items }
      concept(:Coffee) { sub_class_of :Drink }
      concept(:Tea) { sub_class_of :Drink }
      concept(:Two) do
        sub_class_of min_cardinality(:items, 2)
        sub_class_of max_cardinality(:items, 2)
      end
      concept(:Pair) { equivalent_to exact_cardinality(:items, 2) }
      concept(:TwoDrinks) do
        sub_class_of :Two
        sub_class_of all_values_from(:items, is_a: :Drink)
      end
      concept(:DrinkPair) { equivalent_to exact_cardinality(:items, 2, is_a: :Drink) }
      concept(:Mixed) do
        sub_class_of min_cardinality(:items, 1, is_a: :Coffee)
        sub_class_of min_cardinality(:items, 1, is_a: :Tea)
        sub_class_of max_cardinality(:items, 2, is_a: :Coffee)
      end
    end
    [[:Choice, :Drink], [:Two, :Pair], [:TwoDrinks, :DrinkPair]].each do |child, parent|
      assert_equal :entailed, s.subsumption(child, parent)
      w = s.new_world
      w.individual(:example, type: child)
      assert_equal :entailed, w.reason.classify(:example, parent)
    end
    assert_equal :unknown, s.subsumption(:Choice, :Tea)
    assert_equal :unknown, s.subsumption(:Two, :DrinkPair)
    assert_equal :unknown, s.subsumption(:Mixed, :Pair)
    assert_equal :unknown, s.subsumption(:Mixed, :DrinkPair)
    assert_includes s.explain_subsumption(:Choice, :Drink), ":Coffee"
  end

  Menu = Onto.define(prefix: "urn:orders:") do
    concept(:Order) { property :items, multiple: true }
    concept(:DiscountOrder) do
      equivalent_to some_values_from(:items, is_a: :Cheap)
      def discount = 50
    end
    concept(:LunchOrder) do
      sub_class_of :Order
      sub_class_of some_values_from(:items, is_a: :LunchOffer)
    end
    concept(:Cheap) do
      property :price, type: :integer
      equivalent_to data_some_values_from(:price, lt: 500)
    end
    concept(:LunchOffer) { equivalent_to data_some_values_from(:price, gte: 300, lt: 500) }
    concept(:Voucher) do
      property :order
      equivalent_to some_values_from(:order, is_a: :DiscountOrder)
    end
  end

  def test_explicit_negative_propagates_down_inferred_subclasses_only
    w = Menu.new_world
    w.source(:policy, name: "Policy")
    w.individual(:a).assert_not_type!(:DiscountOrder, source: :policy)
    w.individual(:b).assert_not_type!(:LunchOrder)
    snap = w.reason
    assert_equal :refuted, snap.classify(:a, :LunchOrder)
    assert_equal :unknown, snap.classify(:b, :DiscountOrder)
    assert_equal [:policy], snap.evidence(:a, :LunchOrder).sources
    assert_includes snap.explain_not(:a, :LunchOrder), ":LunchOffer は :Cheap"
    w[:a].retract_not_type!(:DiscountOrder)
    after = w.reason(previous: snap)
    assert_equal :unknown, after.classify(:a, :LunchOrder)
    assert_includes snap.diff(after)[:a].no_longer_refuted_types, :LunchOrder
  end

  def test_subsumption_without_a_named_item_propagates_with_sources_and_can_be_retracted
    w = Menu.new_world
    w.source(:menu, name: "Menu")
    w.individual(:other)
    w.individual(:order).assert_type!(:LunchOrder, source: :menu)
    w.individual(:voucher).order = :order
    assert_equal :entailed, Menu.subsumption(:LunchOrder, :DiscountOrder)
    before = w.reason
    assert_equal :entailed, before.classify(:order, :DiscountOrder)
    assert_equal 50, before[:order].discount
    assert_nil before[:order].items
    assert_equal :entailed, before.classify(:voucher, :Voucher)
    assert_equal [:menu], before.method_evidence(:order, :discount).sources
    assert_includes before.explain(:order, :DiscountOrder), ":LunchOrder"
    assert_includes before.explain_method(:order, :discount), ":LunchOffer は :Cheap に含まれます"
    assert_includes before.to_mermaid(:order, :DiscountOrder), ":LunchOrder"
    refute_includes before.facts_to_turtle, ":order a :DiscountOrder"
    w[:order].retract_type!(:LunchOrder)
    after = w.reason(previous: before)
    assert after.incremental?
    assert_equal :unknown, after.classify(:voucher, :Voucher)
    refute_respond_to after[:order], :discount
    assert_equal 50, before[:order].discount
    assert_empty after.diff(w.reason).changed_ids
  end
end
