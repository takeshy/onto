# frozen_string_literal: true

require_relative "test_helper"

class SomeValuesFromTest < Minitest::Test
  def setup
    @schema = Onto.define(prefix: "https://example.org/drinks#") do
      concept :ContainsCoffee do
        sub_class_of :Drink
        equivalent_to some_values_from(:ingredients, is_a: :Coffee)

        def coffee_badge = "coffee"
      end

      concept :DairyFree do
        sub_class_of :Drink
        equivalent_to all_values_from(:ingredients, not_a: :Dairy)

        def allergy_badge = "dairy-free"
      end

      concept(:Drink) { property :ingredients }
      concept(:Coffee) { disjoint_with :Dairy }
      concept(:Espresso) { sub_class_of :Coffee }
      concept :Dairy
    end
    @world = @schema.new_world
    @drink = @world.individual(:latte, type: :Drink)
    @world.individual(:espresso, type: :Espresso)
    @world.individual(:milk, type: :Dairy)
  end

  def test_open_property_can_supply_a_witness_but_the_parent_is_required
    @drink.ingredients = [:pending, :espresso]
    @drink.retract_type!(:Drink)
    graph = @world.reason.to_mermaid(:latte, :ContainsCoffee)
    assert_includes graph, "所属: :Coffee"
    assert_includes graph, "親概念 :Drink"
    refute_includes graph, '"inferred"'

    @drink.assert_type!(:Drink)
    snapshot = @world.reason
    assert_kind_of @schema::ContainsCoffee, snapshot[:latte]
    refute_kind_of @schema::DairyFree, snapshot[:latte]
    assert_includes snapshot.explain_not(:latte, :ContainsCoffee), "推論されました"
    assert_includes snapshot.to_mermaid(:latte, :ContainsCoffee), '"inferred"'
    assert_match(/:ContainsCoffee owl:equivalentClass .*owl:intersectionOf \( :Drink .*owl:someValuesFrom :Coffee/, snapshot.to_turtle)
    refute_includes snapshot.closure_to_turtle, ":latte a :ContainsCoffee"
  end

  def test_reprojection_removes_only_the_concept_that_no_longer_holds
    @drink.ingredients = [:espresso]
    @drink.close_property!(:ingredients)
    before = @world.reason[:latte]
    assert_equal %i[ContainsCoffee DairyFree], before.inferred_types.sort
    assert_equal "coffee", before.coffee_badge
    assert_equal "dairy-free", before.allergy_badge

    @drink.ingredients = [:espresso, :milk]
    after = @world.reason[:latte]
    assert_equal [:ContainsCoffee], after.inferred_types
    assert_equal "coffee", after.coffee_badge
    refute_respond_to after, :allergy_badge
    refute_kind_of @schema::DairyFree, after
    assert_equal "dairy-free", before.allergy_badge
    assert_equal [:espresso], before.ingredients.map(&:id)
  end

  def test_unknown_candidates_and_open_properties_are_not_contradictions
    @drink.ingredients = :milk
    snapshot = @world.reason
    message = snapshot.explain_not(:latte, :ContainsCoffee)
    assert_includes message, "既知の値がありません"
    refute_includes message, "反例"

    @drink.assert_type!(:ContainsCoffee)
    assert_kind_of @schema::ContainsCoffee, @world.reason[:latte]
    @drink.ingredients = [:milk, :pending]
    @drink.close_property!(:ingredients)
    assert_kind_of @schema::ContainsCoffee, @world.reason[:latte]
    @world.individual(:pending, type: [])
    assert_kind_of @schema::ContainsCoffee, @world.reason[:latte]
  end

  def test_closed_empty_and_closed_disjoint_values_are_counterexamples
    @drink.close_property!(:ingredients)
    { [] => "空の値集合", :milk => "すべての値が :Coffee と排他的" }.each do |values, reason|
      @drink.ingredients = values
      snapshot = @world.reason
      assert_includes snapshot.explain_not(:latte, :ContainsCoffee), "反例:"
      assert_includes snapshot.to_mermaid(:latte, :ContainsCoffee), reason

      @drink.assert_type!(:ContainsCoffee)
      error = assert_raises(Onto::InconsistencyError) { @world.reason }
      assert_includes error.message, reason
      @drink.retract_type!(:ContainsCoffee)
    end
  end

  def test_witness_can_be_inferred_after_its_dependent_is_checked
    schema = Onto.define(prefix: "https://example.org/chain#") do
      concept :Top do
        property :links
        equivalent_to some_values_from(:links, is_a: :Middle)
      end
      concept(:Middle) { equivalent_to some_values_from(:links, is_a: :Base) }
      concept :Base
    end
    world = schema.new_world
    world.individual(:top, type: []) { |rec| rec.links = :middle }
    world.individual(:middle, type: []) { |rec| rec.links = :base }
    world.individual(:base, type: :Base)

    snapshot = world.reason
    assert_kind_of schema::Middle, snapshot[:middle]
    assert_kind_of schema::Top, snapshot[:top]
  end

  def test_restriction_requires_a_declared_object_property_and_concept
    assert_raises(ArgumentError) do
      Onto.define(prefix: "https://example.org/invalid#") do
        concept :Item do
          property :name, type: :string
          equivalent_to some_values_from(:name, is_a: :Item)
        end
      end
    end
    assert_raises(ArgumentError) do
      Onto.define(prefix: "https://example.org/invalid#") do
        concept :Item do
          property :links
          equivalent_to some_values_from(:links, is_a: :Missing)
        end
      end
    end
  end
end
