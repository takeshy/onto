# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/catalog"
require_relative "../examples/regions"

class SparqlTest < Minitest::Test
  def test_select_and_ask_over_current_and_previous_types
    world = CafeDemo.new_world
    CafeDemo.close_ingredients(world)
    before = world.reason
    query = "ASK { :oat_latte a :DairyFree }"
    assert_equal false, before.sparql(query, inferred: false)
    assert_equal true, before.sparql(query)
    world[:oat_latte].ingredients = [:cow_milk]
    assert_equal false, world.reason.sparql(query)
    assert_equal true, before.sparql(query)
    rows = before.sparql(<<~SPARQL)
      SELECT ?drink ?price WHERE {
        ?drink a :DairyFree ; :price ?price .
        FILTER (?price > 500)
      }
    SPARQL
    assert_equal ["#{before.schema.prefix}oat_latte"], rows.map { |row| row[:drink].to_s }
    assert_equal 850, rows.first[:price].object
    refute_includes before.to_turtle, ":oat_latte a :DairyFree ."
  end

  def test_graph_is_disposable_and_includes_inheritance_only_when_requested
    snapshot = CafeDemo.new_world.reason
    graph = snapshot.to_rdf_graph
    size = graph.count
    graph.clear
    assert_operator size, :>, 0
    assert_equal size, snapshot.to_rdf_graph.count
    refute snapshot.sparql("ASK { :espresso a :Ingredient }", inferred: false)
    assert snapshot.sparql("ASK { :espresso a :Ingredient }")
    assert snapshot.sparql("ASK { :CoffeeBean rdfs:subClassOf :PlantBased }", inferred: false)
  end

  def test_inferred_links_and_aggregate
    snap = RegionsDemo.new_world.reason
    query = "ASK { :kyoto :located_in :japan . :japan :contains :kyoto }"
    refute snap.sparql(query, inferred: false)
    assert snap.sparql(query)
    rows = snap.sparql("SELECT (COUNT(?city) AS ?count) WHERE { ?city :located_in :japan }")
    assert_equal 2, rows.first[:count].object
    assert_equal [:kansai], snap.records[:kyoto].props[:located_in]
  end

  def test_join_through_a_controlled_vocabulary
    snap = CatalogDemo.new_world.reason
    result = snap.sparql(<<~SPARQL)
      SELECT ?product ?label WHERE {
        ?product rdf:type :Product ; :category ?term .
        ?term skos:broader ?parent .
        ?parent skos:prefLabel ?label .
        FILTER (lang(?label) = "ja")
      }
    SPARQL
    assert_equal ["コーヒー"], result.map { |row| row[:label].to_s }
    assert_equal "#{snap.schema.prefix}latte", result.first[:product].to_s
    assert snap.sparql("PREFIX c: <#{snap.schema.prefix}> ASK { c:latte c:made_by c:cafe }")
  end

  def test_rejects_nonlocal_queries_updates_and_invalid_input
    snapshot = CatalogDemo.new_world.reason
    queries = [
      "SELECT * FROM <urn:other> WHERE { ?s ?p ?o }",
      "PREFIX a: <urn:a:> SELECT ?s FROM NAMED <urn:graph> WHERE { GRAPH ?g { ?s ?p ?o } }",
      "ASK { SERVICE <urn:remote> { ?s ?p ?o } }",
      "ASK { FILTER EXISTS { SERVICE SILENT <urn:remote> { ?s ?p ?o } } }",
      "PREFIX a: <urn:a:> CONSTRUCT { ?s ?p ?o } WHERE { ?s ?p ?o }",
      "DESCRIBE :latte", "DELETE WHERE { ?s ?p ?o }", "ASK {", nil
    ]
    queries.each { |text| assert_raises(ArgumentError, text.to_s) { snapshot.sparql(text) } }
    assert snapshot.sparql('ASK { :latte :category ?v . FILTER ("SERVICE" = "SERVICE") }')
  end
end
