# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/gift_set"

class PropertyBoundsTest < Minitest::Test
  Shop = GiftSetDemo::Shop

  def order(*types, item: false)
    w = Shop.new_world
    w.individual(:x)
    o = w.individual(:order, type: [:Order, *types])
    o.items = [:x] if item
    w
  end

  def test_disjoint_lower_bounds_add_without_creating_witnesses
    w = order(:TwoPaid, :OneGift)
    s = w.reason
    assert_equal :entailed, s.classify(:order, :Large)
    assert_includes s.explain(:order, :Large), "排他"
    assert_empty Array(s.property_value(:order, :items))
    assert_equal :unknown, order(:TwoPaid, :OneFeatured).reason.classify(:order, :Large)
  end

  def test_combined_minimum_exceeds_total
    w = order(:TwoPaid, :OneGift, :MaxTwo)
    error = assert_raises(Onto::InconsistencyError) { w.reason }
    assert error.conflicts.any? { |c| c.to_text.include?("排他") }
  end

  def test_remaining_room_does_not_force_existence_or_membership
    assert_equal :entailed, order(:TwoPaid, :MaxThree).reason.classify(:order, :LimitedGift)
    s = order(:TwoPaid, :MaxThree, item: true).reason
    assert_equal :entailed, s.classify(:order, :LimitedGift)
    assert_equal :unknown, s.classify(:order, :NoGifts)
    assert_equal :unknown, s.classify_value(:order, :paid_items, :x)
    assert_equal :unknown, s.classify_value(:order, :gifts, :x)
  end

  def test_filled_total_implies_the_edge_and_excludes_gifts
    w = order(:TwoPaid, :MaxTwo, item: true)
    s = w.reason
    assert_equal :entailed, s.classify_value(:order, :paid_items, :x)
    assert_equal :refuted, s.classify_value(:order, :gifts, :x)
    assert_equal :entailed, s.classify(:order, :NoGifts)
    assert_equal :entailed, s.classify(:order, :LimitedGift)
    assert_equal :unknown, s.classify_value(:order, :featured, :x)
    assert_equal w.to_turtle, s.to_turtle
    w.assert_not!(:order, :paid_items, :x)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_full_partition_needs_denial_to_identify_a_gift
    w = order(:TwoPaid, :OneGift, :MaxThree, item: true)
    assert_equal :unknown, w.reason.classify_value(:order, :gifts, :x)
    w.assert_not!(:order, :paid_items, :x)
    before = w.reason
    assert_equal :entailed, before.classify_value(:order, :gifts, :x)
    proof = before.value_evidence(:order, :gifts, :x)
    assert_equal :property_partition, proof.kind
    assert_includes proof.to_text, "明示した否定"
    assert_equal :entailed, before.classify(:order, :LimitedGift)
    assert_equal w.to_turtle, before.to_turtle
    w.retract_not!(:order, :paid_items, :x)
    after = w.reason(previous: before)
    assert_equal :unknown, after.classify_value(:order, :gifts, :x)
    assert_equal [:x], before.property_value(:order, :gifts)
  end

  def test_range_without_a_named_target
    s = order(:TwoDrinks).reason
    assert_equal :entailed, s.classify(:order, :Pair)
    assert_equal :unknown, s.classify(:order, :AllDrinks)
    assert_includes s.explain(:order, :Pair), "range"
    assert_empty Array(s.property_value(:order, :drinks))
  end

  def test_range_and_full_parent_assign_behavior_until_a_limit_is_removed
    w = order(:TwoDrinks, :MaxTwo, item: true)
    before = w.reason
    assert_equal :entailed, before.classify(:order, :AllDrinks)
    assert_equal :entailed, before.classify_value(:order, :drinks, :x)
    assert_equal :pour, before[:x].serve
    w[:order].retract_type!(:MaxTwo)
    after = w.reason(previous: before)
    refute_respond_to after[:x], :serve
    assert_equal :unknown, after.classify(:x, :Drink)
    assert_equal :pour, before[:x].serve
  end

  def test_cake_cannot_fill_a_drink_slot
    w = order(:TwoDrinks, :MaxTwo, item: true)
    w[:x].assert_type!(:Cake)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_range_rules_out_a_candidate_without_a_limit
    w = order(:TwoDrinks, item: true)
    w[:x].assert_type!(:Cake)
    s = w.reason
    assert_equal :refuted, s.classify_value(:order, :drinks, :x)
    assert_equal :range_refutation, s.negative_evidence(:order, :drinks, :x).kind
    assert_equal :entailed, s.classify(:order, :Large)
    assert_includes s.explain(:order, :Large), "range"
    assert_equal :refuted, s.classify(:order, :AllDrinks)
  end

  def test_remaining_place_requires_proof_of_difference
    w = order(:TwoSpecials, :ExactlyThree)
    w.individual(:y)
    w[:order].items = %i[x y]
    w.assert_not!(:order, :paid_items, :x)
    assert_equal :unknown, w.reason.classify_value(:order, :specials, :y)
    w.assert_different!(:x, :y)
    s = w.reason
    assert_equal :entailed, s.classify_value(:order, :specials, :y)
    assert_equal :entailed, s.classify_value(:order, :paid_items, :y)
    assert_equal :unknown, s.classify_value(:order, :gifts, :x)
    assert_equal :entailed, s.classify(:order, :LimitedGift)
  end

  def test_observed_lower_bound_counts_distinct_targets_only
    w = order(:MaxThree)
    w.individual(:y)
    w[:order].paid_items = %i[x y]
    assert_equal :unknown, w.reason.classify(:order, :LimitedGift)
    w.assert_different!(:x, :y)
    assert_equal :entailed, w.reason.classify(:order, :LimitedGift)

    w = order(:MaxThree)
    w.individual(:y)
    w[:order].paid_items = %i[x y]
    w.assert_same!(:x, :y)
    assert_equal :unknown, w.reason.classify(:order, :LimitedGift)
  end

  def test_closed_parent_and_denied_alias
    w = order(:TwoPaid, :OneGift)
    %i[alias_x y z].each { |id| w.individual(id) }
    w.assert_same!(:x, :alias_x)
    w[:order].items = %i[x alias_x y z]
    w[:order].close_property!(:items)
    w.assert_not!(:order, :paid_items, :alias_x)
    s = w.reason
    assert_equal :entailed, s.classify_value(:order, :gifts, :x)
    assert_equal :entailed, s.classify(:order, :LimitedGift)
    assert_equal :entailed, s.classify_value(:order, :paid_items, :y)
    w.assert_not!(:order, :gifts, :x)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_overlapping_branches_and_repeated_requirements_are_not_double_counted
    schema = Onto.define(prefix: "urn:overlap:") do
      concept :SetMenu do
        sub_class_of min_cardinality(:a, 1)
        sub_class_of min_cardinality(:a, 2)
        sub_class_of min_cardinality(:b, 1)
        sub_class_of min_cardinality(:c, 2)
      end
      concept(:Three) { equivalent_to min_cardinality(:items, 3) }
      concept(:Four) { equivalent_to min_cardinality(:items, 4) }
      concept :Menu do
        property :a, sub_property_of: :items, disjoint_with: :b
        property :b, sub_property_of: :items
        property :c, sub_property_of: :items, disjoint_with: :b
        property :items
      end
    end
    assert_equal :entailed, schema.subsumption(:SetMenu, :Three)
    assert_includes schema.explain_subsumption(:SetMenu, :Three), "排他"
    w = schema.new_world
    w.individual(:o, type: :SetMenu)
    s = w.reason
    assert_equal :entailed, s.classify(:o, :Three)
    assert_equal :unknown, s.classify(:o, :Four)
    assert_includes s.to_mermaid(:o, :Three), "排他"
  end

  def test_schema_uses_inherited_ranges_domains_and_disjointness
    schema = Onto.define(prefix: "urn:descendants:") do
      concept :Special do
        sub_class_of min_cardinality(:coffee, 2)
        sub_class_of some_values_from(:bonus, is_a: :Cake)
        sub_class_of max_cardinality(:items, 3)
      end
      concept(:TooSmall) do
        sub_class_of :Special
        sub_class_of max_cardinality(:items, 2)
      end
      concept(:Impossible) { equivalent_to some_values_from(:coffee, is_a: :Cake) }
      concept(:Pair) { equivalent_to min_cardinality(:items, 2, is_a: :Drink) }
      concept(:Limited) { equivalent_to max_cardinality(:gifts, 1) }
      concept(:Drink) { disjoint_with :Cake }
      concept(:Cake)
      concept :Order do
        property :coffee, sub_property_of: :sold
        property :bonus, sub_property_of: :gifts
        property :sold, sub_property_of: :items, range: :Drink, disjoint_with: :gifts
        property :gifts, sub_property_of: :items
        property :items, domain: :Order
      end
    end
    %i[Pair Order Limited].each { |name| assert_equal :entailed, schema.subsumption(:Special, name) }
    assert_includes schema.unsatisfiable_concepts, :TooSmall
    assert_includes schema.unsatisfiable_concepts, :Impossible
    w = schema.new_world
    w.individual(:o, type: :Special)
    s = w.reason
    assert_equal :entailed, s.classify(:o, :Order)
    assert_equal :refuted, s.classify(:o, :Impossible)
    assert_empty Array(s.property_value(:o, :coffee))
    w[:o].assert_type!(:Impossible)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end
end
