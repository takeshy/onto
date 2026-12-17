# frozen_string_literal: true

require_relative "test_helper"

class QueryTest < CafeTest
  def test_queries_return_the_current_projections_for_all_membership_kinds
    initial = @world.reason
    assert_empty initial.instances_of(:DairyFree)
    CafeDemo.close_ingredients(@world)
    snapshot = @world.reason
    assert_same snapshot[:oat_latte], snapshot.instances_of(:Drink).first
    assert_same snapshot[:espresso], snapshot.instances_of(:PlantBased).first
    assert_equal ["oat_latte (¥850)"], snapshot.instances_of(:DairyFree).select { |d| d.price <= 850 }.map(&:label)
    assert_empty initial.instances_of(:DairyFree)
    assert_raises(ArgumentError) { snapshot.instances_of(:Unknown) }
  end

  def test_subjects_matches_ids_objects_and_literals_without_duplicates
    @world[:oat_latte].ingredients = [:pending, :pending, :oat_milk]
    snapshot = @world.reason
    latte = snapshot[:oat_latte]
    assert_equal [latte], snapshot.subjects(:ingredients, :pending)
    assert_equal [latte], snapshot.subjects(:ingredients, snapshot[:oat_milk])
    assert_equal [snapshot[:oat_milk]], snapshot.subjects(:made_from, @world[:oats])
    assert_equal [latte], snapshot.subjects(:price, 850)
    assert_empty snapshot.subjects(:price, 851)
    assert_raises(ArgumentError) { snapshot.subjects(:ingredients, [:pending]) }
    assert_raises(ArgumentError) { snapshot.subjects(:missing, :pending) }
  end
end
