# frozen_string_literal: true

require_relative "test_helper"

class RepairsTest < CafeTest
  def test_alternatives_are_checked_on_independent_worlds
    w = Cafe.new_world
    x = w.individual(:x, type: :Dairy)
    x.assert_not_type!(:Dairy)
    report = w.repairs
    assert_equal %i[type not_a], report.candidates.map { |c| c.edits.first.kind }
    assert_equal %i[refuted entailed], report.candidates.map { |c| c.snapshot.classify(:x, :Dairy) }
    assert_includes report.candidates.first.explain, ":Dairy"
    assert report.candidates.first.to_world.repairs.conflicts.empty?
    assert_raises(Onto::InconsistencyError) { w.reason }
    refute report.truncated?
    assert report.candidates.frozen?
  end

  def test_combined_repairs_limits_and_empty_results
    w = Cafe.new_world
    %i[x y].each { |id| w.individual(id, type: %i[Plant Dairy]) }
    assert_empty w.repairs.candidates
    pairs = w.repairs(max_changes: 2)
    assert_equal 4, pairs.candidates.size
    assert pairs.candidates.all? { |c| c.edits.size == 2 && c.snapshot.frozen? }
    assert w.repairs(max_trials: 1).truncated?
    assert w.repairs(max_changes: 2, limit: 1).truncated?
    assert_raises(ArgumentError) { w.repairs(max_trials: 0) }
    assert_empty Cafe.new_world.repairs.candidates
  end

  def test_positive_and_negative_edges_keep_unrelated_citations
    w = Cafe.new_world
    w.source(:menu, name: "Menu")
    d = w.individual(:drink, type: :Drink)
    d.set!(:ingredients, [:x, :x, :y], source: :menu)
    d.assert_not!(:ingredients, :x)
    choices = w.repairs.candidates
    assert_equal %i[negative value], choices.map { |c| c.edits.first.kind }.sort
    s = choices.find { |c| c.edits.first.kind == :value }.snapshot
    assert_equal [:y], s.property_value(:drink, :ingredients)
    assert_equal [:menu], s.value_evidence(:drink, :ingredients, :y).sources
    assert_equal [:x, :x, :y], d.ingredients
  end

  def test_identity_and_closure_can_be_retracted
    w = Cafe.new_world
    w.assert_same!(:a, :b)
    w.assert_different!(:b, :a)
    assert_equal %i[different same], w.repairs.candidates.map { |c| c.edits.first.kind }.sort
    w = Cafe.new_world
    w.individual(:d, type: :ContainsCoffee).close_property!(:ingredients)
    assert_includes w.repairs.candidates.map { |c| c.edits.first.kind }, :closed
  end
end
