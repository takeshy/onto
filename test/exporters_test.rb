# frozen_string_literal: true

require_relative "test_helper"

class ExportersTest < CafeTest
  def test_turtle_exports_the_definition_and_evidence_without_materializing_inferences
    CafeDemo.close_ingredients(@world)
    turtle = @world.reason.to_turtle
    assert_includes turtle, "@prefix : <http://example.org/cafe#> ."
    assert_match(/:DairyFree owl:equivalentClass .*owl:intersectionOf \( :Drink .*owl:complementOf :Dairy/, turtle)
    assert_includes turtle, ":ingredients a owl:ObjectProperty ."
    assert_includes turtle, ":price a owl:DatatypeProperty ; rdfs:range xsd:integer ."
    assert_includes turtle, ":oat_latte :price 850 ."
    assert_includes turtle, "owl:oneOf ( :espresso :oat_milk )"
    assert_includes turtle, ":oat_latte a :Drink ."
    refute_includes turtle, ":oat_latte a :DairyFree ."
    refute_includes turtle, ":oat_milk a :NonDairyIngredient ."
    assert_includes turtle, "owl:someValuesFrom :CoffeeBean"
    assert_includes turtle, 'owl:minCardinality "2"^^xsd:nonNegativeInteger'
    assert_includes turtle, ":espresso owl:differentFrom :oat_milk ."
    refute_includes turtle, ":oat_latte a :ContainsCoffee ."
    refute_includes turtle, ":oat_latte a :Blend ."
  end

  def test_open_and_closed_empty_properties_and_escaped_literals
    latte = @world[:oat_latte]
    latte.ingredients = []
    latte.note = "注文 \"A\"\n氷少なめ"
    refute_includes @world.reason.closure_to_turtle, "owl:allValuesFrom"
    latte.close_property!(:ingredients)
    facts = @world.reason.closure_to_turtle
    assert_includes facts, "owl:onProperty :ingredients ; owl:allValuesFrom owl:Nothing"
    assert_includes facts, ':oat_latte :note "注文 \"A\"\n氷少なめ" .'
    refute_includes facts, "owl:oneOf"
  end

  def test_graph_reports_counterexamples_and_distinguishes_asserted_from_inferred
    latte = @world[:oat_latte]
    latte.ingredients = [:cow_milk]
    latte.close_property!(:ingredients)
    snap = @world.reason
    graph = snap.to_mermaid(latte, :DairyFree)
    assert_includes graph, "反例"
    assert_includes graph, "i_cow_milk"
    refute_includes graph, "inferred"
    assert_includes snap.to_mermaid(:oat_latte, :Drink), "asserted"
    assert_includes snap.to_mermaid(:espresso, :Ingredient), "inherited"
  end
end
