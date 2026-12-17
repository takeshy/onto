# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/catalog"
require_relative "../examples/regions"

class TurtleImportTest < Minitest::Test
  def test_cafe_recovers_closure_differences_and_behavior
    world = CafeDemo.new_world
    CafeDemo.close_ingredients(world)
    before = world.reason
    facts = before.facts_to_turtle
    refute_includes facts, ":oat_latte a :DairyFree"
    imported = world.schema.world_from_turtle(facts)
    assert before.diff(imported.reason).empty?
    assert imported[:oat_latte].closed?(:ingredients)
    assert imported.reason.different?(:espresso, :oat_milk)
    imported[:oat_latte].ingredients = [:cow_milk]
    refute_respond_to imported.reason[:oat_latte], :allergy_badge
    assert_respond_to before[:oat_latte], :allergy_badge
  end

  def test_empty_closure_and_unregistered_reference
    world = CafeDemo.new_world
    item = world[:oat_latte]
    item.ingredients = []
    item.close_property!(:ingredients)
    world[:oat_milk].made_from = [:missing]
    imported = world.schema.world_from_turtle(world.reason.facts_to_turtle)
    assert imported[:oat_latte].closed?(:ingredients)
    assert_respond_to imported.reason[:oat_latte], :allergy_badge
    assert_equal [:missing], imported.reason[:oat_milk].made_from
  end

  def test_catalog_and_relations_are_recomputed
    [CatalogDemo.new_world, RegionsDemo.new_world].each do |world|
      before = world.reason
      after = world.schema.world_from_turtle(before.facts_to_turtle).reason
      assert before.diff(after).empty?
    end
  end

  def test_boolean_and_unknown_data
    schema = Onto.define(prefix: "https://example.org/test#") do
      concept(:Item) { property :enabled, type: :boolean, multiple: false, domain: :Item }
    end
    prefix = "@prefix : <#{schema.prefix}> . "
    snap = schema.world_from_turtle(prefix + ":x :enabled false .").reason
    assert_equal false, snap[:x].enabled
    [":x :enabled 0 .", ":x :enabled true, false .", ":x a :Unknown .",
     ":x :unknown true .", ":x :enabled ", "<urn:other> :enabled true .",
     "[] :enabled true ."].each do |bad|
      assert_raises(ArgumentError, bad) { schema.world_from_turtle(prefix + bad) }
    end
  end

  def test_rejects_invalid_closures_foreign_vocabularies_and_schema_documents
    world = CafeDemo.new_world
    CafeDemo.close_ingredients(world)
    facts = world.reason.facts_to_turtle
    assert_raises(ArgumentError) { world.schema.world_from_turtle(facts.sub("( :espresso :oat_milk )", "( :espresso )")) }
    assert_raises(ArgumentError) { world.schema.world_from_turtle(facts.sub("owl:allValuesFrom", "owl:someValuesFrom")) }
    catalog = CatalogDemo.new_world
    assert_raises(ArgumentError) { catalog.schema.world_from_turtle(catalog.reason.to_turtle) }
    data = catalog.reason.facts_to_turtle.sub("MenuTerms/Latte", "Vendor/Coffee")
    assert_raises(ArgumentError) { catalog.schema.world_from_turtle(data) }
  end
end
