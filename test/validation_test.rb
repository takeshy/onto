# frozen_string_literal: true

require_relative "test_helper"

class ValidationTest < CafeTest
  def test_menu_requirements_are_independent_of_logical_membership
    profile = CafeDemo::MenuProfile
    before = @world.reason
    assert_equal [:closed], profile.validate(before).violations.map(&:rule)
    CafeDemo.close_ingredients(@world)
    assert profile.validate(@world.reason).valid?
    @world[:oat_latte].price = nil
    @world[:oat_latte].ingredients = []
    empty = @world.reason
    report = profile.validate(empty)
    refute report.valid?
    assert_equal %i[price ingredients], report.violations.map(&:property)
    assert_kind_of Cafe::DairyFree, empty[:oat_latte]
    assert_raises(FrozenError) { report.violations.clear }
    assert_raises(FrozenError) { report.violations.first.message.clear }

    @world[:oat_latte].price = 0
    @world[:oat_latte].ingredients = [:cow_milk]
    assert profile.validate(@world.reason).valid?
    assert_equal report, profile.validate(empty)
  end

  def test_reports_all_offending_values_and_keeps_profiles_independent
    @world[:oat_latte].price = -1
    @world[:oat_latte].ingredients = %i[unknown pending unknown]
    snapshot = @world.reason
    draft = Onto.profile(Cafe) { target(:Drink) { required :price } }
    assert draft.validate(snapshot).valid?
    issues = CafeDemo::MenuProfile.validate(snapshot).violations
    assert_equal %i[min_value registered registered closed], issues.map(&:rule)
    assert_equal [-1, :unknown, :pending, nil], issues.map(&:value)
    assert_equal [:oat_latte], issues.map(&:id).uniq
    refute snapshot.records[:oat_latte].closed?(:ingredients)
  end

  def test_inferred_targets_false_and_multiple_integers
    schema = Onto.define(prefix: "https://example.org/profile#") do
      concept :Available do
        property :active, type: :boolean
        property :scores, type: :integer, multiple: true
        property :links
        equivalent_to min_cardinality(:links, 1)
      end
    end
    profile = Onto.profile(schema) do
      target :Available do
        required :active
        min_value :scores, 1
      end
    end
    world = schema.new_world
    record = world.individual(:item, type: [])
    record.active = false
    record.scores = [1, -2, 0]
    assert profile.validate(world.reason).valid?
    record.links = :other
    assert_equal [-2, 0], profile.validate(world.reason).violations.map(&:value)
    assert_raises(ArgumentError) { profile.validate(@world.reason) }
  end

  def test_detects_invalid_rules_at_definition_time
    assert_raises(ArgumentError) { Onto.profile(Cafe) { target(:Unknown) {} } }
    assert_raises(ArgumentError) { Onto.profile(Cafe) { target(:Drink) { required :absent } } }
    assert_raises(ArgumentError) { Onto.profile(Cafe) { target(:Drink) { registered :price } } }
    assert_raises(ArgumentError) { Onto.profile(Cafe) { target(:Drink) { closed :note } } }
    assert_raises(ArgumentError) { Onto.profile(Cafe) { target(:Drink) { min_value :note, 0 } } }
  end
end
