# frozen_string_literal: true

require_relative "test_helper"
require_relative "../script/fuzz_hermit"

class HermitCasesTest < Minitest::Test
  def test_multiple_seed_ranges_preserve_replay_ids_and_skip_overlaps
    assert_equal [0, 1, 2, 1729, 1730], HermitFuzz.seed_list("0,1,1729", 2)
    assert_equal [63], HermitFuzz.seed_list("63", 1)
    ["", "3,", "3,x"].each { |s| assert_raises(ArgumentError) { HermitFuzz.seed_list(s, 1) } }
    assert_raises(ArgumentError) { HermitFuzz.seed_list("3", 0) }
  end

  def test_seeds_reproduce_schemas_with_nested_operators
    schemas = 32.times.map { |i| HermitCases::Generator.new(1729 + i).generate }
    assert_equal schemas.first, HermitCases::Generator.new(1729).generate
    operators = schemas.flatten
    [*HermitCases::OPERATORS, :has_value, :sub_class_of, :equivalent_to, :disjoint_with, :close].each do |op|
      assert_includes operators, op
    end
    turtle = schemas.map { |rows| HermitCases.build(rows).schema.to_turtle }
    assert_operator turtle.uniq.size, :>, 25
    assert_equal turtle.first, HermitCases.build(schemas.first).schema.to_turtle
  end

  def test_nested_qualified_union_and_closed_list
    rows = [
      [:equivalent_to, :D, [:all_values_from, :parts, [:union_of, [:min_cardinality, :links, 1, :A], :B]]],
      [:disjoint_with, :A, :B], [:type, :z, :A],
      [:edge, :x, :parts, :y], [:edge, :y, :links, :z], [:close, :x, :parts]
    ]
    world = HermitCases.build(rows)
    assert_equal :entailed, world.reason.classify(:x, :D)
    assert_includes world.to_turtle, "owl:minQualifiedCardinality"
    assert_includes world.to_turtle, "owl:oneOf"
    refute_includes world.schema.to_turtle, "owl:oneOf"
    before = world.to_turtle
    HermitCases.reductions(rows).each { |smaller| HermitCases.build(smaller) }
    assert_equal before, HermitCases.build(rows).to_turtle
  end

  def test_individual_absence_is_unknown_and_not_a_negative_answer
    hermit = HermitFuzz.individual_answers(["x A", "y not B"])
    actual = { "individual x A" => :unknown, "individual y B" => :entailed, "individual z C" => :refuted }
    differences = HermitFuzz.differences(hermit, actual)
    assert_equal %i[missing unsound unsound], differences.map(&:kind)
    assert_equal %i[entailed refuted unknown], differences.map(&:hermit)
    assert_equal :consistency, HermitFuzz::Difference.new("world consistent", true, false).kind
  end

  def test_reducer_keeps_the_same_query_and_direction
    target = HermitFuzz::Difference.new("schema D empty", :entailed, :unknown)
    other = HermitFuzz::Difference.new("schema D empty", :unknown, :entailed)
    rows = [[:type, :x, :C], [:equivalent_to, :D, [:intersection_of, :C, [:min_cardinality, :links, 2, :A]]]]
    result = HermitFuzz.shrink({ 1 => rows }, { 1 => target }) do |batch|
      batch.map { |trial| [trial.flatten.include?(:min_cardinality) ? target : other] }
    end
    assert_equal [[:equivalent_to, :D, [:min_cardinality, :links, 0]]], result[1]
  end

  def test_replay_uses_the_saved_input_independently_of_the_generator
    rows = HermitCases::Generator.new(849).generate
    Dir.mktmpdir do |dir|
      file = File.join(dir, "case.json")
      File.write(file, JSON.pretty_generate(rows))
      assert_equal rows, HermitCases.load_case(file)
    end
  end

  # HermiT で同じ差が残ることを確認しながら縮小した反例。
  def test_required_edge_contradicts_zero_limit
    w = HermitCases.build([[:equivalent_to, :E, [:max_cardinality, :links, 0]],
                           [:sub_class_of, :E, [:has_value, :links, :x]]])
    assert_includes w.schema.unsatisfiable_concepts, :E
    assert_includes w.schema.explain_unsatisfiable(:E), ":links"
    assert_equal :refuted, w.reason.classify(:x, :E)
    w[:x].assert_type!(:E)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_existence_requires_a_satisfiable_intersection
    w = HermitCases.build([[:disjoint_with, :A, :C],
                           [:sub_class_of, :E, [:some_values_from, :links, [:intersection_of, :A, :C]]]])
    assert_includes w.schema.unsatisfiable_concepts, :E
    w = HermitCases.build([[:equivalent_to, :D, [:some_values_from, :parts,
                                                 [:intersection_of, [:complement_of, :C], :C]]]])
    assert_includes w.schema.unsatisfiable_concepts, :D
    assert_equal :refuted, w.reason.classify(:x, :D)
  end

  def test_required_edge_and_universal_must_agree_on_the_named_target
    rows = [[:disjoint_with, :B, :A], [:type, :x, :B],
            [:equivalent_to, :E, [:intersection_of, [:has_value, :parts, :x], [:all_values_from, :parts, :A]]]]
    w = HermitCases.build(rows)
    refute_includes w.schema.unsatisfiable_concepts, :E
    assert_equal :refuted, w.reason.classify(:y, :E)
    assert_equal :unknown, HermitCases.build(rows.drop(1)).reason.classify(:y, :E)
  end

  def test_double_negation_and_empty_complements
    schema = HermitCases.build([[:equivalent_to, :D, [:complement_of, [:complement_of, :A]]]]).schema
    assert_equal :entailed, schema.subsumption(:D, :A)
    assert_equal :entailed, schema.subsumption(:A, :D)
    w = HermitCases.build([[:equivalent_to, :D, [:complement_of, :C]],
                           [:sub_class_of, :C, :B], [:disjoint_with, :C, :B]])
    assert_equal :entailed, w.schema.subsumption(:A, :D)
    assert_equal :entailed, w.reason.classify(:x, :D)
    rows = [[:equivalent_to, :F, [:complement_of, :C]], [:sub_class_of, :F, [:intersection_of, :E, :C]]]
    assert_equal :entailed, HermitCases.build(rows).schema.subsumption(:A, :C)
    # 同値定義に親もあるなら、概念が空でも補集合が空とは限らない。
    guarded = HermitCases.build(rows + [[:sub_class_of, :F, :B]])
    assert_equal :unknown, guarded.schema.subsumption(:A, :C)
  end

  # Seeds 479 / 849: 参照先が元の個体を指す条件。反証の探索が自分自身に戻る。
  def test_recursive_has_value_does_not_prove_its_own_refutation
    world = HermitCases.build([
      [:sub_class_of, :E, [:all_values_from, :parts, [:intersection_of, :A, [:has_value, :parts, :x]]]],
      [:type, :x, :E], [:edge, :x, :parts, :y], [:disjoint_with, :A, :B]
    ])
    s = world.reason
    assert_equal :entailed, s.classify(:y, :A)
    assert_equal :entailed, s.classify_value(:y, :parts, :x)
    assert_equal :unknown, s.classify_value(:x, :parts, :x)
    world[:x].assert_type!(:B)
    after = world.reason
    assert_equal :refuted, after.classify_value(:x, :parts, :x)
    assert_equal :unknown, s.classify_value(:x, :parts, :x)
  end
end
