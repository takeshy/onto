# frozen_string_literal: true

require_relative "test_helper"

class RequiredReferenceTest < Minitest::Test
  Orders = Onto.define(prefix: "urn:orders:") do
    concept(:Member) { disjoint_with :Guest }
    concept(:Guest)
    concept(:Order) do
      property :buyer, functional: true
      property :main_buyer, sub_property_of: :buyer, inverse_of: :orders
      property :orders
      property :contacts
      property :primary, sub_property_of: :contacts
    end
    concept(:Main) { sub_class_of some_values_from(:main_buyer, is_a: :Member) }
    concept(:Named) { sub_class_of min_cardinality(:primary, 1) }
    concept(:Limited) { sub_class_of max_cardinality(:contacts, 1) }
    concept(:Pair) { sub_class_of exact_cardinality(:contacts, 2) }
    concept(:OneMember) { sub_class_of max_cardinality(:contacts, 1, is_a: :Member) }
    concept(:BobBuyer) { equivalent_to has_value(:buyer, :bob) }
    concept(:BobPrimary) { equivalent_to has_value(:primary, :bob) }
    concept(:AyaMain) do
      equivalent_to has_value(:main_buyer, :aya)
      def owner = :aya
    end
  end

  def test_required_subproperty_has_the_unique_target_and_feeds_inverse_and_classification
    w = Orders.new_world
    w.source(:sales, name: "Sales")
    w.source(:policy, name: "Policy")
    w.individual(:aya)
    o = w.individual(:order)
    o.assert_type!(:Main, source: :policy)
    o.set!(:buyer, :aya, source: :sales)
    before = w.reason
    assert_equal :entailed, before.classify_value(:order, :main_buyer, :aya)
    assert_equal :entailed, before.classify_value(:aya, :orders, :order)
    assert_equal :entailed, before.classify(:aya, :Member)
    assert_equal :aya, before[:order].owner
    assert_equal %i[policy sales], before.method_evidence(:order, :owner).sources
    assert_includes before.explain(:order, :AyaMain), "functional"
    refute_includes before.facts_to_turtle, ":order :main_buyer :aya"
    o.buyer = nil
    after = w.reason(previous: before)
    assert_nil after.property_value(:order, :main_buyer)
    refute_respond_to after[:order], :owner
    assert_equal :aya, before[:order].owner
  end

  def test_local_upper_bound_requires_both_existence_and_a_known_target
    w = Orders.new_world
    w.individual(:aya)
    o = w.individual(:order, type: :Limited)
    o.contacts = :aya
    assert_equal :unknown, w.reason.classify_value(:order, :primary, :aya)
    o.assert_type!(:Named)
    assert_equal :entailed, w.reason.classify_value(:order, :primary, :aya)
    o.assert_not!(:primary, :aya)
    assert_raises(Onto::InconsistencyError) { w.reason }
    w = Orders.new_world
    w.individual(:order, type: :Named).contacts = :aya
    assert_nil w.reason.property_value(:order, :primary)
    w[:order].close_property!(:contacts)
    closed = w.reason
    assert_equal :aya, closed.property_value(:order, :primary)
    refute closed.records.key?(:aya)
  end

  def test_functional_needs_a_proven_difference_and_retracts_it
    w = Orders.new_world
    w.individual(:aya)
    w.individual(:bob)
    w.individual(:order).buyer = :aya
    assert_equal :unknown, w.reason.classify_value(:order, :buyer, :bob)
    w.assert_different!(:aya, :bob)
    before = w.reason
    assert_equal :refuted, before.classify(:order, :BobBuyer)
    assert_equal :refuted, before.classify_value(:order, :buyer, :bob)
    assert_equal :refuted, before.classify_value(:order, :main_buyer, :bob)
    proof = before.negative_evidence(:order, :buyer, :bob)
    assert_includes proof.to_mermaid, "functional"
    assert_includes proof.to_text, "別個体"
    assert_empty before.records[:order].negative_assertions
    w.retract_different!(:aya, :bob)
    assert_equal :unknown, w.reason(previous: before).classify(:order, :BobBuyer)
    assert_equal :refuted, before.classify(:order, :BobBuyer)
  end

  def test_two_places_must_be_filled_by_distinct_objects_also_distinct_from_bob
    w = Orders.new_world
    %i[aya bob cam].each { |id| w.individual(id) }
    w.individual(:order, type: :Pair).contacts = %i[aya cam]
    w.assert_different!(:aya, :bob)
    w.assert_different!(:cam, :bob)
    assert_equal :unknown, w.reason.classify(:order, :BobPrimary)
    w.assert_different!(:aya, :cam)
    snapshot = w.reason
    assert_equal :refuted, snapshot.classify(:order, :BobPrimary)
    assert_equal :refuted, snapshot.classify_value(:order, :contacts, :bob)
    w.retract_different!(:cam, :bob)
    assert_equal :unknown, w.reason.classify_value(:order, :contacts, :bob)
  end

  def test_qualified_limit_only_excludes_a_known_member
    w = Orders.new_world
    w.individual(:aya, type: :Member)
    bob = w.individual(:bob)
    w.assert_different!(:aya, :bob)
    w.individual(:order, type: :OneMember).contacts = :aya
    assert_equal :unknown, w.reason.classify_value(:order, :primary, :bob)
    bob.assert_type!(:Member)
    assert_equal :refuted, w.reason.classify_value(:order, :primary, :bob)
  end

  def test_disjoint_types_prove_difference_without_an_explicit_pair
    w = Orders.new_world
    w.individual(:order, type: :Main).buyer = :aya
    w.individual(:bob, type: :Guest)
    w.individual(:aya)
    snapshot = w.reason
    assert_equal :refuted, snapshot.classify(:order, :BobBuyer)
    assert_equal :reference_limit, snapshot.negative_evidence(:order, :buyer, :bob).kind
    assert_equal :required_reference, snapshot.value_evidence(:order, :main_buyer, :aya).kind
  end
end
