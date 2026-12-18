# frozen_string_literal: true

require_relative "test_helper"

class SingleTargetTest < Minitest::Test
  Orders = Onto.define(prefix: "urn:single:") do
    concept(:Order) do
      property :buyer, functional: true
      property :main_buyer, sub_property_of: :buyer
      property :contacts
    end
    concept(:Member) do
      disjoint_with :Guest
      def points = 10
    end
    concept(:Guest)
    concept(:MemberOrder) { sub_class_of some_values_from(:buyer, is_a: :Member) }
    concept(:Main) { sub_class_of min_cardinality(:main_buyer, 1, is_a: :Member) }
    concept(:GuestOrder) { sub_class_of some_values_from(:buyer, is_a: :Guest) }
    concept(:ImpossibleOrder) do
      sub_class_of :Main
      sub_class_of :GuestOrder
    end
    concept(:Multiple) do
      sub_class_of some_values_from(:contacts, is_a: :Member)
      sub_class_of some_values_from(:contacts, is_a: :Guest)
    end
    concept(:Limited) do
      sub_class_of max_cardinality(:contacts, 1)
      sub_class_of some_values_from(:contacts, is_a: :Member)
    end
  end

  def test_open_functional_edge_is_the_required_member_with_all_sources
    w = Orders.new_world
    w.source(:orders, name: "Orders")
    w.source(:staff, name: "Staff")
    w.individual(:aya)
    o = w.individual(:order)
    o.assert_type!(:MemberOrder, source: :orders)
    o.set!(:buyer, :aya, source: :staff)
    before = w.reason
    assert_equal 10, before[:aya].points
    assert_equal %i[orders staff], before.method_evidence(:aya, :points).sources
    assert_includes before.explain(:aya, :Member), "functional"
    assert_equal :refuted, before.classify(:order, :GuestOrder)
    refute_includes before.facts_to_turtle, ":aya a :Member"
    o.buyer = nil
    after = w.reason(previous: before)
    assert_equal :unknown, after.classify(:aya, :Member)
    assert_nil after.property_value(:order, :buyer)
    assert_equal 10, before[:aya].points
  end

  def test_superproperty_and_local_limit_but_not_just_one_known_contact
    w = Orders.new_world
    %i[a b c].each { |id| w.individual(id) }
    w.individual(:order1, type: :Main).buyer = :a
    w.individual(:order2, type: :Limited).contacts = :b
    w.individual(:order3, type: :Multiple).contacts = :c
    s = w.reason
    assert_equal :entailed, s.classify(:a, :Member)
    assert_equal :entailed, s.classify(:b, :Member)
    assert_equal :unknown, s.classify(:c, :Member)
    assert_equal :unknown, s.classify(:c, :Guest)
    assert_equal [:ImpossibleOrder], Orders.unsatisfiable_concepts
    assert_includes Orders.explain_unsatisfiable(:ImpossibleOrder), ":buyer"
  end

  def test_disjoint_existentials_require_no_named_target_to_conflict
    [[:ImpossibleOrder], %i[GuestOrder MemberOrder]].each do |types|
      w = Orders.new_world
      w.individual(:order, type: types)
      error = assert_raises(Onto::InconsistencyError) { w.reason }
      conflict = error.conflicts.find { |c| c.kind == :single_target }
      assert_includes conflict.to_text, ":Member"
      assert_includes conflict.to_text, ":Guest"
      assert_includes conflict.to_mermaid, "functional"
    end
  end
end
