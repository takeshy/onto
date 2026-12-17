# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shop"

class FactDiffTest < CafeTest
  def test_inconsistent_inputs_are_compared_without_reasoning
    w = Cafe.new_world
    w.individual(:milk, type: %i[Dairy Plant])
    r = w.individual(:latte, type: :Drink)
    r.ingredients = %i[milk oat milk]
    r.close_property!(:ingredients)
    r.assert_not!(:price, 400)
    copy = w.dup
    copy[:latte].ingredients = %i[oat milk]
    copy[:latte].open_property!(:ingredients)
    copy[:latte].retract_not!(:price, 400)
    copy.assert_not!(:latte, :price, 500)
    copy.assert_not_type!(:milk, :Ingredient)
    copy[:milk].assert_type!(:CoffeeBean)
    assert_raises(Onto::InconsistencyError) { w.reason }
    assert_raises(Onto::InconsistencyError) { copy.reason }
    diff = w.fact_diff(copy)
    assert_equal %i[milk latte], diff.changed_ids
    assert_equal [:CoffeeBean], diff[:milk].added_assertions
    assert_equal [:Ingredient], diff[:milk].added_negative_types
    assert_equal [:ingredients], diff[:latte].opened_properties
    assert_equal [[:price, 400]], diff[:latte].removed_negatives
    assert_equal [[:price, 500]], diff[:latte].added_negatives
    assert_equal [%i[milk oat milk], %i[oat milk]], diff[:latte].changed_properties[:ingredients]
    assert_equal [:CoffeeBean], copy.fact_diff(w)[:milk].removed_assertions
    assert_includes diff.explain, "非所属を明示した型"
    refute_respond_to diff[:milk], :added_types
  end

  def test_missing_property_nil_false_and_empty_list_are_distinct
    w = ShopDemo.world
    copy = w.dup
    copy[:order].pickup = nil
    copy[:order].takeout = false
    copy[:order].items = []
    diff = w.fact_diff(copy)
    assert_equal [Onto::FactDiff::UNSET, nil], diff[:order].changed_properties[:pickup]
    assert_equal [nil, Onto::FactDiff::UNSET], copy.fact_diff(w)[:order].changed_properties[:pickup]
    assert_equal [true, false], diff[:order].changed_properties[:takeout]
    assert_equal [[:coffee], []], diff[:order].changed_properties[:items]
    assert_includes diff.explain, "未設定 → nil"
    assert_equal :unchanged, diff[:coffee].status
    assert_equal :changed, diff[:order].status
    assert_raises(KeyError) { diff[:missing] }
    assert_raises(ArgumentError) { w.fact_diff(Cafe.new_world) }
    assert_raises(ArgumentError) { w.fact_diff(w.reason) }
    assert w.fact_diff(w.dup).empty?
    assert_empty w.fact_diff(w.dup).explain
  end

  def test_pair_declarations_and_registry_without_individuals
    w = Cafe.new_world
    w.assert_same!(:b, :a)
    w.assert_different!(:b, :c)
    w.source(:lab, name: "First")
    copy = Cafe.new_world
    copy.assert_different!(:a, :b)
    copy.assert_same!(:c, :b)
    copy.source(:lab, name: "Second")
    diff = w.fact_diff(copy)
    assert_empty diff.changed_ids
    refute diff.empty?
    assert_equal [:lab], diff.changed_sources
    assert_equal %w[First Second], diff.source_changes[:lab].map { |src| src[:name] }
    assert_equal [%i[a b]], diff.removed_asserted_identity_pairs.to_a
    assert_equal [%i[b c]], diff.added_asserted_identity_pairs.to_a
    assert_equal [%i[b c]], diff.removed_different_pairs.to_a
    assert_equal [%i[a b]], diff.added_different_pairs.to_a
    assert_includes diff.explain, "同一性の明示を撤回"
  end

  def test_only_order_changes_and_record_addition
    w = Cafe.new_world
    w.individual(:a, type: %i[Plant Ingredient])
    w.individual(:b)
    copy = Cafe.new_world
    copy.individual(:b)
    copy.individual(:a, type: %i[Ingredient Plant])
    diff = w.fact_diff(copy)
    assert_equal [%i[a b], %i[b a]], diff.registration_order
    assert_equal [:a], diff.changed_ids
    assert_equal [%i[Plant Ingredient], %i[Ingredient Plant]], diff[:a].assertion_order
    assert_empty diff[:a].added_assertions
    refute diff.empty?
    assert_includes diff.explain, "明示型の順序"
    copy[:a].retract_type!(:Ingredient)
    copy[:a].assert_type!(:Ingredient)
    refute w.same_facts?(copy)
    assert_empty w.fact_diff(copy).changed_ids
    refute w.fact_diff(copy).empty?

    added = w.dup
    added.individual(:c)
    assert_nil w.fact_diff(added).registration_order
    assert_equal :added, w.fact_diff(added)[:c].status
    assert_equal :removed, added.fact_diff(w)[:c].status
  end

  def test_changes_are_frozen_and_independent_of_later_edits
    w = ShopDemo.world
    copy = w.dup
    copy.source(:menu, name: "Menu")
    copy[:order].set!(:code, "A54", source: :menu)
    diff = w.fact_diff(copy)
    w[:order].code = "A34"
    copy.retract_source!(:menu)
    change = diff[:order]
    assert_equal ["A12", "A54"], change.changed_properties[:code]
    assert_equal [nil, [:menu]], change.changed_fact_sources[[:value, :code, "A54"]]
    assert diff.frozen?
    assert change.frozen?
    assert_raises(FrozenError) { diff.changed_ids << :extra }
    assert_raises(FrozenError) { diff.source_changes[:menu].clear }
    assert_raises(FrozenError) { change.changed_properties[:code].last << "x" }
    assert_raises(FrozenError) { change.changed_fact_sources.values.first.last.clear }
    assert_includes diff.explain, "A54"
  end
end
