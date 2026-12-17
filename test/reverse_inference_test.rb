# frozen_string_literal: true

require_relative "test_helper"

class ReverseInferenceTest < Minitest::Test
  Cafe = CafeDemo::CafeOntology

  def setup
    @world = Cafe.new_world
    @world.individual(:latte, type: :DairyFree) { |d| d.ingredients = [:x] }
    @world.individual(:x, type: :Ingredient)
    @world.individual(:y, type: :Ingredient) do |m|
      m.made_from = [:x]
      m.close_property!(:made_from)
    end
  end

  def test_an_asserted_universal_excludes_dairy_without_closing_ingredients
    snap = @world.reason
    assert_kind_of Cafe::NonDairyIngredient, snap[:y]
    refute_kind_of Cafe::NonDairyIngredient, snap[:x]
    assert_includes snap.explain_not(:y, :NonDairyIngredient), "推論されました"
    refute_includes snap.explain_not(:y, :NonDairyIngredient), "未確定"
    assert_includes snap.to_mermaid(:y, :NonDairyIngredient), '"inferred"'

    proof = snap.evidence(:x, :Dairy).premises.fetch(0)
    assert_equal :excluded, proof.kind
    assert_equal [:asserted, :value], proof.premises.map(&:kind)
    assert_equal [:DairyFree, :x], proof.premises.map(&:object)
    assert_includes snap.explain(:y, :NonDairyIngredient), proof.to_text.lines.first.strip
    assert_includes snap.explain_not(:x, :Dairy), ":latte の :ingredients"
    assert_includes snap.to_mermaid(:x, :Dairy), "属しません"
    assert_equal @world.to_turtle, snap.to_turtle
    refute_includes snap.closure_to_turtle, ":y a :NonDairyIngredient"
  end

  def test_removing_the_source_or_opening_the_target_retracts_only_new_results
    before = @world.reason
    @world[:latte].retract_type!(:DairyFree)
    after = @world.reason
    refute_kind_of Cafe::NonDairyIngredient, after[:y]
    assert_includes after.explain_not(:y, :NonDairyIngredient), "未確定"
    @world[:latte].assert_type!(:DairyFree)
    @world[:y].open_property!(:made_from)
    open_result = @world.reason
    refute_kind_of Cafe::NonDairyIngredient, open_result[:y]
    assert_includes open_result.explain_not(:y, :NonDairyIngredient), "未閉鎖"
    assert_kind_of Cafe::NonDairyIngredient, before[:y]
    assert_includes before.explain(:y, :NonDairyIngredient), ":latte"
  end

  def test_missing_individual_stays_unknown_and_known_counterexample_is_inconsistent
    @world[:latte].ingredients = [:missing]
    @world[:y].made_from = [:missing]
    snap = @world.reason
    refute_kind_of Cafe::NonDairyIngredient, snap[:y]
    assert_includes snap.explain_not(:y, :NonDairyIngredient), "未登録"
    @world.individual(:missing, type: :Dairy)
    assert_includes @world.to_turtle, ":missing a :Dairy"
    assert_raises(Onto::InconsistencyError) { @world.reason }
  end

  def test_ancestor_exclusion_applies_to_subclasses_and_proves_distinctness
    schema = Onto.define(prefix: "urn:reverse:") do
      concept(:Special) { sub_class_of :Free }
      concept :Free do
        property :items, inverse_of: :in, multiple: true
        property :in
        equivalent_to all_values_from(:items, not_a: :Milk)
      end
      concept :Milk
      concept(:Skim) { sub_class_of :Milk }
      concept(:Pair) { equivalent_to min_cardinality(:items, 2) }
    end
    w = schema.new_world
    w.individual(:pair).items = [:x, :skim]
    w.individual(:x).in = :owner
    w.individual(:owner, type: :Special)
    w.individual(:skim, type: :Skim)
    snap = w.reason
    assert_kind_of schema::Pair, snap[:pair]
    assert snap.different?(:x, :skim)
    assert snap.different?(:skim, :x)
    assert_includes snap.explain(:pair, :Pair), "逆関係"
    assert_includes snap.explain_not(:x, :Skim), ":Special"
    refute_includes snap.closure_to_turtle, "owl:differentFrom"
  end

  def test_closing_empty_and_nonempty_lists_proves_distinctness
    @world.individual(:empty, type: :Ingredient).close_property!(:made_from)
    @world.individual(:drink, type: :Drink).ingredients = [:empty, :y]
    snap = @world.reason
    assert snap.different?(:empty, :y)
    assert_kind_of Cafe::Blend, snap[:drink]
    assert_includes snap.explain(:drink, :Blend), "閉鎖と矛盾"
    @world[:empty].open_property!(:made_from)
    refute @world.reason.different?(:empty, :y)
  end

  def test_group_conflict_does_not_invent_a_specific_different_pair
    @world[:y].made_from = [:b]
    @world.individual(:z).made_from = [:a, :b]
    @world.individual(:b)
    @world.individual(:a)
    @world.assert_different!(:x, :a)
    ids = [:b, :y, :x, :z]
    @world.individual(:drink, type: :Drink).ingredients = ids
    snap = @world.reason
    assert_kind_of Cafe::Blend, snap[:drink]
    ids.combination(2) { |a, b| refute snap.different?(a, b) }
    assert_includes snap.to_mermaid(:drink, :Blend), "すべて同一"
    assert_includes snap.explain(:drink, :Blend), "すべて同一"
    @world.retract_different!(:x, :a)
    refute_kind_of Cafe::Blend, @world.reason[:drink]
  end

  def test_late_type_on_a_grandchild_rechecks_cardinality
    @world.individual(:drink, type: :Drink).ingredients = [:a, :b]
    @world.individual(:a).made_from = [:milk, :cream]
    @world[:a].close_property!(:made_from)
    @world.individual(:b).made_from = [:oat]
    @world.individual(:milk, type: :Dairy)
    @world.individual(:cream, type: :Dairy)
    @world.individual(:oat, type: :Ingredient).close_property!(:made_from)
    snap = @world.reason
    assert_kind_of Cafe::Blend, snap[:drink]
    assert_includes snap.explain(:drink, :Blend), ":oat は :NonDairyIngredient"
    @world[:oat].open_property!(:made_from)
    refute_kind_of Cafe::Blend, @world.reason[:drink]
  end

  def test_universal_and_known_counterexample_prove_distinctness_even_when_open
    @world[:y].open_property!(:made_from)
    @world[:y].assert_type!(:NonDairyIngredient)
    @world.individual(:z).made_from = [:milk]
    @world.individual(:milk, type: :Dairy)
    @world.individual(:drink, type: :Drink).ingredients = [:z, :y]
    snap = @world.reason
    assert snap.different?(:y, :z)
    assert_kind_of Cafe::Blend, snap[:drink]
    assert_includes snap.explain(:drink, :Blend), "全称制約との矛盾"
    @world[:milk].retract_type!(:Dairy)
    refute @world.reason.different?(:z, :y)
  end

  def test_all_listed_values_collapse_only_under_the_group_hypothesis
    @world[:y].made_from = [:b, :x]
    @world.individual(:z).made_from = [:a, :b]
    @world.individual(:a)
    @world.individual(:b)
    @world.assert_different!(:x, :a)
    @world.individual(:drink, type: :Drink).ingredients = [:y, :z, :x, :b]
    snap = @world.reason
    assert_kind_of Cafe::Blend, snap[:drink]
    refute snap.different?(:y, :z)
    @world[:drink].ingredients = [:y, :z, :x]
    refute_kind_of Cafe::Blend, @world.reason[:drink]
  end
end
