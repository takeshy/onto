# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/trays"

class RestrictionCardinalityTest < Minitest::Test
  def test_counts_cups_not_ingredients_and_keeps_old_proofs
    w = TraysDemo.new_world
    first = w.reason
    assert_equal :unknown, first.classify(:tray, :CoffeePair)
    assert_equal :unknown, first.classify(:tray, :PlantDuo)
    assert_includes first.explain_not(:tray, :PlantDuo), "未閉鎖"
    refute_includes first.to_mermaid(:tray, :CoffeePair), '"inferred"'

    w.assert_different!(:hot, :iced)
    open = w.reason
    assert_respond_to open[:tray], :pair_offer
    assert_equal :refuted, open.classify(:tray, :Light)
    assert_equal :unknown, open.classify(:tray, :DoubleShotTray)
    [:hot, :iced].each { |cup| w[cup].close_property!(:ingredients) }
    assert_equal :unknown, w.reason.classify(:tray, :PlantDuo)
    w[:tray].close_property!(:cups)
    before = w.reason
    assert_respond_to before[:tray], :plant_offer
    assert_equal :entailed, before.classify(:tray, :DoubleShotTray)
    proof = before.evidence(:tray, :CoffeePair).premises.last
    assert_equal({ count: 2, is_a: [:some_values_from, :ingredients, :Coffee] }, proof.object)
    assert proof.object.frozen?
    assert proof.object[:is_a].frozen?
    assert_equal [:qualified_value, :qualified_value, :different], proof.premises.map(&:kind)
    assert_equal :some_values_from, proof.premises.first.premises.last.kind
    refute_includes proof.to_text, ":hot は :Coffee に属します"
    assert_includes proof.to_text, ":shot1"
    assert_includes before.explain_method(:tray, :plant_offer), "閉鎖"
    diagram = before.to_mermaid(:tray, :DoubleShotTray)
    %w[i_hot i_shot2 別個体].each { |text| assert_includes diagram, text }
    assert_equal 1, diagram.scan('"inferred"').size
    assert_equal w.to_turtle, before.to_turtle
    assert before.diff(TraysDemo::Cafe.world_from_turtle(before.facts_to_turtle).reason).empty?

    w[:iced].ingredients = [:milk]
    after = w.reason
    assert_equal :entailed, after.classify(:tray, :Light)
    [:CoffeePair, :PlantDuo].each do |type|
      assert_equal :refuted, after.classify(:tray, type)
      assert_includes after.explain_not(:tray, type), ":milk"
    end
    assert_equal [:pair_offer, :plant_offer], before.diff(after)[:tray].removed_methods.sort
    assert_respond_to before[:tray], :pair_offer
    refute_respond_to after[:tray], :pair_offer
    assert_equal [:shot1], before[:iced].ingredients.map(&:id)
  end

  def test_unregistered_or_open_inner_value_remains_possible_under_a_closed_outer_list
    world = TraysDemo.new_world
    world[:tray].cups = [:hot, :pending]
    world[:tray].close_property!(:cups)
    world.assert_different!(:hot, :pending)
    snap = world.reason
    assert_equal :unknown, snap.classify(:tray, :CoffeePair)
    assert_equal :unknown, snap.classify(:tray, :Light)
    assert_includes snap.explain_not(:tray, :CoffeePair), "未登録"
    unknown = world.individual(:pending)
    unknown.ingredients = [:milk]
    assert_equal :unknown, world.reason.classify(:tray, :CoffeePair)
    unknown.close_property!(:ingredients)
    assert_equal :refuted, world.reason.classify(:tray, :CoffeePair)
    assert_equal :entailed, world.reason.classify(:tray, :Light)
    unknown.ingredients = [:shot2]
    assert_equal :entailed, world.reason.classify(:tray, :CoffeePair)
  end

  def test_empty_inner_list_satisfies_only_universal_and_does_not_prove_existence
    w = TraysDemo.new_world
    w.assert_different!(:hot, :iced)
    [:hot, :iced].each do |cup|
      w[cup].ingredients = []
      w[cup].close_property!(:ingredients)
    end
    assert_equal :unknown, w.reason.classify(:tray, :PlantDuo)
    w[:tray].close_property!(:cups)
    snap = w.reason
    assert_equal :entailed, snap.classify(:tray, :PlantDuo)
    assert_equal :refuted, snap.classify(:tray, :CoffeePair)
    assert_equal :refuted, snap.classify(:tray, :DoubleShotTray)
    assert_equal :entailed, snap.classify(:tray, :Light)
  end

  def test_closed_candidates_inherit_anonymous_requirements_and_differences
    schema = build do
      concept :Group do
        property :cups
        property :beans, domain: :Cup
        sub_class_of min_cardinality(:cups, 2, is_a: some_values_from(:beans, is_a: :Local))
      end
      concept :Local
      concept :Cup
      concept(:HasLocal) { equivalent_to some_values_from(:beans, is_a: :Local) }
    end
    w = schema.new_world
    g = w.individual(:g, type: :Group)
    g.cups = [:a, :b]
    w.individual(:a)
    w.individual(:b)
    w.individual(:alias)
    w.assert_same!(:b, :alias)
    refute w.reason.instance_of?(:a, :HasLocal)
    g.close_property!(:cups)
    snap = w.reason
    assert snap.different?(:a, :b)
    [:a, :b, :alias].each do |id|
      assert snap.instance_of?(id, :HasLocal)
      assert snap.instance_of?(id, :Cup)
      assert_nil snap.property_value(id, :beans)
      assert_includes snap.explain(id, :HasLocal), ":Group"
      refute_includes snap.records[id].asserted_types, :HasLocal
    end
    w[:a].close_property!(:beans)
    error = assert_raises(Onto::InconsistencyError) { w.reason }
    assert_includes error.conflicts.first.to_text, ":beans"
    assert_includes error.conflicts.first.to_text, ":Group"
    assert snap.instance_of?(:a, :HasLocal)
  end

  def test_forced_all_uses_only_shared_edges_when_candidate_is_unknown
    schema = build do
      concept :Group do
        property :cups
        property :beans
        sub_class_of min_cardinality(:cups, 1, is_a: all_values_from(:beans, is_a: :Local))
      end
      concept :Local
    end
    w = schema.new_world
    group = w.individual(:g, type: :Group)
    group.cups = [:a, :b]
    w.individual(:a).beans = [:shared, :x]
    w.individual(:b).beans = [:shared, :y]
    [:shared, :x, :y].each { |id| w.individual(id) }
    refute w.reason.instance_of?(:shared, :Local)
    group.close_property!(:cups)
    snap = w.reason
    assert snap.instance_of?(:shared, :Local)
    assert_includes snap.explain(:shared, :Local), "全候補"
    refute snap.instance_of?(:x, :Local)
    refute snap.instance_of?(:y, :Local)
    group.cups = [:a]
    assert w.reason.instance_of?(:x, :Local)
  end

  def test_an_upper_bound_merges_only_known_matches_and_retracts
    world = TraysDemo.new_world
    world[:tray].assert_type!(:Light)
    world[:tray].cups = [:hot, :iced, :unknown]
    world.individual(:unknown)
    snap = world.reason
    assert snap.same_as?(:hot, :iced)
    refute snap.same_as?(:hot, :unknown)
    proof = snap.identity_evidence(:hot, :iced)
    assert_includes proof.to_text, ":ingredients"
    assert_includes proof.to_text, ":Light"
    world.assert_different!(:hot, :iced)
    error = assert_raises(Onto::InconsistencyError) { world.reason }
    assert_equal :identity, error.conflicts.first.kind
    assert_includes error.conflicts.first.to_mermaid, ":shot1"
    world[:tray].retract_type!(:Light)
    refute world.reason.same_as?(:hot, :iced)
    assert snap.same_as?(:hot, :iced)
  end

  def test_saturation_denies_a_nested_some_only_after_distinctness
    w = TraysDemo.new_world
    w[:tray].assert_type!(:Light)
    w[:iced].ingredients = [:pending]
    w.individual(:pending)
    assert_equal :unknown, w.reason.classify(:pending, :Coffee)
    w.assert_different!(:hot, :iced)
    snap = w.reason
    assert_equal :refuted, snap.classify(:pending, :Coffee)
    assert_includes snap.explain_not(:pending, :Coffee), ":Light"
    assert_includes snap.explain_not(:pending, :Coffee), "別個体"
    w.retract_different!(:hot, :iced)
    assert_equal :unknown, w.reason.classify(:pending, :Coffee)
  end

  def test_denied_all_needs_a_counterexample_and_a_closed_singleton_identifies_it
    schema = build do
      concept :Group do
        property :cups
        property :beans
        sub_class_of max_cardinality(:cups, 0, is_a: all_values_from(:beans, not_a: :Local))
      end
      concept(:LocalCup) { equivalent_to some_values_from(:beans, is_a: :Local) }
      concept(:NoLocal) { equivalent_to all_values_from(:beans, not_a: :Local) }
      concept :Local
    end
    w = schema.new_world
    w.individual(:g, type: :Group).cups = [:a]
    a = w.individual(:a)
    w.individual(:alias)
    w.assert_same!(:a, :alias)
    snap = w.reason
    assert_equal :refuted, snap.classify(:a, :NoLocal)
    assert_equal :entailed, snap.classify(:alias, :LocalCup)
    assert_nil snap.property_value(:a, :beans)
    a.beans = [:x]
    w.individual(:x)
    refute w.reason.instance_of?(:x, :Local)
    a.close_property!(:beans)
    assert w.reason.instance_of?(:x, :Local)
    a.beans = []
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_negative_exact_count_does_not_choose_an_unsupported_direction
    schema = build do
      concept :Group do
        property :cups
        property :beans
        sub_class_of max_cardinality(:cups, 0, is_a: exact_cardinality(:beans, 1))
      end
      concept(:One) { equivalent_to exact_cardinality(:beans, 1) }
      concept(:None) { equivalent_to max_cardinality(:beans, 0) }
      concept(:Two) { equivalent_to min_cardinality(:beans, 2) }
      concept(:Single) { sub_class_of max_cardinality(:beans, 1) }
    end
    w = schema.new_world
    w.individual(:g, type: :Group).cups = [:x]
    cup = w.individual(:x)
    snap = w.reason
    assert_equal :refuted, snap.classify(:x, :One)
    [:Two, :None].each { |type| assert_equal :unknown, snap.classify(:x, type) }
    cup.beans = [:bean]
    assert_equal :entailed, w.reason.classify(:x, :Two)
    cup.beans = []
    cup.assert_type!(:Single)
    assert_equal :entailed, w.reason.classify(:x, :None)
    cup.beans = [:bean]
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_denied_qualified_bounds_reverse_without_creating_witnesses
    schema = build do
      concept :Group do
        property :cups
        property :beans
        sub_class_of max_cardinality(:cups, 0, is_a: min_cardinality(:beans, 3, is_a: :Local))
        sub_class_of max_cardinality(:cups, 0, is_a: max_cardinality(:beans, 1, is_a: :Local))
      end
      concept :Local
      concept(:Pair) { equivalent_to exact_cardinality(:beans, 2, is_a: :Local) }
    end
    w = schema.new_world
    w.individual(:g, type: :Group).cups = [:x]
    w.individual(:x)
    snap = w.reason
    assert_equal :entailed, snap.classify(:x, :Pair)
    assert_nil snap.property_value(:x, :beans)
    assert_includes snap.explain(:x, :Pair), ":Group"
    assert_includes snap.explain(:x, :Pair), ":Local"
    refute_includes snap.to_turtle, ":x a :Pair"
  end

  def test_nested_universal_counterexample_uses_the_only_possible_value
    schema = build do
      concept :Group do
        property :cups
        property :ingredients
        property :beans
        sub_class_of max_cardinality(:cups, 0, is_a: all_values_from(:ingredients,
          is_a: some_values_from(:beans, is_a: :Local)))
      end
      concept :Local
      concept(:HasLocal) { equivalent_to some_values_from(:beans, is_a: :Local) }
    end
    w = schema.new_world
    w.individual(:g, type: :Group).cups = [:cup]
    w.individual(:cup).ingredients = [:i]
    w.individual(:i).beans = [:bean]
    w.individual(:bean)
    assert_equal :unknown, w.reason.classify(:i, :HasLocal)
    w[:cup].close_property!(:ingredients)
    snap = w.reason
    assert_equal :refuted, snap.classify(:i, :HasLocal)
    assert_equal :refuted, snap.classify(:bean, :Local)
    assert_includes snap.explain_not(:bean, :Local), ":Group"
    w[:bean].assert_type!(:Local)
    error = assert_raises(Onto::InconsistencyError) { w.reason }
    assert_includes error.conflicts.first.to_mermaid, ":Local"
  end

  def test_closed_super_property_filters_candidates_after_late_inference
    schema = build do
      concept :Group do
        property :selected, sub_property_of: :cups
        property :cups
        property :beans
        property :code, type: :integer
        equivalent_to max_cardinality(:selected, 0, is_a: some_values_from(:beans, is_a: :Local))
      end
      concept(:Remote) { equivalent_to has_value(:code, 1); disjoint_with :Local }
      concept :Local
    end
    w = schema.new_world
    group = w.individual(:g)
    group.cups = [:c]
    group.close_property!(:cups)
    cup = w.individual(:c)
    cup.beans = [:b]
    cup.close_property!(:beans)
    w.individual(:b).code = 1
    snap = w.reason
    assert snap.instance_of?(:g, :Group)
    assert_includes snap.explain(:g, :Group), ":code"
    w[:b].code = 0
    assert_equal :unknown, w.reason.classify(:g, :Group)
  end

  def test_counting_nested_cardinality_imposes_the_inner_count_and_detects_collapse
    schema = build do
      concept :Group do
        property :cups
        property :beans
        sub_class_of exact_cardinality(:cups, 1, is_a: min_cardinality(:beans, 2, is_a: :Local))
      end
      concept(:Pair) { equivalent_to min_cardinality(:beans, 2, is_a: :Local) }
      concept :Local
    end
    w = schema.new_world
    group = w.individual(:g, type: :Group)
    group.cups = [:a]
    group.close_property!(:cups)
    cup = w.individual(:a)
    cup.beans = [:x, :y]
    cup.close_property!(:beans)
    [:x, :y].each { |id| w.individual(id) }
    snap = w.reason
    assert snap.instance_of?(:a, :Pair)
    assert snap.different?(:x, :y)
    assert snap.instance_of?(:y, :Local)
    assert_includes snap.explain(:y, :Local), ":Group"
    w.assert_same!(:x, :y)
    error = assert_raises(Onto::InconsistencyError) { w.reason }
    assert_includes error.conflicts.first.to_text, ":Group"
    assert_includes error.conflicts.first.to_text, "閉鎖"
  end

  def test_late_leaf_behind_two_counts_reaches_outer_order_in_either_direction
    schema = build do
      concept :Order do
        property :sets
        property :cups
        property :beans
        property :code, type: :integer
        equivalent_to min_cardinality(:sets, 1, is_a: min_cardinality(:cups, 1,
          is_a: some_values_from(:beans, is_a: intersection_of(:Local, :Fresh))))
      end
      concept(:Local) { equivalent_to has_value(:code, 1) }
      concept :Fresh
    end
    [[:o, :s, :c, :b], [:b, :c, :s, :o]].each do |ids|
      w = schema.new_world
      ids.each { |id| w.individual(id) }
      w[:o].sets = [:s]
      w[:s].cups = [:c]
      w[:c].beans = [:b]
      w[:b].assert_type!(:Fresh)
      w[:b].code = 1
      snap = w.reason
      assert_equal :entailed, snap.classify(:o, :Order)
      assert_includes snap.explain(:o, :Order), ":code"
      assert_includes snap.to_mermaid(:o, :Order), ":beans"
      w[:b].code = 0
      assert_equal :unknown, w.reason.classify(:o, :Order)
    end
  end

  def test_anonymous_exact_witnesses_keep_the_outer_lower_bound
    schema = build do
      concept :Group do
        property :cups
        property :beans
        sub_class_of min_cardinality(:cups, 2, is_a: min_cardinality(:beans, 2))
      end
      concept(:Limited) { sub_class_of all_values_from(:cups, is_a: max_cardinality(:beans, 2)) }
      concept(:Duo) { equivalent_to min_cardinality(:cups, 2, is_a: exact_cardinality(:beans, 2)) }
      concept(:Trio) { equivalent_to min_cardinality(:cups, 3, is_a: exact_cardinality(:beans, 2)) }
    end
    w = schema.new_world
    group = w.individual(:g, type: :Group)
    assert_equal :unknown, w.reason.classify(:g, :Duo)
    group.assert_type!(:Limited)
    snap = w.reason
    assert_equal :entailed, snap.classify(:g, :Duo)
    assert_equal :unknown, snap.classify(:g, :Trio)
    assert_nil snap.property_value(:g, :cups)
    assert_equal [:Group, :Limited], snap.evidence(:g, :Duo).premises.first.premises.map(&:object)
  end

  def test_validation_turtle_and_recursive_schema_diff
    make = lambda do |outer, inner, name|
      build do
        concept :Group do
          property :cups
          property :beans
          property :price, type: :integer
          equivalent_to public_send(outer, :cups, 2, is_a: public_send(inner, name, is_a: :Local))
        end
        concept :Local
      end
    end
    { min_cardinality: "minQualifiedCardinality", max_cardinality: "maxQualifiedCardinality",
      exact_cardinality: "qualifiedCardinality" }.each do |method, predicate|
      schema = make.call(method, :some_values_from, :beans)
      assert_includes schema.to_turtle, %(owl:#{predicate} "2"^^xsd:nonNegativeInteger ; owl:onClass [ a owl:Restriction ; owl:onProperty :beans ; owl:someValuesFrom :Local ])
      assert schema.diff(make.call(method, :some_values_from, :beans)).empty?
      assert_equal [:reasoning], schema.diff(make.call(method, :all_values_from, :beans)).changes.map(&:impact)
      [:price, :missing].each { |prop| assert_raises(ArgumentError) { make.call(method, :some_values_from, prop) } }
    end
    assert_includes TraysDemo::Cafe.to_turtle, "owl:onClass [ a owl:Restriction ; owl:onProperty :ingredients ; owl:qualifiedCardinality"
  end

  private

  def build(&block)
    Onto.define(prefix: "https://example.org/cups#", &block)
  end
end
