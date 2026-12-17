# frozen_string_literal: true

require_relative "test_helper"

class ShaclTest < CafeTest
  def test_menu_profile_exports_all_four_rules_as_a_separate_graph
    shapes = CafeDemo::MenuProfile.to_shacl
    assert_includes shapes, "@prefix : <http://example.org/cafe#> ."
    assert_includes shapes, "sh:targetClass :Drink"
    assert_includes shapes, "sh:path :price ; sh:minCount 1"
    assert_includes shapes, "sh:path :price ; sh:minInclusive 0"
    assert_includes shapes, "sh:path :ingredients ; sh:class owl:NamedIndividual"
    assert_includes shapes, "sh:path rdf:type"
    assert_includes shapes, "sh:qualifiedMinCount 1"
    assert_includes shapes, "sh:path owl:onProperty ; sh:hasValue :ingredients"
    assert_includes shapes, "sh:path owl:allValuesFrom"
    assert_includes shapes, "sh:in ( owl:Nothing )"
    assert_includes shapes, "sh:path owl:oneOf"
    refute_includes shapes, "sh:closed"
    refute_includes @world.reason.to_turtle, "sh:NodeShape"
  end

  def test_snapshot_targets_include_derivations_and_respect_reprojection
    profile = Onto.profile(Cafe) { target(:DairyFree) { min_value :price, 900 } }
    initial = @world.reason
    CafeDemo.close_ingredients(@world)
    snapshot = @world.reason
    shapes = profile.to_shacl(snapshot: snapshot)
    assert_includes shapes, "sh:targetNode :oat_latte"
    assert_includes shapes, "sh:minInclusive 900"
    refute_includes shapes, "sh:targetClass"
    refute_includes snapshot.to_turtle, ":oat_latte a :DairyFree ."
    refute profile.validate(snapshot).valid?
    assert profile.validate(initial).valid?
    refute_includes profile.to_shacl(snapshot: initial), "sh:targetNode"
    other = Onto.define(prefix: "http://example.org/cafe#") {}
    assert_raises(ArgumentError) { profile.to_shacl(snapshot: other.new_world.reason) }
  end

  def test_multiple_targets_and_repeated_rules
    profile = Onto.profile(Cafe) do
      target(:Drink) { required :price }
      target(:Ingredient) { registered :made_from }
      target(:Drink) { required :price }
    end
    shapes = profile.to_shacl
    assert_equal 2, shapes.scan("a sh:NodeShape").size
    assert_equal 1, shapes.scan("sh:path :price").size
    assert_includes shapes, "sh:targetClass :Ingredient"
    assert_includes profile.to_shacl(snapshot: @world.reason), "sh:targetNode :espresso"
  end
end
