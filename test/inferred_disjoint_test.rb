# frozen_string_literal: true

require_relative "test_helper"

class InferredDisjointTest < Minitest::Test
  def prices(functional)
    Onto.define(prefix: "urn:price:") do
      concept(:Cheap) do
        property :price, type: :integer, functional: functional
        equivalent_to data_some_values_from(:price, lt: 500)
      end
      concept(:Expensive) { equivalent_to data_some_values_from(:price, gte: 500) }
      concept(:Special) { sub_class_of :Cheap }
      concept(:Overlap) { sub_class_of data_some_values_from(:price, gte: 490) }
    end
  end

  def test_only_a_shared_value_forces_ranges_to_be_disjoint
    s = prices(true)
    assert_equal [:Expensive], s.inferred_disjoint_with(:Cheap)
    assert_equal %i[Cheap Special], s.inferred_disjoint_with(:Expensive)
    assert s.concepts_disjoint?(:Expensive, :Cheap)
    assert_equal :entailed, s.disjointness(:Special, :Expensive)
    assert_equal :unknown, s.disjointness(:Cheap, :Overlap)
    assert_includes s.explain_disjointness(:Cheap, :Expensive), "functional"
    assert_includes s.taxonomy_to_mermaid(inferred: true), "c_Cheap -. disjoint .- c_Expensive"
    refute_includes s.to_turtle, "owl:disjointWith"
    assert_includes s.inferred_axioms_to_turtle, ":Cheap owl:disjointWith :Expensive"
    multi = prices(false)
    assert_empty multi.inferred_disjoint_with(:Cheap)
    assert_equal :unknown, multi.disjointness(:Cheap, :Expensive)
    w = multi.new_world
    w.individual(:item).price = [480, 600]
    assert_equal :entailed, w.reason.classify(:item, :Expensive)
    assert_equal :entailed, w.reason.classify(:item, :Cheap)
  end

  def test_inferred_disjointness_propagates_to_unnamed_buyers_and_evidence
    s = Onto.define(prefix: "urn:single:") do
      concept(:Order) { property :buyer, functional: true }
      concept(:A) { disjoint_with :B }
      concept(:B)
      concept(:MemberOrder) { sub_class_of some_values_from(:buyer, is_a: :A) }
      concept(:GuestOrder) { sub_class_of some_values_from(:buyer, is_a: :B) }
      concept(:NotGuest) { equivalent_to complement_of(:GuestOrder) }
      concept(:Impossible) do
        sub_class_of :GuestOrder
        sub_class_of :MemberOrder
      end
      concept(:NeedsImpossible) { sub_class_of some_values_from(:buyer, is_a: :Impossible) }
    end
    assert_equal :entailed, s.subsumption(:MemberOrder, :NotGuest)
    assert_includes s.inferred_disjoint_with(:MemberOrder), :GuestOrder
    refute_includes s.inferred_disjoint_with(:A), :B
    w = s.new_world
    w.source(:menu, name: "menu")
    w.individual(:order).assert_type!(:MemberOrder, source: :menu)
    result = w.reason
    assert_equal :refuted, result.classify(:order, :GuestOrder)
    assert_equal [:menu], result.evidence(:order, :GuestOrder).sources
    assert_equal :entailed, result.classify(:order, :NotGuest)
    assert_equal :refuted, result.classify(:order, :NeedsImpossible)
    w.individual(:bad, type: :NeedsImpossible)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end
end
