# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/menu_bounds"

class MenuBoundsTest < Minitest::Test
  Menu = MenuBoundsDemo::Menu

  def order(*types, item: nil)
    w = Menu.new_world
    w.individual(:x, type: Array(item))
    w.individual(:order, type: types).items = [:x]
    w
  end

  def test_full_count_entails_a_universal_and_retracts_the_method
    w = order(:TwoDrinks, :MaxTwo)
    before = w.reason
    assert_equal :entailed, before.classify(:order, :OnlyDrinks)
    assert_equal :entailed, before.classify(:order, :NoCakes)
    assert_equal :entailed, before.classify(:order, :OnlyMenu)
    assert_equal :pour, before[:x].serve
    assert_equal w.to_turtle, before.to_turtle
    refute_includes before.facts_to_turtle, ":x a :Drink"
    w[:order].retract_type!(:MaxTwo)
    after = w.reason(previous: before)
    assert_equal :unknown, after.classify(:x, :Drink)
    assert_equal :unknown, after.classify(:order, :OnlyDrinks)
    refute_respond_to after[:x], :serve
    assert_equal :pour, before[:x].serve
  end

  def test_full_count_conflicts_with_a_known_cake
    error = assert_raises(Onto::InconsistencyError) { order(:TwoDrinks, :MaxTwo, item: :Cake).reason }
    conflict = error.conflicts.find { |c| c.to_text.include?("排他的な型の個数") }
    assert_includes conflict.to_text, ":TwoDrinks"
    assert_includes conflict.to_mermaid, ":Cake"
    assert_includes conflict.to_text, "最大 2 個"
  end

  def test_remaining_room_limits_disjoint_values_without_asserting_existence
    s = order(:TwoDrinks, :MaxThree).reason
    assert_equal :entailed, s.classify(:order, :LimitedCake)
    assert_equal :unknown, s.classify(:order, :OnlyDrinks)
    assert_equal :unknown, s.classify(:x, :Drink)
    assert_equal :unknown, s.classify(:x, :Cake)
    assert_equal :unknown, order(:TwoDrinks).reason.classify(:order, :LimitedCake)
  end

  def test_lower_bound_needs_the_covering_union
    w = order(:MinThree, :OneCake)
    assert_equal :unknown, w.reason.classify(:order, :Pair)
    w[:order].assert_type!(:MenuOnly)
    s = w.reason
    assert_equal :entailed, s.classify(:order, :Pair)
    assert_equal :unknown, s.classify(:x, :Drink)
    assert_equal :unknown, s.classify(:x, :Cake)
  end

  def test_insufficient_capacity_for_union
    w = order(:MenuOnly, :MinThree, :OneCake, :OneDrink)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_disjoint_groups_fill_the_total_without_choosing_a_branch
    w = order(:TwoDrinks, :WithCake, :MaxThree)
    s = w.reason
    assert_equal :entailed, s.classify(:order, :OnlyMenu)
    assert_equal :entailed, s.classify(:order, :LimitedCake)
    assert_equal :unknown, s.classify(:x, :Drink)
    assert_equal :unknown, s.classify(:x, :Cake)
    assert_equal :refuted, s.classify(:x, :Cup)
    w.assert_not_type!(:x, :Drink)
    assert_equal :entailed, w.reason.classify(:x, :Cake)
  end

  def test_disjoint_groups_leave_no_room_for_a_cup
    w = order(:TwoDrinks, :WithCake, :MaxThree, item: :Cup)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_known_member_completes_an_anonymous_count_and_preserves_sources
    w = Menu.new_world
    %i[stock policy].each { |key| w.source(key, name: key.to_s) }
    w.individual(:x).assert_type!(:Cake, source: :stock)
    o = w.individual(:order, type: :TwoDrinks)
    o.assert_type!(:MaxThree, source: :policy)
    o.items = [:x]
    s = w.reason
    assert_equal :entailed, s.classify(:order, :OnlyMenu)
    assert_equal %i[policy stock], s.evidence(:order, :OnlyMenu).sources
    assert_includes s.to_mermaid(:order, :OnlyMenu), "排他的"
    assert_equal :entailed, order(:TwoDrinks, :MaxThree, item: :Cup).reason.classify(:order, :NoCakes)
  end

  def test_named_values_need_distinctness_to_fill_an_open_property
    w = order(:MaxTwo, item: :Drink)
    w.individual(:y, type: :Drink)
    w[:order].items = %i[x y]
    assert_equal :unknown, w.reason.classify(:order, :OnlyDrinks)
    w.assert_different!(:x, :y)
    assert_equal :entailed, w.reason.classify(:order, :OnlyDrinks)
    w.retract_different!(:x, :y)
    w.assert_same!(:x, :y)
    assert_equal :unknown, w.reason.classify(:order, :OnlyDrinks)
  end

  def test_capacity_refutes_only_the_universal_until_it_is_required
    s = order(:MinThree, :OneCake, :OneDrink).reason
    assert_equal :refuted, s.classify(:order, :OnlyMenu)
    assert_equal :refuted, s.classify(:order, :OnlyDrinks)
    assert_equal :unknown, s.classify(:order, :NoCakes)
    assert_includes s.evidence(:order, :OnlyMenu).to_text, "上限"
  end

  def test_schema_and_individuals_share_bounds_across_the_property_hierarchy
    schema = Onto.define(prefix: "urn:bounds:") do
      concept(:AllDrinks) { equivalent_to all_values_from(:items, is_a: :Drink) }
      concept(:Limited) { equivalent_to max_cardinality(:items, 1, is_a: :Cake) }
      concept(:Pair) { equivalent_to min_cardinality(:main, 2, is_a: :Drink) }
      concept :SetMenu do
        sub_class_of min_cardinality(:main, 3)
        sub_class_of all_values_from(:items, is_a: union_of(:Cake, :Drink, :Cup))
        sub_class_of max_cardinality(:items, 1, is_a: :Cake)
        sub_class_of max_cardinality(:items, 0, is_a: :Cup)
      end
      concept :Full do
        sub_class_of min_cardinality(:main, 2, is_a: :Drink)
        sub_class_of max_cardinality(:items, 2)
      end
      concept :Partial do
        sub_class_of max_cardinality(:items, 3)
        sub_class_of min_cardinality(:main, 2, is_a: :Drink)
      end
      concept(:Impossible) do
        sub_class_of :SetMenu
        sub_class_of max_cardinality(:main, 1, is_a: :Drink)
      end
      concept(:Drink) { disjoint_with :Cake }
      concept(:Cake)
      concept(:Cup)
      concept :Order do
        property :items
        property :main, sub_property_of: :items
      end
    end
    assert_equal :entailed, schema.subsumption(:Full, :AllDrinks)
    assert_equal :entailed, schema.subsumption(:Partial, :Limited)
    assert_equal :entailed, schema.subsumption(:SetMenu, :Pair)
    assert_includes schema.explain_subsumption(:SetMenu, :Pair), "和集合"
    assert_includes schema.unsatisfiable_concepts, :Impossible
    w = schema.new_world
    w.individual(:o, type: :Full).items = [:x]
    w.individual(:x)
    assert_equal :entailed, w.reason.classify(:x, :Drink)
  end

  def test_overlapping_groups_do_not_force_a_union_or_a_residual_limit
    schema = Onto.define(prefix: "urn:overlap:") do
      concept(:Drink)
      concept(:Hot)
      concept :Order do
        property :items
        sub_class_of min_cardinality(:items, 2, is_a: :Drink)
        sub_class_of some_values_from(:items, is_a: :Hot)
        sub_class_of max_cardinality(:items, 3)
      end
      concept(:Limited) { equivalent_to max_cardinality(:items, 1, is_a: :Hot) }
      concept(:Covered) { equivalent_to all_values_from(:items, is_a: union_of(:Drink, :Hot)) }
    end
    w = schema.new_world
    w.individual(:o, type: :Order)
    s = w.reason
    assert_equal :unknown, s.classify(:o, :Limited)
    assert_equal :unknown, s.classify(:o, :Covered)
  end

  def test_independent_partitions_both_hold_in_either_order
    schema = Onto.define(prefix: "urn:groups:") do
      concept(:Drink) { disjoint_with :Cake }
      concept(:Cake)
      concept(:Hot) { disjoint_with :Cold }
      concept(:Cold)
      concept :Order do
        property :items
        sub_class_of exact_cardinality(:items, 2)
      end
      concept :Menu do
        sub_class_of some_values_from(:items, is_a: :Drink)
        sub_class_of some_values_from(:items, is_a: :Cake)
      end
      concept :Temperatures do
        sub_class_of some_values_from(:items, is_a: :Hot)
        sub_class_of some_values_from(:items, is_a: :Cold)
      end
      concept(:OnlyMenu) { equivalent_to all_values_from(:items, is_a: union_of(:Drink, :Cake)) }
      concept(:OnlyMeasured) { equivalent_to all_values_from(:items, is_a: union_of(:Cold, :Hot)) }
    end
    [%i[Order Menu Temperatures], %i[Temperatures Menu Order]].each do |types|
      w = schema.new_world
      w.individual(:o, type: types)
      snapshot = w.reason
      assert_equal :entailed, snapshot.classify(:o, :OnlyMenu)
      assert_equal :entailed, snapshot.classify(:o, :OnlyMeasured)
      assert_nil snapshot.property_value(:o, :items)
    end
  end
end
