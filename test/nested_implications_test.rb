# frozen_string_literal: true

require_relative "test_helper"
require_relative "../script/hermit_cases"

class NestedImplicationsTest < Minitest::Test
  def test_empty_nested_witness_is_impossible_even_when_open
    w = HermitCases.build([
      [:sub_class_of, :C, :A], [:disjoint_with, :C, :A],
      [:equivalent_to, :D, [:some_values_from, :links,
                            [:some_values_from, :parts, [:intersection_of, :C, :B]]]]
    ])
    assert_includes w.schema.unsatisfiable_concepts, :D
    assert_equal :refuted, w.reason.classify(:x, :D)
    w[:x].assert_type!(:D)
    error = assert_raises(Onto::InconsistencyError) { w.reason }
    assert_includes error.conflicts.map(&:to_text).join, ":C"
  end

  def test_empty_scope_propagates_only_through_required_witnesses
    w = HermitCases.build([
      [:disjoint_with, :A, :B],
      [:sub_class_of, :D, [:min_cardinality, :links, 2,
                           [:exact_cardinality, :parts, 1, [:intersection_of, :A, :B]]]],
      [:sub_class_of, :E, [:some_values_from, :links,
                           [:exact_cardinality, :parts, 0, [:intersection_of, :A, :B]]]],
      [:sub_class_of, :F, [:some_values_from, :links,
                           [:all_values_from, :parts, [:intersection_of, :A, :B]]]]
    ])
    assert_equal [:D], w.schema.unsatisfiable_concepts
    assert_equal :unknown, w.reason.classify(:x, :F)
  end

  def test_empty_union_requires_every_alternative_to_be_impossible
    w = HermitCases.build([
      [:disjoint_with, :A, :B], [:sub_class_of, :C, :A], [:sub_class_of, :C, :B],
      [:sub_class_of, :D, [:some_values_from, :links, [:union_of, :C, [:intersection_of, :A, :B]]]],
      [:sub_class_of, :E, [:some_values_from, :links, [:union_of, :C, :B]]]
    ])
    assert_includes w.schema.unsatisfiable_concepts, :D
    refute_includes w.schema.unsatisfiable_concepts, :E
    assert_equal :refuted, w.reason.classify(:x, :D)
    assert_equal :unknown, w.reason.classify(:x, :E)
  end

  def test_no_values_implies_every_universal_without_closure
    w = HermitCases.build([
      [:sub_class_of, :D, [:complement_of, [:min_cardinality, :parts, 1]]],
      [:equivalent_to, :F, [:all_values_from, :parts, [:all_values_from, :parts, :A]]],
      [:equivalent_to, :E, [:max_cardinality, :parts, 0]],
      [:type, :x, :D]
    ])
    assert_equal :entailed, w.schema.subsumption(:D, :F)
    assert_equal :entailed, w.schema.subsumption(:D, :E)
    s = w.reason
    assert_equal :entailed, s.classify(:x, :F)
    assert_equal :refuted, s.classify_value(:x, :parts, :y)
    assert_equal :unknown, s.classify(:y, :F)
    assert_equal w.to_turtle, s.to_turtle
    w[:x].parts = [:y]
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_universal_with_empty_filler_forbids_even_unqualified_existence
    w = HermitCases.build([
      [:sub_class_of, :C, :A], [:disjoint_with, :C, :A],
      [:sub_class_of, :D, [:all_values_from, :parts, :C]],
      [:equivalent_to, :E, [:max_cardinality, :parts, 0]],
      [:equivalent_to, :F, [:min_cardinality, :parts, 1]], [:type, :x, :D]
    ])
    assert_equal :entailed, w.schema.subsumption(:D, :E)
    assert_equal :refuted, w.reason.classify(:x, :F)
    assert_equal :refuted, w.reason.classify_value(:x, :parts, :z)
    w[:x].parts = [:z]
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_qualified_zero_is_not_an_empty_property
    w = HermitCases.build([
      [:sub_class_of, :D, [:complement_of, [:min_cardinality, :parts, 1, :A]]],
      [:equivalent_to, :E, [:all_values_from, :parts, [:complement_of, :A]]],
      [:equivalent_to, :F, [:all_values_from, :parts, :B]], [:type, :x, :D], [:edge, :x, :parts, :y]
    ])
    assert_equal :entailed, w.schema.subsumption(:D, :E)
    assert_equal :entailed, w.reason.classify(:x, :E)
    assert_equal :refuted, w.reason.classify(:y, :A)
    assert_equal :unknown, w.reason.classify(:x, :F)
  end

  def test_case_split_does_not_assign_either_branch
    w = HermitCases.build([
      [:equivalent_to, :D, [:union_of, [:intersection_of, :A, :C], [:complement_of, :C]]],
      [:type, :x, :A]
    ])
    assert_equal :entailed, w.schema.subsumption(:A, :D)
    assert_equal :unknown, w.schema.subsumption(:B, :D)
    before = w.reason
    assert_equal :entailed, before.classify(:x, :D)
    assert_equal :unknown, before.classify(:x, :C)
    assert_equal :unknown, before.classify(:y, :D)
    assert_includes before.explain(:x, :D), "場合分け"
    w[:x].retract_type!(:A)
    assert_equal :unknown, w.reason(previous: before).classify(:x, :D)
    assert_equal :entailed, before.classify(:x, :D)
  end

  def test_non_membership_of_an_existential_can_exclude_a_target
    w = HermitCases.build([
      [:equivalent_to, :E, [:some_values_from, :links, [:union_of, :C, [:min_cardinality, :parts, 1, :D]]]],
      [:edge, :x, :links, :z]
    ])
    assert_equal :unknown, w.reason.classify(:z, :C)
    w.assert_not_type!(:x, :E)
    assert_equal :refuted, w.reason.classify(:z, :C)
    guarded = HermitCases.build([
      [:sub_class_of, :E, :B], [:equivalent_to, :E, [:some_values_from, :links, :C]], [:edge, :x, :links, :z]
    ])
    guarded.assert_not_type!(:x, :E)
    assert_equal :unknown, guarded.reason.classify(:z, :C)
    guarded[:x].assert_type!(:B)
    assert_equal :refuted, guarded.reason.classify(:z, :C)
  end
end
