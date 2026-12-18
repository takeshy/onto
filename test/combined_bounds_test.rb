# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/party_set"

class CombinedBoundsTest < Minitest::Test
  Menu = PartySetDemo::Menu

  def setup
    @w = Menu.new_world
    @w.individual(:aya)
    @w.individual(:bob)
    @order = @w.individual(:order, type: :Order)
  end

  def test_all_candidates_denied
    @order.items = %i[aya bob]
    @order.close_property!(:items)
    %i[aya bob].each { |id| @order.assert_not!(:extras, id) }
    assert_equal :refuted, @w.reason.classify(:order, :NeedsExtra)
    @order.assert_type!(:NeedsExtra)
    error = assert_raises(Onto::InconsistencyError) { @w.reason }
    text = error.conflicts.map(&:to_text).join
    assert_includes text, ":aya"
    assert_includes text, ":bob"
  end

  def test_negative_eliminates_a_closed_candidate_only_and_can_be_retracted
    @w.source(:staff, name: "Staff")
    @order.assert_type!(:NeedsExtra)
    @order.items = %i[aya bob]
    @order.assert_not!(:extras, :aya, source: :staff)
    assert_equal :unknown, @w.reason.classify_value(:order, :extras, :bob)
    @order.close_property!(:items)
    before = @w.reason
    assert_equal :entailed, before.classify_value(:order, :extras, :bob)
    assert_equal [:staff], before.value_evidence(:order, :extras, :bob).sources
    assert before.different?(:aya, :bob)
    assert_equal @w.to_turtle, before.to_turtle
    @order.retract_not!(:extras, :aya)
    after = @w.reason(previous: before)
    assert_equal :unknown, after.classify_value(:order, :extras, :bob)
    assert_equal [:bob], before.property_value(:order, :extras)
  end

  def test_both_subproperty_edges_and_difference_follow_from_two_places
    @order.assert_type!(:NeedsTwo)
    @order.items = %i[bob aya]
    @order.close_property!(:items)
    s = @w.reason
    assert_equal %i[aya bob], s.property_value(:order, :extras)
    assert s.different?(:aya, :bob)
    assert_equal @w.to_turtle, s.to_turtle
    @w.assert_same!(:aya, :bob)
    assert_raises(Onto::InconsistencyError) { @w.reason }
  end

  def test_qualified_existence_eliminates_denials_aliases_and_disjoint_types
    schema = Onto.define(prefix: "urn:filtered:") do
      concept(:Drink) { disjoint_with :Cake }
      concept(:Cake)
      concept :Order do
        property :items
        property :extras, sub_property_of: :items
        sub_class_of some_values_from(:extras, is_a: :Drink)
      end
    end
    w = schema.new_world
    w.individual(:cake, type: :Cake)
    %i[a b alias_a].each { |id| w.individual(id) }
    w.assert_same!(:a, :alias_a)
    o = w.individual(:order, type: :Order)
    o.items = %i[alias_a a b cake]
    o.close_property!(:items)
    o.assert_not!(:extras, :a)
    before = w.reason
    assert_equal :entailed, before.classify_value(:order, :extras, :b)
    assert_equal :entailed, before.classify(:b, :Drink)
    o.assert_not!(:extras, :b)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_two_required_references_complete_partial_input_and_exclude_a_denial
    @order.assert_type!(:NeedsTwo)
    @order.items = %i[aya bob cam]
    @order.extras = [:aya]
    @order.close_property!(:items)
    assert_equal :unknown, @w.reason.classify_value(:order, :extras, :bob)
    @order.assert_not!(:extras, :cam)
    s = @w.reason
    assert_equal %i[aya bob], s.property_value(:order, :extras)
    assert s.different?(:aya, :bob)
    assert_equal [:aya], @order.extras
  end

  def test_disjoint_minima_enable_behavior_without_creating_individuals
    @order.assert_type!(:NeedsDrinks)
    @order.assert_type!(:NeedsCake)
    s = @w.reason
    assert_equal :entailed, s.classify(:order, :LargeOrder)
    assert_equal :free, s[:order].shipping
    assert_includes s.explain(:order, :LargeOrder), "排他"
    assert_empty Array(s.property_value(:order, :items))
    assert_equal :entailed, Menu.subsumption(:PartySet, :LargeOrder)
    assert_includes Menu.explain_subsumption(:PartySet, :LargeOrder), "排他"
    @order.retract_type!(:NeedsCake)
    after = @w.reason(previous: s)
    assert_equal :unknown, after.classify(:order, :LargeOrder)
    refute_respond_to after[:order], :shipping
    assert_equal :free, s[:order].shipping
  end

  def test_disjoint_minima_exceed_maximum
    @order.assert_type!(:NeedsDrinks)
    @order.assert_type!(:NeedsCake)
    @order.assert_type!(:Small)
    error = assert_raises(Onto::InconsistencyError) { @w.reason }
    assert error.conflicts.any? { |c| c.to_text.include?("排他") }
  end

  def test_open_parent_includes_the_required_extras_and_provably_distinct_non_extras
    @order.items = %i[aya bob]
    @order.assert_type!(:NeedsExtra)
    %i[aya bob].each { |id| @order.assert_not!(:extras, id) }
    assert_equal :unknown, @w.reason.classify(:order, :LargeOrder)
    @w.assert_different!(:aya, :bob)
    assert_equal :entailed, @w.reason.classify(:order, :LargeOrder)
    @w.retract_different!(:aya, :bob)
    @w.assert_same!(:aya, :bob)
    assert_equal :unknown, @w.reason.classify(:order, :LargeOrder)
    @order.assert_type!(:NeedsTwo)
    snapshot = @w.reason
    assert_equal :entailed, snapshot.classify(:order, :LargeOrder)
    assert_equal :refuted, snapshot.classify(:order, :Small)
    assert_includes snapshot.explain(:order, :LargeOrder), "下位に含まれない"
    @order.assert_type!(:Small)
    assert_raises(Onto::InconsistencyError) { @w.reason }
  end

  def test_inferred_negative_inverse_needs_a_proven_difference
    @order.buyer = :aya
    assert_equal :unknown, @w.reason.classify_value(:bob, :orders, :order)
    @w.assert_different!(:aya, :bob)
    s = @w.reason
    assert_equal :refuted, s.classify_value(:bob, :orders, :order)
    assert_equal :refuted, s.classify(:bob, :BoughtOrder)
    proof = s.negative_evidence(:bob, :orders, :order)
    assert_includes proof.to_text, "functional"
    assert_includes proof.to_mermaid, "逆関係"
    assert_empty s.records[:bob].negative_assertions
    @w.retract_different!(:aya, :bob)
    assert_equal :unknown, @w.reason(previous: s).classify(:bob, :BoughtOrder)
  end

  def test_only_pairwise_disjoint_minima_count_even_when_the_first_choice_overlaps
    schema = Onto.define(prefix: "urn:sum:") do
      concept(:Product)
      concept(:Drink) { sub_class_of :Product; disjoint_with :Cake; disjoint_with :Fruit }
      concept(:Cake) { sub_class_of :Product; disjoint_with :Fruit }
      concept(:Fruit) { sub_class_of :Product }
      concept :Pack do
        property :items
        property :extras, sub_property_of: :items
        sub_class_of min_cardinality(:items, 2, is_a: :Product)
        sub_class_of some_values_from(:extras, is_a: :Drink)
        sub_class_of some_values_from(:items, is_a: :Drink)
        sub_class_of some_values_from(:items, is_a: :Cake)
      end
      concept(:WithFruit) { sub_class_of some_values_from(:items, is_a: :Fruit) }
      concept(:Three) { equivalent_to min_cardinality(:items, 3, is_a: :Product) }
      concept(:Four) { equivalent_to min_cardinality(:items, 4) }
      concept(:Impossible) do
        sub_class_of :Pack
        sub_class_of :WithFruit
        sub_class_of max_cardinality(:items, 2)
      end
    end
    assert_includes schema.unsatisfiable_concepts, :Impossible
    assert_includes schema.explain_unsatisfiable(:Impossible), "排他"
    w = schema.new_world
    o = w.individual(:o, type: :Pack)
    assert_equal :unknown, w.reason.classify(:o, :Three)
    o.assert_type!(:WithFruit)
    s = w.reason
    assert_equal :entailed, s.classify(:o, :Three)
    assert_equal :unknown, s.classify(:o, :Four)
    o.items = %i[a b]
    o.close_property!(:items)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_negative_inverse_inherits_closure_and_propagates_to_a_subproperty
    schema = Onto.define(prefix: "urn:inverse:") do
      concept :Order do
        property :buyer, inverse_of: :orders
        property :orders
        property :past_orders, sub_property_of: :orders
      end
    end
    w = schema.new_world
    w.individual(:bob)
    w.individual(:order).close_property!(:buyer)
    s = w.reason
    assert_equal :refuted, s.classify_value(:bob, :past_orders, :order)
    assert_includes s.negative_evidence(:bob, :past_orders, :order).to_text, "閉鎖"
    w[:order].open_property!(:buyer)
    assert_equal :unknown, w.reason.classify_value(:bob, :past_orders, :order)
  end
end
