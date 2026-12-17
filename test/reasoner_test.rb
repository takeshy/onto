# frozen_string_literal: true

require_relative "test_helper"

class ReasonerTest < CafeTest
  def test_fixed_point_includes_later_ingredients_and_inherited_disjointness
    CafeDemo.close_ingredients(@world)
    snap = @world.reason

    assert snap.disjoint_from?(:espresso, :Dairy)
    assert_kind_of Cafe::NonDairyIngredient, snap[:oat_milk]
    assert_kind_of Cafe::DairyFree, snap[:oat_latte]
    assert_equal [:Drink], snap[:oat_latte].asserted_types
    assert_equal %i[Blend ContainsCoffee DairyFree], snap[:oat_latte].inferred_types.sort
    assert_equal "🌿 乳製品不使用", snap[:oat_latte].allergy_badge
  end

  def test_coffee_and_blend_have_independent_evidence_before_closure
    initial = @world.reason
    latte = initial[:oat_latte]
    assert_equal %i[Blend ContainsCoffee], latte.inferred_types.sort
    assert_equal "コーヒー入り", latte.coffee_badge
    assert_equal "材料2種以上", latte.blend_badge
    refute_respond_to latte, :allergy_badge

    @world.retract_different!(:espresso, :oat_milk)
    pending = @world.reason
    assert_equal [:ContainsCoffee], pending[:oat_latte].inferred_types
    refute_respond_to pending[:oat_latte], :blend_badge
    assert_includes pending.explain_not(:oat_latte, :Blend), "未確定"
    assert_equal "材料2種以上", latte.blend_badge
  end

  def test_closure_and_evidence_are_independently_required
    latte = @world[:oat_latte]
    latte.ingredients = [:pending]
    assert_includes @world.reason.explain_not(:oat_latte, :DairyFree), "未閉鎖"
    latte.close_property!(:ingredients)
    assert_includes @world.reason.explain_not(:oat_latte, :DairyFree), "未登録"

    ingredient = @world.individual(:pending, type: :Ingredient)
    assert_includes @world.reason.explain_not(:oat_latte, :DairyFree), "排他性が未確定"
    ingredient.assert_type!(:Plant)
    assert @world.reason.instance_of?(:oat_latte, :DairyFree)
    latte.open_property!(:ingredients)
    refute @world.reason.instance_of?(:oat_latte, :DairyFree)
  end

  def test_empty_list_does_not_supply_a_missing_parent
    sample = @world.individual(:sample, type: :Ingredient)
    sample.ingredients = []
    sample.close_property!(:ingredients)
    before = @world.reason
    refute before.instance_of?(:sample, :Drink)
    refute before.instance_of?(:sample, :DairyFree)
    assert_includes before.explain_not(:sample, :DairyFree), "親概念 :Drink"
    graph = before.to_mermaid(:sample, :DairyFree)
    assert_includes graph, "親概念 :Drink"
    refute_includes graph, "inferred"

    sample.assert_type!(:Drink)
    after = @world.reason
    assert_kind_of Cafe::DairyFree, after[:sample]
    assert_includes after.to_mermaid(:sample, :DairyFree), "inferred"
  end

  def test_all_parents_and_all_axioms_are_required
    schema = Onto.define(prefix: "https://example.org/both#") do
      concept :Qualifies do
        sub_class_of :First
        sub_class_of :Second
        equivalent_to all_values_from(:p, not_a: :Forbidden)
        equivalent_to all_values_from(:q, not_a: :Forbidden)
      end
      concept :First do
        property :p
        property :q
      end
      concept :Second
      concept :Forbidden
    end
    world = schema.new_world
    x = world.individual(:x, type: :First)
    x.close_property!(:p)
    missing = world.reason.explain_not(:x, :Qualifies)
    assert_includes missing, ":Second"
    assert_includes missing, ":q"
    x.assert_type!(:Second)
    refute_includes world.reason.to_mermaid(:x, :Qualifies), "inferred"
    x.close_property!(:q)
    assert_kind_of schema::Qualifies, world.reason[:x]
    assert_equal 1, world.reason.to_mermaid(:x, :Qualifies).scan("inferred").length
    x.retract_type!(:Second)
    refute world.reason.instance_of?(:x, :Qualifies)
  end

  def test_inherited_disjoint_types_are_inconsistent
    @world[:espresso].assert_type!(:Dairy)
    error = assert_raises(Onto::InconsistencyError) { @world.reason }
    assert_includes error.message, ":espresso"
    assert_includes error.message, ":PlantBased"
  end

  def test_newly_inferred_disjoint_type_prevents_a_snapshot
    @world[:cow_milk].close_property!(:made_from)
    error = assert_raises(Onto::InconsistencyError) { @world.reason }
    assert_includes error.message, ":NonDairyIngredient"
    @world[:cow_milk].open_property!(:made_from)
    refute @world.reason.instance_of?(:cow_milk, :NonDairyIngredient)
  end

  def test_asserted_definition_allows_unknowns_but_rejects_a_known_counterexample
    latte = @world[:oat_latte]
    latte.assert_type!(:DairyFree)
    assert_kind_of Cafe::DairyFree, @world.reason[:oat_latte]
    latte.ingredients = [:cow_milk]
    error = assert_raises(Onto::InconsistencyError) { @world.reason }
    assert_includes error.message, ":cow_milk"
  end
end
