# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/bundles"

class NestedCardinalityTest < Minitest::Test
  Cafe = BundlesDemo::Cafe

  def test_counts_need_distinctness_for_minimum_and_an_upper_bound_for_exact
    w = BundlesDemo.new_world
    initial = w.reason
    refute_respond_to initial[:order], :group_offer
    assert_includes initial.explain_not(:order, :GroupOrder), "未確定"
    refute_includes initial.to_mermaid(:order, :GroupOrder), '"inferred"'
    w.assert_different!(:tea, :coffee)
    open = w.reason
    assert_respond_to open[:order], :group_offer
    refute_respond_to open[:order], :pair_offer
    assert_includes open.explain_not(:order, :PairOrder), "上限の根拠"
    w[:combo].close_property!(:contents)
    pair = w.reason
    assert_equal "飲み物がちょうど2杯のセットあり", pair[:order].pair_offer
    refute_respond_to pair[:order], :small_menu
    w[:order].close_property!(:sets)
    before = w.reason
    assert_respond_to before[:order], :small_menu
    proof = before.evidence(:order, :PairOrder).premises.last
    assert_equal [:exact_cardinality, :contents, 2, :Drink], proof.object
    assert proof.object.frozen?
    %w[:tea :coffee :cake 別個体 閉鎖].each { |term| assert_includes proof.to_text, term }
    assert_includes proof.to_mermaid, ":contents"
    diagram = before.to_mermaid(:order, :PairOrder)
    assert_includes diagram, "別個体"
    assert_equal 1, diagram.scan('"inferred"').size
    refute_includes diagram, "#<"
    w.retract_different!(:tea, :coffee)
    refute_respond_to w.reason[:order], :pair_offer
    w.assert_same!(:tea, :coffee)
    after = w.reason
    assert_includes after.explain_not(:order, :PairOrder), "反例"
    assert_includes after.explain_not(:order, :PairOrder), "最大 1 個"
    assert_equal [:group_offer, :pair_offer], before.diff(after)[:order].removed_methods.sort
    assert_respond_to after[:order], :small_menu
    assert before.different?(:tea, :coffee)
    assert_same before[:tea], before[:order].sets.first.contents.first
    assert_respond_to before[:order], :pair_offer
  end

  def test_a_unique_possible_set_imposes_both_bounds_without_writing_facts
    w = Cafe.new_world
    order = w.individual(:order, type: :PairOrder)
    order.sets = [:a, :b]
    [:a, :b].each do |id|
      w.individual(id)
      w[id].close_property!(:contents)
    end
    w[:a].contents = [:x, :y]
    w[:b].contents = [:z]
    [:x, :y, :z].each { |id| w.individual(id) }
    refute_kind_of Cafe::Drink, w.reason[:x]
    order.close_property!(:sets)
    snap = w.reason
    [:x, :y].each { |id| assert_kind_of Cafe::Drink, snap[id] }
    refute_kind_of Cafe::Drink, snap[:z]
    assert snap.different?(:x, :y)
    assert_kind_of Cafe::SmallOrder, snap[:order]
    assert_kind_of Cafe::GroupOrder, snap[:order]
    assert_includes snap.explain(:x, :Drink), ":PairOrder"
    assert_includes snap.explain(:x, :Drink), ":b"
    assert_includes snap.difference_evidence(:x, :y).to_text, ":contents"
    assert_equal w.to_turtle, snap.to_turtle
    assert snap.diff(Cafe.world_from_turtle(snap.facts_to_turtle).reason).empty?
    assert snap.sparql("ASK { :x a :Drink }")
    refute snap.sparql("ASK { :x a :Drink }", inferred: false)
    w.assert_same!(:x, :y)
    assert_raises(Onto::InconsistencyError) { w.reason }
    order.open_property!(:sets)
    refute_kind_of Cafe::Drink, w.reason[:x]
    assert_kind_of Cafe::Drink, snap[:x]
  end

  def test_no_anonymous_value_is_created_and_aliases_share_bounds
    w = Cafe.new_world
    order = w.individual(:order, type: :PairOrder)
    assert_kind_of Cafe::GroupOrder, w.reason[:order]
    assert_equal [:order], w.reason.individuals.keys
    order.sets = [:a, :b]
    order.close_property!(:sets)
    w.individual(:a)
    w.individual(:b)
    w.individual(:other, type: :Order).sets = [:b]
    refute_kind_of Cafe::GroupOrder, w.reason[:other]
    w.assert_same!(:a, :b)
    snap = w.reason
    assert_kind_of Cafe::PairOrder, snap[:other]
    assert_kind_of Cafe::GroupOrder, snap[:other]
    assert_includes snap.explain(:other, :PairOrder), "同一"
    assert_equal 4, snap.individuals.size
    [:a, :b].each do |id|
      assert_kind_of Cafe::Bundle, snap[id]
      assert_nil snap[id].contents
    end
    w.retract_same!(:a, :b)
    refute_kind_of Cafe::Bundle, w.reason[:a]
    refute_kind_of Cafe::PairOrder, w.reason[:other]
  end

  def test_upper_bound_applies_to_each_set_without_implying_values
    w = Cafe.new_world
    w.individual(:order, type: :SmallOrder).sets = [:a, :empty]
    w.individual(:empty)
    w.individual(:a).contents = [:x, :y, :z]
    w.individual(:x, type: :Drink)
    w.individual(:y, type: :Drink)
    w.individual(:z)
    w.assert_different!(:x, :y)
    w.assert_different!(:x, :z)
    w.assert_different!(:y, :z)
    snap = w.reason
    refute_kind_of Cafe::Bundle, snap[:empty]
    assert snap.disjoint_from?(:z, :Drink)
    assert_includes snap.exclusion_proof(:z, :Drink).to_text, "SmallOrder"
    assert_kind_of Cafe::PairOrder, snap[:order]
    w[:z].assert_type!(:Drink)
    assert_raises(Onto::InconsistencyError) { w.reason }
    w[:order].retract_type!(:SmallOrder)
    w[:order].assert_type!(:Order)
    failure = w.reason.explain_not(:order, :SmallOrder)
    assert_includes failure, "反例"
    assert_includes failure, "上限 2 個"
    w[:order].sets = []
    w[:order].close_property!(:sets)
    assert_kind_of Cafe::SmallOrder, w.reason[:order]
    refute_kind_of Cafe::PairOrder, w.reason[:order]
  end

  def test_closed_candidates_can_prove_exact_without_identifying_the_set
    w = Cafe.new_world
    order = w.individual(:order, type: :GroupOrder)
    order.sets = [:second, :first]
    order.close_property!(:sets)
    { first: [:y, :z], second: [:x, :y, :z] }.each do |id, contents|
      w.individual(id) do |record|
        record.contents = contents
        record.close_property!(:contents)
      end
    end
    w.individual(:x)
    w.individual(:y, type: :Drink)
    w.individual(:z, type: :Drink)
    w.assert_different!(:x, :z)
    snap = w.reason
    assert_kind_of Cafe::PairOrder, snap[:order]
    refute_kind_of Cafe::Drink, snap[:x]
    refute snap.different?(:y, :z)
    assert_includes snap.explain(:order, :PairOrder), "高々 1 個"
    assert_includes snap.to_mermaid(:order, :PairOrder), "増分"
    w[:second].contents = [:x, :y, :z, :extra]
    w.individual(:extra)
    refute_kind_of Cafe::PairOrder, w.reason[:order]
    w[:second].contents = [:x, :y, :z]
    w[:second].open_property!(:contents)
    refute_kind_of Cafe::PairOrder, w.reason[:order]
    w[:second].close_property!(:contents)
    order.open_property!(:sets)
    refute_kind_of Cafe::PairOrder, w.reason[:order]
    order.assert_type!(:SmallOrder)
    assert_kind_of Cafe::PairOrder, w.reason[:order]
  end

  def test_one_merges_only_matching_values_and_retraction_restores_identity
    schema = Onto.define(prefix: "urn:single:") do
      concept :Single do
        property :sets, multiple: true
        property :items, multiple: true
        sub_class_of all_values_from(:sets, is_a: max_cardinality(:items, 1, is_a: union_of(:A, :B)))
      end
      concept(:OnlyOne) { equivalent_to exact_cardinality(:items, 1, is_a: union_of(:B, :A)) }
      concept :A
      concept :B
    end
    w = schema.new_world
    w.individual(:order, type: :Single).sets = [:set]
    w.individual(:set).items = [:x, :y, :z]
    w.individual(:x, type: :A)
    w.individual(:y, type: :B)
    w.individual(:z)
    snap = w.reason
    assert snap.same_as?(:x, :y)
    refute snap.same_as?(:x, :z)
    assert_kind_of schema::OnlyOne, snap[:set]
    assert_includes snap.identity_evidence(:x, :y).to_text, ":Single"
    refute_includes snap.to_mermaid(:set, :OnlyOne), "#<"
    w.assert_different!(:x, :y)
    assert_raises(Onto::InconsistencyError) { w.reason }
    w[:order].retract_type!(:Single)
    refute w.reason.same_as?(:x, :y)
    assert snap.same_as?(:x, :y)
  end

  def test_unqualified_lower_bound_implies_domain_and_distinctness_but_zero_does_not
    schema = Onto.define(prefix: "urn:count:") do
      concept(:Box) { property :items, multiple: true, domain: :Box }
      concept :Order do
        property :sets, multiple: true
        sub_class_of all_values_from(:sets, is_a: min_cardinality(:items, 2))
      end
      concept(:Pair) { equivalent_to exact_cardinality(:items, 2) }
      concept(:Minimum) { sub_class_of min_cardinality(:items, 1) }
      concept(:Empty) { sub_class_of exact_cardinality(:items, 0) }
      concept(:Blank) { equivalent_to some_values_from(:sets, is_a: exact_cardinality(:items, 0)) }
    end
    w = schema.new_world
    w.individual(:order, type: :Order).sets = [:set]
    w.individual(:set)
    w.individual(:m, type: :Minimum)
    w.individual(:empty, type: :Empty)
    w.individual(:other).sets = [:empty]
    open = w.reason
    assert_kind_of schema::Box, open[:set]
    assert_kind_of schema::Box, open[:m]
    refute_kind_of schema::Box, open[:empty]
    assert_kind_of schema::Blank, open[:other]
    assert_nil open[:set].items
    refute_kind_of schema::Pair, open[:set]
    w[:set].items = [:x, :y]
    w[:set].close_property!(:items)
    snap = w.reason
    assert snap.different?(:x, :y)
    assert_kind_of schema::Pair, snap[:set]
    w[:set].items = [:x, :x]
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_unidentified_witness_inherits_only_compatible_bounds
    schema = Onto.define(prefix: "urn:scope:") do
      concept :Package do
        property :sets
        property :items, multiple: true
        property :main, multiple: true, sub_property_of: :items
        sub_class_of some_values_from(:sets, is_a: exact_cardinality(:items, 2, is_a: :Drink))
      end
      concept(:HasDrink) { equivalent_to some_values_from(:sets, is_a: some_values_from(:items, is_a: :Drink)) }
      concept(:AtMost) { equivalent_to some_values_from(:sets, is_a: max_cardinality(:main, 2, is_a: :Coffee)) }
      concept(:AtLeast) { equivalent_to some_values_from(:sets, is_a: min_cardinality(:main, 2, is_a: :Coffee)) }
      concept(:Total) { equivalent_to some_values_from(:sets, is_a: min_cardinality(:items, 2)) }
      concept(:Limited) { equivalent_to some_values_from(:sets, is_a: max_cardinality(:items, 2)) }
      concept(:Forbidden) { sub_class_of all_values_from(:sets, is_a: max_cardinality(:items, 1)) }
      concept(:Coffee) { sub_class_of :Drink }
      concept :Drink
    end
    w = schema.new_world
    w.individual(:order, type: :Package)
    snap = w.reason
    assert_kind_of schema::HasDrink, snap[:order]
    assert_kind_of schema::AtMost, snap[:order]
    assert_kind_of schema::Total, snap[:order]
    refute_kind_of schema::AtLeast, snap[:order]
    refute_kind_of schema::Limited, snap[:order]
    assert_nil snap[:order].sets
    w[:order].assert_type!(:Forbidden)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_a_circular_disjointness_argument_does_not_prove_its_own_premise
    schema = Onto.define(prefix: "urn:cycle:") do
      concept :Box do
        property :links, multiple: true
        property :items, multiple: true
        sub_class_of all_values_from(:links, is_a: max_cardinality(:items, 1))
      end
      concept(:Large) { equivalent_to min_cardinality(:items, 2) }
    end
    w = schema.new_world
    w.individual(:x, type: :Box)
    w.individual(:y).links = [:v]
    w.individual(:v).items = [:x, :y]
    snap = w.reason
    refute snap.different?(:x, :y)
    refute_kind_of schema::Large, snap[:v]
    w.assert_different!(:x, :y)
    assert_kind_of schema::Large, w.reason[:v]
    refute snap.different?(:x, :y)
  end

  def test_late_leaf_types_and_differences_reach_a_mixed_path
    schema = Onto.define(prefix: "urn:late:") do
      concept :Matched do
        property :sets
        property :boxes
        property :items, multiple: true
        property :source
        property :flag, type: :integer
        equivalent_to some_values_from(:sets, is_a: all_values_from(:boxes, is_a:
          min_cardinality(:items, 2, is_a: complement_of(:Snack))))
      end
      concept(:CaffeineFree) { sub_class_of all_values_from(:source, not_a: :Coffee) }
      concept(:Coffee) { equivalent_to has_value(:flag, 1) }
      concept(:Drink) { disjoint_with :Snack }
      concept :Snack
    end
    [[:order, :set, :box, :a, :b, :bean], [:bean, :b, :a, :box, :set, :order]].each do |ids|
      w = schema.new_world
      ids.each { |id| w.individual(id) }
      w[:order].sets = :set
      w[:set].boxes = :box
      w[:set].close_property!(:boxes)
      w[:box].items = [:a, :b]
      w[:a].assert_type!(:Drink)
      w[:a].assert_type!(:CaffeineFree)
      w[:b].assert_type!(:Drink)
      w[:b].source = :bean
      w[:bean].flag = 1
      snap = w.reason
      assert_kind_of schema::Matched, snap[:order]
      assert_includes snap.explain(:order, :Matched), ":bean"
      assert_includes snap.to_mermaid(:order, :Matched), "別個体"
      w[:bean].flag = 0
      refute_kind_of schema::Matched, w.reason[:order]
    end
  end

  def test_validation_structural_keys_and_turtle
    build = lambda do |kind, prop, count, target|
      Onto.define(prefix: "urn:definition:") do
        concept :Order do
          property :sets
          property :items, multiple: true
          property :price, type: :integer
          equivalent_to some_values_from(:sets, is_a: public_send(kind, prop, count, is_a: target))
        end
        concept :Drink
      end
    end
    base = build.call(:exact_cardinality, :items, 2, :Drink)
    assert base.diff(build.call(:exact_cardinality, :items, 2, :Drink)).empty?
    assert_includes base.to_turtle, 'owl:someValuesFrom [ a owl:Restriction ; owl:onProperty :items ; owl:qualifiedCardinality "2"^^xsd:nonNegativeInteger ; owl:onClass :Drink ]'
    assert_includes Cafe.to_turtle, 'owl:allValuesFrom [ a owl:Restriction ; owl:onProperty :contents ; owl:maxQualifiedCardinality "2"'
    assert_includes Cafe.to_turtle, 'owl:minQualifiedCardinality "2"'
    [:min_cardinality, :max_cardinality, :exact_cardinality].each do |kind|
      assert_equal [:reasoning], base.diff(build.call(kind, :items, 3, :Drink)).changes.map(&:impact)
      [[:missing, 2, :Drink], [:price, 2, :Drink], [:items, 2, :Unknown], [:items, -1, :Drink]].each do |args|
        assert_raises(ArgumentError) { build.call(kind, *args) }
      end
    end
  end
end
