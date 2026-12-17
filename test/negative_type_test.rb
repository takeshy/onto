# frozen_string_literal: true

require_relative "test_helper"
require "tmpdir"

class NegativeTypeTest < Minitest::Test
  def setup
    @schema = CafeDemo::CafeOntology
    @w = @schema.new_world
    @w.individual(:latte, type: :Drink) do |drink|
      drink.ingredients = [:x]
      drink.close_property!(:ingredients)
    end
    @w.individual(:x, type: :Ingredient)
    @w.individual(:alias_x)
    @w.assert_same!(:x, :alias_x)
    @w.assert_not_type!(:alias_x, :Dairy)
  end

  def test_aliases_and_retraction_preserve_old_snapshot
    before = @w.reason
    assert_respond_to before[:latte], :allergy_badge
    assert_equal :refuted, before.classify(:x, :Dairy)
    assert_includes before.explain(:latte, :DairyFree), ":alias_x"
    assert_equal :negative_type, before.exclusion_evidence(:alias_x, :Dairy).kind
    @w.retract_not_type!(:alias_x, :Dairy)
    after = @w.reason
    assert_equal :unknown, after.classify(:x, :Dairy)
    refute_respond_to after[:latte], :allergy_badge
    assert_equal [:Dairy], before.diff(after)[:alias_x].removed_negative_types
    assert_respond_to before[:latte], :allergy_badge
    assert_raises(ArgumentError) { @w[:x].assert_not_type!(:Missing) }
  end

  def test_negative_parent_and_positive_subclass_are_inconsistent
    @w[:x].assert_not_type!(:PlantBased)
    snapshot = @w.reason
    assert_equal :refuted, snapshot.classify(:x, :CoffeeBean)
    trial = snapshot.what_if { |w| w[:alias_x].assert_type!(:CoffeeBean) }
    refute trial.success?
    assert_includes trial.conflicts.map(&:kind), :exclusion
    assert_includes trial.conflicts.map(&:to_text).join, "属さないと明示"
    assert_raises(FrozenError) { snapshot.records[:x].negative_types.add(:Drink) }
  end

  def test_round_trip_only_persists_assertions
    before = @w.reason
    turtle = before.facts_to_turtle
    assert_includes turtle, ":alias_x a [ a owl:Class ; owl:complementOf :Dairy ]"
    refute_includes turtle, ":x a [ a owl:Class"
    copy = @schema.world_from_turtle(turtle)
    assert_equal Set[:Dairy], copy[:alias_x].negative_types
    assert_respond_to copy.reason[:latte], :allergy_badge
    Dir.mktmpdir do |dir|
      path = before.save(File.join(dir, "facts.json"))
      assert_equal "onto/world/4", JSON.parse(File.binread(path))["format"]
      assert before.diff(@schema.load_world(path).reason).empty?
    end
    assert @schema.diff(@schema).preview(before).diff.empty?
  end

  def test_explicit_change_even_if_verdict_is_unchanged
    @w[:x].assert_type!(:Plant)
    trial = @w.what_if { |w| w[:x].assert_not_type!(:Dairy) }
    assert_equal [:Dairy], trial.diff[:x].added_negative_types
    assert_empty trial.diff[:x].changed_classifications
    assert_equal :changed, trial.diff[:x].status
  end
end
