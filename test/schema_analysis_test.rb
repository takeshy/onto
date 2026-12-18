# frozen_string_literal: true

require_relative "test_helper"

class SchemaAnalysisTest < Minitest::Test
  def test_data_ranges_and_propagation_without_individuals
    schema = Onto.define(prefix: "urn:analysis:") do
      concept(:Small) do
        property :price, type: :integer
        property :title, type: :string
        property :item
        sub_class_of data_all_values_from(:price, lt: 500)
      end
      concept(:Impossible) do
        sub_class_of :Small
        sub_class_of data_some_values_from(:price, gte: 500)
      end
      concept(:EmptyOK) do
        sub_class_of :Small
        sub_class_of data_all_values_from(:price, gte: 500)
      end
      concept(:BadName) do
        equivalent_to intersection_of(has_value(:title, "注文"), data_all_values_from(:title, length: 1))
      end
      concept(:Either) { equivalent_to union_of(:Impossible, :BadName) }
      concept(:Order) { sub_class_of some_values_from(:item, is_a: :Either) }
      concept(:Separate) do
        sub_class_of data_some_values_from(:price, lt: 500)
        sub_class_of data_some_values_from(:price, gte: 500)
      end
    end
    assert_equal %i[BadName Either Impossible Order], schema.unsatisfiable_concepts
    assert_includes schema.explain_unsatisfiable(:Impossible), "500"
    assert_includes schema.explain_unsatisfiable(:BadName), "注文"
    assert_equal :entailed, schema.subsumption(:Impossible, :Separate)
    assert_empty schema.inferred_parents_of(:Impossible)
    world = schema.new_world
    world.individual(:x, type: :Impossible)
    assert_raises(Onto::InconsistencyError) { world.reason }
  end

  def test_inherited_disjointness_propagates_through_existentials_but_not_empty_universals
    schema = Onto.define(prefix: "urn:analysis:") do
      concept(:Order) { sub_class_of some_values_from(:items, is_a: :Drink) }
      concept(:Drink) { sub_class_of min_cardinality(:items, 1, is_a: :Impossible) }
      concept(:EmptyOK) { sub_class_of all_values_from(:items, is_a: :Impossible) }
      concept(:Impossible) do
        sub_class_of :Plant
        sub_class_of :Dairy
      end
      concept(:Plant) { disjoint_with :Dairy }
      concept(:Both) { equivalent_to intersection_of(:Plant, :Dairy) }
      concept(:Dairy) { property :items }
    end
    assert_equal %i[Both Drink Impossible Order], schema.unsatisfiable_concepts
    assert_includes schema.explain_unsatisfiable(:Both), ":Dairy"
    assert_includes schema.explain_unsatisfiable(:Impossible), ":Plant"
    assert_includes schema.explain_unsatisfiable(:Order), ":Drink"
    assert_nil schema.explain_unsatisfiable(:EmptyOK)
    assert_empty schema.new_world.reason.individuals
    assert_raises(ArgumentError) { schema.explain_unsatisfiable(:Missing) }
  end

  def test_bounds_use_the_direction_of_property_and_qualifier_inclusion
    schema = Onto.define(prefix: "urn:bounds:") do
      concept :Order do
        property :item
        property :main, sub_property_of: :item
        property :owner, functional: true
        sub_class_of max_cardinality(:item, 1)
      end
      concept(:Bad) do
        sub_class_of :Order
        sub_class_of exact_cardinality(:main, 2, is_a: :Order)
      end
      concept(:Good) do
        sub_class_of min_cardinality(:item, 2)
        sub_class_of max_cardinality(:main, 1, is_a: :Order)
      end
      concept(:TwoOwners) { sub_class_of min_cardinality(:owner, 2) }
      concept(:Conflict) do
        sub_class_of all_values_from(:item, not_a: :Order)
        sub_class_of some_values_from(:main, is_a: :Order)
      end
    end
    assert_equal %i[Bad Conflict TwoOwners], schema.unsatisfiable_concepts
    assert_includes schema.explain_unsatisfiable(:Bad), "2"
    assert_includes schema.explain_unsatisfiable(:Conflict), ":item"
    assert_empty CafeDemo::CafeOntology.unsatisfiable_concepts
  end
end
