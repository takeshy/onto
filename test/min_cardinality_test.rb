# frozen_string_literal: true

require_relative "test_helper"

class MinCardinalityTest < Minitest::Test
  def setup
    @schema = Onto.define(prefix: "https://example.org/count#") do
      concept :Drink do
        property :ingredients
      end
      concept :Blend do
        sub_class_of :Drink
        equivalent_to min_cardinality(:ingredients, 2)
        def badge = "blend"
      end
      concept :Trio do
        sub_class_of :Drink
        equivalent_to min_cardinality(:ingredients, 3)
      end
      concept :Milk
      concept(:WholeMilk) { sub_class_of :Milk }
      concept :Espresso do
        disjoint_with :Milk
        property :beans
        equivalent_to min_cardinality(:beans, 1)
      end
    end
    @world = @schema.new_world
    @drink = @world.individual(:drink, type: :Drink)
  end

  def test_asserted_difference_is_symmetric_and_snapshots_survive_retraction
    @drink.ingredients = [:oats, :coffee, :coffee]
    unknown = @world.reason
    refute_kind_of @schema::Blend, unknown[:drink]
    assert_includes unknown.explain_not(:drink, :Blend), "未確定"
    refute_includes unknown.to_mermaid(:drink, :Blend), '"inferred"'

    @world.assert_different!(:oats, :coffee)
    @world.assert_different!(:coffee, :oats)
    before = @world.reason
    assert before.different?(:oats, :coffee)
    assert before.different?(:coffee, :oats)
    refute before.different?(:coffee, :coffee)
    assert_equal "blend", before[:drink].badge
    refute_kind_of @schema::Trio, before[:drink]
    assert_includes before.to_mermaid(:drink, :Blend), "別個体"
    assert_includes before.to_mermaid(:drink, :Blend), '"inferred"'
    assert_includes before.to_turtle, 'owl:minCardinality "2"^^xsd:nonNegativeInteger'
    assert_equal 1, before.closure_to_turtle.scan(":coffee owl:differentFrom :oats .").size
    refute_includes before.closure_to_turtle, ":drink a :Blend ."
    assert_raises(FrozenError) { before.different_pairs.clear }
    assert_raises(FrozenError) { before.different_pairs.first.clear }

    @world.retract_different!(:oats, :coffee)
    after = @world.reason
    refute_respond_to after[:drink], :badge
    refute after.different?(:coffee, :oats)
    refute_includes after.closure_to_turtle, "owl:differentFrom"
    assert_equal "blend", before[:drink].badge
    assert before.different?(:coffee, :oats)
  end

  def test_three_values_need_pairwise_evidence_and_search_can_skip_candidates
    @drink.ingredients = [:a, :b, :c, :d]
    @drink.close_property!(:ingredients)
    @world.assert_different!(:a, :b)
    @world.assert_different!(:b, :c)
    @world.assert_different!(:c, :d)
    @drink.assert_type!(:Trio)
    assert_kind_of @schema::Trio, @world.reason[:drink]
    @drink.retract_type!(:Trio)

    snapshot = @world.reason
    refute snapshot.different?(:a, :c)
    refute_kind_of @schema::Trio, snapshot[:drink]
    assert_includes snapshot.explain_not(:drink, :Trio), "未確定"

    @world.assert_different!(:b, :d)
    assert_kind_of @schema::Trio, @world.reason[:drink]
  end

  def test_closed_duplicate_values_are_a_counterexample_but_open_values_are_not
    @drink.ingredients = [:coffee, :coffee]
    @drink.assert_type!(:Blend)
    assert_kind_of @schema::Blend, @world.reason[:drink]

    @drink.close_property!(:ingredients)
    error = assert_raises(Onto::InconsistencyError) { @world.reason }
    assert_includes error.message, "最大 1 個"
    @drink.retract_type!(:Blend)
    snapshot = @world.reason
    assert_includes snapshot.explain_not(:drink, :Blend), "反例:"
    assert_includes snapshot.to_mermaid(:drink, :Blend), "最大 1 個"
  end

  def test_inferred_inherited_disjointness_supplies_difference_at_fixed_point
    @drink.ingredients = [:espresso, :milk]
    espresso = @world.individual(:espresso, type: [])
    @world.individual(:milk, type: :WholeMilk)

    refute_kind_of @schema::Blend, @world.reason[:drink]
    espresso.beans = :beans
    result = @world.reason
    assert_kind_of @schema::Espresso, result[:espresso]
    assert_kind_of @schema::Blend, result[:drink]
    refute_includes result.closure_to_turtle, "owl:differentFrom"
  end

  def test_validation_and_zero_minimum
    assert_raises(ArgumentError) { @world.assert_different!(:same, :same) }
    assert_raises(ArgumentError) { @world.assert_different!(:good, "bad") }
    [-1, 1.5, "2"].each do |minimum|
      assert_raises(ArgumentError) { Onto::Axioms::MinCardinality.new(:links, minimum) }
    end
    assert_raises(ArgumentError) do
      Onto.define(prefix: "https://example.org/invalid#") do
        concept(:Item) { property :price, type: :integer; equivalent_to min_cardinality(:price, 1) }
      end
    end

    schema = Onto.define(prefix: "https://example.org/zero#") do
      concept :Optional do
        property :links
        equivalent_to min_cardinality(:links, 0)
      end
    end
    world = schema.new_world
    world.individual(:item, type: []).close_property!(:links)
    assert_kind_of schema::Optional, world.reason[:item]
  end
end
