# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/drink_offer"

class QualifiedPropertyBoundsTest < Minitest::Test
  Shop = DrinkOfferDemo::Shop

  def order(*types)
    world = Shop.new_world
    world.individual(:order, type: types)
    world
  end

  def test_empty_property_makes_a_required_reference_impossible
    assert_raises(Onto::InconsistencyError) { order(:NeedBoth).reason }
    assert_includes Shop.unsatisfiable_concepts, :NeedBoth
    assert_includes Shop.explain_unsatisfiable(:NeedBoth), ":paid"
    s = order(:Order).reason
    assert_equal :refuted, s.classify_value(:order, :both, :unknown)
    assert_equal :unknown, s.classify_value(:order, :paid, :unknown)
    assert_includes s.negative_evidence(:order, :both, :unknown).to_text, "排他"
  end

  def test_typed_minima_on_disjoint_properties_add
    s = order(:TwoPaidDrinks, :FreeDrink).reason
    assert_equal :entailed, s.classify(:order, :ThreeDrinks)
    assert_includes s.explain(:order, :ThreeDrinks), "排他"
    assert_includes s.to_mermaid(:order, :ThreeDrinks), "Drink"
    assert_empty Array(s.property_value(:order, :items))
  end

  def test_typed_minimum_conflicts_with_typed_upper_bound
    error = assert_raises(Onto::InconsistencyError) do
      order(:TwoPaidDrinks, :FreeDrink, :MaxTwoDrinks).reason
    end
    assert error.conflicts.any? { |c| c.to_text.include?("Drink") && c.to_text.include?("排他") }
  end

  def test_typed_limit_does_not_forbid_a_free_cake
    w = order(:TwoPaidDrinks, :MaxTwoDrinks)
    w.individual(:coffee, type: :Coffee)
    w.individual(:cake, type: :Cake)
    w[:order].gifts = [:cake]
    before = w.reason
    assert_equal :entailed, before.classify(:order, :NoFreeDrink)
    assert_equal :refuted, before.classify_value(:order, :gifts, :coffee)
    assert_equal :entailed, before.classify_value(:order, :gifts, :cake)
    assert_equal w.to_turtle, before.to_turtle
    w[:order].retract_type!(:MaxTwoDrinks)
    after = w.reason(previous: before)
    assert_equal :unknown, after.classify(:order, :NoFreeDrink)
    assert_equal :entailed, before.classify(:order, :NoFreeDrink)
  end

  def test_range_implies_universal_even_without_values
    w = order(:Order)
    s = w.reason
    assert_equal :entailed, s.classify(:order, :BeveragesAreDrinks)
    assert_equal :entailed, Shop.subsumption(:Order, :BeveragesAreDrinks)
    assert_includes s.explain(:order, :BeveragesAreDrinks), "range"
    assert_includes s.to_mermaid(:order, :BeveragesAreDrinks), "range"
    assert_empty Array(s.property_value(:order, :beverages))
    assert_equal w.to_turtle, s.to_turtle
  end

  def test_empty_branch_propagates_to_descendants_and_allows_zero_values
    schema = Onto.define(prefix: "urn:empty:") do
      concept(:Required) { sub_class_of some_values_from(:child, is_a: :Item) }
      concept(:Named) { sub_class_of has_value(:child, :cake) }
      concept(:None) { equivalent_to exact_cardinality(:child, 0) }
      concept(:OnlyItems) { equivalent_to all_values_from(:child, is_a: :Item) }
      concept(:Item)
      concept :Order do
        property :child, sub_property_of: :both
        property :both, sub_property_of: %i[left right]
        property :left
        property :right, disjoint_with: :left
      end
    end
    assert_equal %i[Named Required], schema.unsatisfiable_concepts
    assert_equal :entailed, schema.subsumption(:Order, :None)
    w = schema.new_world
    w.individual(:order, type: :Order)
    s = w.reason
    assert_equal :entailed, s.classify(:order, :None)
    assert_equal :entailed, s.classify(:order, :OnlyItems)
    assert_equal :refuted, s.classify(:order, :Required)
    assert_equal :refuted, s.classify_value(:order, :child, :cake)
    w[:order].child = :cake
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_only_known_drinks_are_forced_into_the_paid_branch
    w = order(:MaxTwoDrinks, :TwoPaidDrinks)
    w.individual(:x, type: :Coffee)
    w.individual(:y)
    w.individual(:cake, type: :Cake)
    w[:order].items = %i[x y cake]
    before = w.reason
    assert_equal :entailed, before.classify_value(:order, :paid, :x)
    assert_equal :unknown, before.classify_value(:order, :paid, :y)
    assert_equal :unknown, before.classify_value(:order, :paid, :cake)
    assert_includes before.value_evidence(:order, :paid, :x).to_text, "Coffee"
    assert_equal w.to_turtle, before.to_turtle
    w[:x].retract_type!(:Coffee)
    after = w.reason(previous: before)
    assert_equal :unknown, after.classify_value(:order, :paid, :x)
    assert_equal [:x], before.property_value(:order, :paid)
  end

  def test_observed_paid_drinks_must_be_distinct
    w = order(:MaxTwoDrinks)
    w.individual(:a, type: :Drink)
    w.individual(:b, type: :Coffee)
    w[:order].paid = %i[a b]
    assert_equal :unknown, w.reason.classify(:order, :NoFreeDrink)
    w.assert_different!(:a, :b)
    s = w.reason
    assert_equal :entailed, s.classify(:order, :NoFreeDrink)
    assert_includes s.explain(:order, :NoFreeDrink), "別個体"
  end

  def test_denied_branch_excludes_the_type_only_when_full
    w = order(:TwoPaidDrinks, :MaxTwoDrinks)
    w.individual(:x)
    w[:order].items = [:x]
    w.assert_not!(:order, :paid, :x)
    s = w.reason
    assert_equal :refuted, s.classify(:x, :Drink)
    assert_equal :refuted, s.classify_value(:order, :beverages, :x)
    assert_includes s.negative_evidence(:order, :beverages, :x).to_text, "明示した否定"
    w[:order].retract_type!(:MaxTwoDrinks)
    assert_equal :unknown, w.reason(previous: s).classify(:x, :Drink)
    assert_equal :refuted, s.classify(:x, :Drink)
  end

  def test_qualified_bounds_are_independent_of_stronger_unqualified_counts
    schema = Onto.define(prefix: "urn:offers:") do
      concept(:Drink)
      concept(:Coffee) { sub_class_of :Drink }
      concept(:Tea) { sub_class_of :Drink }
      concept(:Cake) { disjoint_with :Drink }
      concept :Order do
        property :items
        property :paid, sub_property_of: :items, disjoint_with: :gifts
        property :gifts, sub_property_of: :items
        property :special, sub_property_of: :paid
        property :featured, sub_property_of: :items
      end
      concept :Offer do
        sub_class_of min_cardinality(:special, 5)
        sub_class_of min_cardinality(:special, 2, is_a: :Coffee)
        sub_class_of exact_cardinality(:items, 3, is_a: :Drink)
        sub_class_of min_cardinality(:gifts, 4, is_a: :Cake)
      end
      concept(:TeaOffer) do
        sub_class_of :Offer
        sub_class_of some_values_from(:gifts, is_a: :Tea)
      end
      concept(:Impossible) do
        sub_class_of :Offer
        sub_class_of min_cardinality(:gifts, 2, is_a: :Tea)
      end
      concept(:OneFreeTea) { equivalent_to exact_cardinality(:gifts, 1, is_a: :Tea) }
      concept(:FewGifts) { equivalent_to max_cardinality(:gifts, 1) }
      concept(:FewFeatured) { equivalent_to max_cardinality(:featured, 1, is_a: :Drink) }
      concept(:Limited) { equivalent_to max_cardinality(:gifts, 1, is_a: :Drink) }
    end
    assert_equal :entailed, schema.subsumption(:Offer, :Limited)
    assert_equal :entailed, schema.subsumption(:TeaOffer, :OneFreeTea)
    assert_includes schema.unsatisfiable_concepts, :Impossible
    refute_includes schema.unsatisfiable_concepts, :TeaOffer
    w = schema.new_world
    w.individual(:order, type: :Offer)
    s = w.reason
    assert_equal :entailed, s.classify(:order, :Limited)
    assert_equal :refuted, s.classify(:order, :FewGifts)
    assert_equal :unknown, s.classify(:order, :FewFeatured)
    assert_equal :unknown, s.classify(:order, :OneFreeTea)
  end

  def test_inherited_range_only_proves_compatible_universals_in_the_downward_direction
    schema = Onto.define(prefix: "urn:ranges:") do
      concept(:Drink) { disjoint_with :Cake }
      concept(:Coffee) { sub_class_of :Drink }
      concept(:Cake)
      concept :Order do
        property :items
        property :beverages, sub_property_of: :items, range: :Coffee
        property :special, sub_property_of: :beverages
      end
      concept(:Drinks) { equivalent_to all_values_from(:special, is_a: :Drink) }
      concept(:NoCake) { equivalent_to all_values_from(:special, not_a: :Cake) }
      concept(:OnlyDrinks) { equivalent_to all_values_from(:items, is_a: :Drink) }
      concept(:AnyDrink) { equivalent_to some_values_from(:special, is_a: :Drink) }
      concept(:Member) { sub_class_of :Order }
      concept :MemberDrinks do
        sub_class_of :Member
        equivalent_to all_values_from(:special, is_a: :Drink)
        def serve = :pour
      end
    end
    assert_includes schema.explain_subsumption(:Order, :Drinks), "range"
    w = schema.new_world
    w.individual(:order, type: :Order)
    s = w.reason
    assert_equal :entailed, s.classify(:order, :Drinks)
    assert_equal :entailed, s.classify(:order, :NoCake)
    assert_equal :unknown, s.classify(:order, :OnlyDrinks)
    assert_equal :unknown, s.classify(:order, :AnyDrink)
    assert_equal :unknown, s.classify(:order, :MemberDrinks)
    refute_respond_to s[:order], :serve
    w[:order].assert_type!(:Member)
    assert_equal :pour, w.reason[:order].serve
    refute_respond_to s[:order], :serve
  end
end
