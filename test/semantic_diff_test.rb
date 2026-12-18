# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/semantic_diff"

class SemanticDiffTest < Minitest::Test
  def test_bidirectional_difference_includes_relations_and_empty_classes
    a = SemanticDemo.menu(single_price: false, threshold: 450)
    b = SemanticDemo.menu(single_price: true, threshold: 500)
    delta = a.semantic_diff(b)
    reverse = b.diff(a).semantic_diff
    assert_equal [:TwoPrices], delta.newly_unsatisfiable
    assert_equal [[:Cheap, :Budget]], delta.added_subsumptions
    assert_equal [[:Budget, :Cheap]], delta.added_equivalences
    assert_equal [[:Budget, :Expensive], [:Cheap, :Expensive]], delta.added_disjointness
    assert_equal delta.added_subsumptions, reverse.removed_subsumptions
    assert_equal delta.added_equivalences, reverse.removed_equivalences
    assert_equal delta.added_disjointness, reverse.removed_disjointness
    assert_equal delta.newly_unsatisfiable, reverse.no_longer_unsatisfiable
    assert_includes delta.explain, "新たに所属不能  :TwoPrices"
    assert_equal a.diff(b).semantic_diff.explain, delta.explain
    assert delta.frozen?
    assert delta.added_subsumptions.frozen?
    assert delta.added_disjointness.first.frozen?
    assert_empty delta.removed_subsumptions
    refute delta.empty?
    assert a.semantic_diff(a).empty?
  end

  def test_redundant_parent_and_metadata_do_not_change_proven_relations
    build = lambda do |redundant|
      Onto.define(prefix: "urn:semantic:") do
        title "Changed" if redundant
        concept(:A)
        concept(:B) { sub_class_of :A }
        concept(:C) do
          sub_class_of :B
          sub_class_of :A if redundant
        end
      end
    end
    a, b = [false, true].map { |flag| build.call(flag) }
    refute a.diff(b).empty?
    assert a.semantic_diff(b).empty?
    assert_empty a.semantic_diff(b).explain
  end

  def test_renamed_concepts_are_reported_separately_and_namespaces_must_match
    old = Onto.define(prefix: "urn:demo:") do
      concept(:Old) { sub_class_of :Root }
      concept(:Root)
    end
    new_schema = Onto.define(prefix: "urn:demo:") do
      concept(:New) { sub_class_of :Root }
      concept(:Root)
    end
    delta = old.semantic_diff(new_schema)
    assert_equal [:Old], delta.removed_concepts
    assert_equal [:New], delta.added_concepts
    assert_empty delta.removed_subsumptions
    assert_empty delta.added_subsumptions
    assert_raises(ArgumentError) { old.semantic_diff(Onto.define(prefix: "urn:other:") {}) }
    assert_raises(ArgumentError) { old.semantic_diff(nil) }
  end
end
