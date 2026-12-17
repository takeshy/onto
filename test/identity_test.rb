# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/orders"

class IdentityTest < Minitest::Test
  def test_functional_proofs_projected_facts_and_retraction
    w = OrdersDemo.new_world
    before = w.reason
    assert before.same_as?(:online, :store)
    assert before.same_as?(:store, :online)
    assert before.same_as?(:store, :store)
    refute before.different?(:online, :store)
    assert_equal :same_as, before.identity_evidence(:online, :store).kind
    assert_includes before.identity_evidence(:store, :online).to_text, "functional"
    assert_includes before.explain_method(:store, :member_badge), "同一性"
    assert_equal [:online, :store], before[:order].buyer.map(&:id)
    assert_equal [before[:latte]], before[:store].favorite
    assert_equal :same_value, before.relation_evidence(:store, :favorite, :latte).kind
    assert_empty before[:store].asserted_types
    assert_equal "会員", before[:store].member_badge
    assert_raises(FrozenError) { before[:store].favorite.clear }
    w[:order].buyer = [:online]
    after = w.reason
    assert_equal Set[[:online, :store]], before.diff(after).removed_identity_pairs
    assert_equal before.identity_pairs, after.diff(before).added_identity_pairs
    assert_includes before.diff(after).explain, "同一性"
    refute after.same_as?(:online, :store)
    assert_nil after.identity_evidence(:online, :store)
    refute_respond_to after[:store], :member_badge
    assert before.same_as?(:online, :store)
    assert_equal "会員", before[:store].member_badge
  end

  def test_rdf_and_round_trip_preserve_only_assertions
    w = OrdersDemo.new_world
    snap = w.reason
    assert_equal w.to_turtle, snap.to_turtle
    assert_includes snap.to_turtle, ":buyer a owl:FunctionalProperty ."
    assert_includes snap.to_turtle, 'owl:maxCardinality "2"^^xsd:nonNegativeInteger'
    assert_includes snap.to_turtle, 'owl:cardinality "2"^^xsd:nonNegativeInteger'
    refute_includes snap.to_turtle, "owl:sameAs"
    refute_includes snap.facts_to_turtle, ":store a :Member"
    query = "ASK { :store <http://www.w3.org/2002/07/owl#sameAs> :online ; a :Member ; :favorite :latte }"
    assert snap.sparql(query)
    refute snap.sparql(query, inferred: false)
    rebuilt = OrdersDemo::Shop.world_from_turtle(snap.facts_to_turtle).reason
    assert rebuilt.same_as?(:online, :store)
    assert snap.diff(rebuilt).empty?
  end

  def schema
    Onto.define(prefix: "urn:alias:") do
      concept :Node do
        property :links
        property :detail, sub_property_of: :links
        property :other, functional: true
        property :owner, inverse_of: :owns
        property :owns
        property :flag, type: :boolean
      end
      concept :Limited do
        equivalent_to has_value(:flag, true)
        sub_class_of max_cardinality(:links, 1)
      end
      concept(:Exact) { sub_class_of exact_cardinality(:links, 1) }
      concept(:Single) { equivalent_to exact_cardinality(:links, 1) }
      concept(:Special) { equivalent_to has_value(:owner, :d) }
      concept(:First) { disjoint_with :Second }
      concept :Second
    end
  end

  def test_identity_reaches_a_fixed_point_for_links_types_literal_values_and_differences
    model = schema
    ids = %i[x a b c d e f g]
    [ids, ids.reverse].each do |order|
      w = model.new_world
      order.each { |id| w.individual(id, type: :Node) }
      w[:x].detail = [:a, :b]
      w[:x].flag = true
      w[:a].other = :c
      w[:b].other = :d
      w[:b].flag = false
      w[:c].other = :e
      w[:d].other = :f
      w[:g].owner = :c
      w.assert_different!(:f, :g)
      snap = w.reason
      assert_kind_of model::Single, snap[:x]
      assert snap.same_as?(:a, :b)
      assert snap.same_as?(:c, :d)
      assert snap.same_as?(:e, :f)
      assert snap.different?(:e, :g)
      assert_includes snap.difference_evidence(:e, :g).to_text, "同一性"
      assert_equal false, snap[:a].flag
      assert_includes snap[:g].owner, snap[:d]
      assert_same snap[:g], snap[:d].owns
      assert_kind_of model::Special, snap[:g]
      assert_includes snap.explain(:g, :Special), "最大 1 個"
      w.assert_different!(:e, :f)
      assert_raises(Onto::InconsistencyError) { w.reason }
    end
  end

  def test_aliases_collapse_a_closed_upper_bound_and_preserve_unregistered_ids
    model = schema
    w = model.new_world
    w.individual(:a, type: :Exact).links = [:first, :second]
    w.individual(:b).other = [:second, :third]
    x = w.individual(:x)
    x.links = [:third, :first]
    x.close_property!(:links)
    snap = w.reason
    assert snap.same_as?(:first, :third)
    assert_includes snap.identity_evidence(:third, :first).to_text, "functional"
    assert_kind_of model::Single, snap[:x]
    assert_includes snap.explain(:x, :Single), "同一個体"
    assert_equal [:third, :first, :second], snap.property_value(:x, :links)
    refute snap.individuals.key?(:first)
    w.assert_different!(:first, :third)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_disjoint_types_and_closed_relations_are_checked_after_merging
    w = schema.new_world
    w.individual(:x, type: :Exact).links = [:a, :b]
    w.individual(:a, type: :First)
    w.individual(:b, type: :Second)
    assert_raises(Onto::InconsistencyError) { w.reason }
    w[:b].retract_type!(:Second)
    w[:b].close_property!(:owner)
    w[:a].owner = :x
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_singleton_closure_forces_the_identity_of_an_inferred_target
    w = schema.new_world
    x = w.individual(:x)
    x.links = [:a]
    x.close_property!(:links)
    x.detail = :b
    snap = w.reason
    assert snap.same_as?(:a, :b)
    assert_includes snap.identity_evidence(:a, :b).to_text, "閉鎖"
    x.open_property!(:links)
    refute w.reason.same_as?(:a, :b)
  end
end
