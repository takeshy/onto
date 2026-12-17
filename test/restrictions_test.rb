# frozen_string_literal: true

require_relative "test_helper"

class RestrictionsTest < Minitest::Test
  Cafe = Onto.define(prefix: "https://example.org/latte#") do
    concept :Latte do
      sub_class_of :Drink
      sub_class_of some_values_from(:ingredients, is_a: :Espresso)
      sub_class_of min_cardinality(:ingredients, 2)
    end
    concept(:IcedLatte) { sub_class_of :Latte }
    concept :Drink do
      property :ingredients, multiple: true
    end
    concept :Espresso
    concept(:Milk) { disjoint_with :Espresso }
  end

  def test_satisfying_necessary_conditions_does_not_classify
    w = Cafe.new_world
    w.individual(:cup, type: :Drink).ingredients = [:shot, :milk]
    w.individual(:shot, type: :Espresso)
    w.individual(:milk, type: :Milk)
    snap = w.reason
    refute_kind_of Cafe::Latte, snap[:cup]
    assert_includes snap.explain_not(:cup, :Latte), "equivalent_to"
    refute_includes snap.to_mermaid(:cup, :Latte), '"inferred"'
    assert_equal [:Drink], Cafe::Latte.meta.parents
    assert_empty Cafe::Latte.meta.axioms
    assert_equal 2, Cafe::Latte.meta.restrictions.size
    assert_raises(FrozenError) { Cafe::Latte.meta.restrictions.clear }
    assert_includes snap.to_turtle, ":Latte rdfs:subClassOf [ a owl:Restriction ; owl:onProperty :ingredients ; owl:someValuesFrom :Espresso ]"
    assert_includes snap.to_turtle, ":Latte rdfs:subClassOf [ a owl:Restriction ; owl:onProperty :ingredients ; owl:minCardinality"
    refute_includes snap.to_turtle, "owl:equivalentClass"
  end

  def test_open_existence_and_count_do_not_create_witnesses_but_closure_can_refute
    w = Cafe.new_world
    cup = w.individual(:cup, type: :IcedLatte)
    before = w.reason
    assert_kind_of Cafe::Drink, before[:cup]
    assert_nil before[:cup].ingredients
    assert_equal [:cup], before.individuals.keys
    cup.close_property!(:ingredients)
    error = assert_raises(Onto::InconsistencyError) { w.reason }
    assert_includes error.message, "空の値集合"
    assert_includes error.message, "最大 0 個"
    cup.ingredients = [:milk, :cream]
    [:milk, :cream].each { |id| w.individual(id, type: :Milk) }
    assert_includes assert_raises(Onto::InconsistencyError) { w.reason }.message, "排他的"
    cup.open_property!(:ingredients)
    assert_kind_of Cafe::Latte, w.reason[:cup]
  end

  def test_necessary_restrictions_of_inferred_types_feed_other_definitions
    schema = Onto.define(prefix: "urn:rules:") do
      concept :Other do
        equivalent_to all_values_from(:items, not_a: :Milk)
      end
      concept :WithCoffee do
        equivalent_to some_values_from(:items, is_a: :Coffee)
      end
      concept :Selected do
        property :flag, type: :boolean
        property :items, multiple: true
        equivalent_to has_value(:flag, true)
        sub_class_of all_values_from(:items, is_a: :Coffee)
        sub_class_of all_values_from(:items, not_a: :Milk)
        sub_class_of some_values_from(:items, is_a: :Coffee)
      end
      concept :Coffee
      concept :Milk
    end
    [[:other, :x, :source], [:source, :x, :other]].each do |order|
      w = schema.new_world
      order.each { |id| w.individual(id) }
      w[:other].items = [:x]
      w[:other].close_property!(:items)
      w[:source].items = [:x]
      w[:source].flag = true
      snap = w.reason
      assert_kind_of schema::Selected, snap[:source]
      assert_kind_of schema::WithCoffee, snap[:other]
      assert_kind_of schema::Other, snap[:other]
      refute_kind_of schema::Selected, snap[:other]
      assert_includes snap.explain(:other, :Other), ":flag"
      assert_includes snap.explain(:x, :Coffee), ":Selected"
      assert_equal [:has_value], snap.evidence(:source, :Selected).premises.map(&:kind)
      refute_includes snap.to_mermaid(:source, :Selected), ":items"
      assert_includes snap.to_turtle, ":Selected owl:equivalentClass [ a owl:Restriction ; owl:onProperty :flag ; owl:hasValue true ]"
      w[:source].items = []
      assert_kind_of schema::Selected, w.reason[:source]
      w[:source].close_property!(:items)
      assert_raises(Onto::InconsistencyError) { w.reason }
    end
  end

  def test_schema_validation_and_diff_include_restrictions
    assert_raises(ArgumentError) do
      Onto.define(prefix: "urn:bad:") do
        concept(:A) { sub_class_of some_values_from(:unknown, is_a: :A) }
      end
    end
    schemas = [false, true].map do |add|
      Onto.define(prefix: "urn:diff:") do
        concept :Box do
          property :items
          sub_class_of min_cardinality(:items, 1) if add
        end
      end
    end
    diff = schemas.first.diff(schemas.last)
    assert diff.storage_compatible?
    assert_includes diff.explain, "concept.Box.restrictions"
    assert_includes diff.explain, "min_cardinality"
  end

  def test_existence_and_minimum_can_be_proven_without_naming_individuals
    schema = Onto.define(prefix: "urn:existence:") do
      concept :Latte do
        property :items, multiple: true
        sub_class_of some_values_from(:items, is_a: :Espresso)
        sub_class_of min_cardinality(:items, 3)
      end
      concept(:Coffee) { disjoint_with :Tea }
      concept(:Espresso) { sub_class_of :Coffee }
      concept :Tea
      concept(:CoffeeDrink) { equivalent_to some_values_from(:items, is_a: :Coffee) }
      concept(:Pair) { equivalent_to min_cardinality(:items, 2) }
      concept(:Four) { equivalent_to min_cardinality(:items, 4) }
      concept(:TeaOnly) { sub_class_of all_values_from(:items, is_a: :Tea) }
      concept(:NoCoffee) { sub_class_of all_values_from(:items, not_a: :Coffee) }
    end
    w = schema.new_world
    cup = w.individual(:cup, type: :Latte)
    snap = w.reason
    assert_nil snap[:cup].items
    assert_kind_of schema::CoffeeDrink, snap[:cup]
    assert_kind_of schema::Pair, snap[:cup]
    refute_kind_of schema::Four, snap[:cup]
    assert_includes snap.explain(:cup, :CoffeeDrink), ":Latte"
    assert_includes snap.to_mermaid(:cup, :CoffeeDrink), "c_Latte"
    assert_includes snap.to_mermaid(:cup, :Pair), "c_Latte"
    [:TeaOnly, :NoCoffee].each do |type|
      cup.assert_type!(type)
      assert_includes assert_raises(Onto::InconsistencyError) { w.reason }.message, "全称制約"
      cup.retract_type!(type)
    end
  end
end
