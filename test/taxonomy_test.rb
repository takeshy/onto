# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/prices"
require_relative "../examples/classification"
require "rdf/turtle"

class TaxonomyTest < Minitest::Test
  def test_equivalence_is_bidirectional_and_isolated_from_asserted_turtle
    schema = ClassificationDemo::Menu
    assert_equal [:Budget], schema.equivalent_concepts(:Cheap)
    assert_equal [:Cheap], schema.equivalent_concepts(:Budget)
    assert_empty schema.equivalent_concepts(:LunchOffer)
    assert_includes schema.explain_equivalence(:Cheap, :Budget), ":Budget の同値定義"
    assert_includes schema.explain_equivalence(:Cheap, :Budget), ":Cheap の同値定義"
    assert_includes schema.explain_equivalence(:LunchOffer, :Cheap), "未確定"
    assert_includes schema.taxonomy_to_mermaid(inferred: true), "c_Budget -. equivalent .- c_Cheap"
    text = schema.inferred_axioms_to_turtle
    graph = RDF::Graph.new << RDF::Turtle::Reader.new(text, validate: true, logger: false)
    assert_equal 8, graph.count
    assert_includes text, ":Multilingual owl:disjointWith :SingleLabel ."
    assert_includes text, ":Budget owl:equivalentClass :Cheap ."
    assert_includes text, ":Impossible owl:equivalentClass owl:Nothing ."
    refute_includes text, ":Impossible rdfs:subClassOf"
    refute_includes text, ":SetLunch rdfs:subClassOf :Product ."
    refute_includes schema.to_turtle, ":Budget owl:equivalentClass :Cheap ."
    report = schema.redundant_axioms
    assert report.frozen?
    assert_equal [[:SetLunch, :sub_class_of, :Product]], report.map { |r| [r.concept, r.kind, r.target] }
    assert_includes report.first.explain, ":LunchOffer"
  end

  def test_redundancy_requires_a_proof_without_the_tested_axiom
    schema = Onto.define(prefix: "urn:redundancy:") do
      concept(:A) { property :value, type: :integer }
      concept(:B) { sub_class_of :A }
      concept(:C) do
        sub_class_of :A
        sub_class_of :B
        sub_class_of data_some_values_from(:value, lt: 400)
        sub_class_of data_some_values_from(:value, lt: 500)
      end
      concept(:Defined) do
        sub_class_of :A
        equivalent_to data_some_values_from(:value, lt: 500)
      end
    end
    issues = schema.redundant_axioms
    assert_equal [:A, [:data_some_values_from, :value, :integer, nil, 499]], issues.map(&:target)
    assert_equal [:C], issues.map(&:concept).uniq
    assert_equal :entailed, schema.subsumption(:C, :Defined)
    assert_equal :unknown, schema.subsumption(:Defined, :C)
  end

  def test_subsumption_uses_the_full_definition_and_keeps_explicit_edges_separate
    schema = PricesDemo::Menu
    assert_equal :entailed, schema.subsumption(:LunchOffer, :Cheap)
    assert_equal :unknown, schema.subsumption(:Cheap, :LunchOffer)
    assert_equal [:Cheap], schema.inferred_parents_of(:LunchOffer)
    refute_includes schema.ancestors_of(:LunchOffer), :Cheap
    assert_includes schema.explain_subsumption(:LunchOffer, :Cheap), "300"
    assert_includes schema.taxonomy_to_mermaid(inferred: true), "c_Cheap -. inferred .-> c_LunchOffer"
    refute_includes schema.taxonomy_to_mermaid, "inferred"
    refute_includes schema.to_turtle, ":LunchOffer rdfs:subClassOf :Cheap"
    assert_raises(ArgumentError) { schema.subsumption(:Cheap, :Missing) }
  end

  def test_forward_references_nested_filler_and_separate_witnesses
    schema = Onto.define(prefix: "urn:sub:") do
      concept(:A) { sub_class_of some_values_from(:items, is_a: :Set) }
      concept(:B) { equivalent_to some_values_from(:items, is_a: :Drink) }
      concept(:Set) { sub_class_of intersection_of(:Coffee, :Hot) }
      concept(:Coffee) { sub_class_of :Drink }
      concept(:Drink) { property :items }
      concept(:Hot) { property :n, type: :integer }
      concept(:Meal) do
        sub_class_of data_some_values_from(:n, gte: 300)
        sub_class_of data_some_values_from(:n, lt: 500)
      end
      concept(:Range) { equivalent_to data_some_values_from(:n, gte: 300, lt: 500) }
      concept(:Restricted) do
        sub_class_of :Hot
        equivalent_to data_some_values_from(:n, lt: 500)
      end
      concept(:Necessary) { sub_class_of data_some_values_from(:n, lt: 500) }
    end
    t = schema.taxonomy
    assert_equal :entailed, t.subsumption(:A, :B)
    assert_equal :entailed, t.subsumption(:Set, :Drink)
    assert_equal :unknown, t.subsumption(:Meal, :Range)
    assert_equal :unknown, t.subsumption(:Meal, :Restricted)
    assert_equal :unknown, t.subsumption(:Meal, :Necessary)
    assert_equal :entailed, t.subsumption(:Hot, :Hot)
    assert_includes t.explain_subsumption(:Meal, :Range), "未確定"
    assert t.ancestors_of(:Set).frozen?
  end
end
