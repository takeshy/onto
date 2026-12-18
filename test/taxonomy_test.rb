# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/prices"

class TaxonomyTest < Minitest::Test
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
