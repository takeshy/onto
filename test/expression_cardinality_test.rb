# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/flights"

class ExpressionCardinalityTest < Minitest::Test
  Menu = FlightsDemo::Menu

  def test_overlapping_members_count_once_and_unknown_is_retained_in_the_upper_bound
    world = FlightsDemo.new_world
    tray = world[:tray]
    tray.items = [:coffee, :blend, :blend, :cake]
    before = world.reason
    assert_equal "コーヒー・紅茶の2杯割引", before[:tray].pair_discount
    assert_equal "菓子以外が2点以上", before[:tray].share_card
    proof = before.evidence(:tray, :BrewPair).premises.last
    assert_equal({ count: 2, is_a: [:union_of, [:Coffee, :Tea]] }, proof.object)
    assert proof.object.frozen?
    assert proof.object[:is_a].frozen?
    assert proof.object[:is_a].last.frozen?
    values = proof.premises.first.premises.select { |fact| fact.kind == :qualified_value }
    assert_equal [:coffee, :blend], values.map(&:object)
    assert_includes proof.to_text, ":Coffee または :Tea"
    assert_includes before.explain_method(:tray, :share_card), ":Sweet の補集合"
    graph = before.to_mermaid(:tray, :BrewPair)
    assert_includes graph, '"inferred"'
    assert_includes graph, ":Coffee または :Tea"
    refute_includes graph, "#<"
    world[:cake].retract_type!(:Sweet)
    after = world.reason
    assert_kind_of Menu::TwoOrMoreBrews, after[:tray]
    assert_respond_to after[:tray], :share_card
    refute_respond_to after[:tray], :pair_discount
    assert_equal [:pair_discount], before.diff(after)[:tray].removed_methods
    assert_includes after.explain_not(:tray, :BrewPair), ":cake が :Coffee または :Tea"
    refute_includes after.to_mermaid(:tray, :BrewPair), '"inferred"'
    assert_respond_to before[:tray], :pair_discount
    tray.items = [:blend, :blend]
    assert_includes world.reason.explain_not(:tray, :BrewPair), "最大 1 個"
  end

  def test_unregistered_values_aliases_and_open_world
    w = FlightsDemo.new_world
    tray = w[:tray]
    tray.open_property!(:items)
    assert_kind_of Menu::TwoOrMoreBrews, w.reason[:tray]
    refute_kind_of Menu::BrewPair, w.reason[:tray]
    tray.items = [:coffee, :blend, :other]
    tray.close_property!(:items)
    refute_kind_of Menu::BrewPair, w.reason[:tray]
    w.assert_same!(:other, :coffee)
    assert_kind_of Menu::BrewPair, w.reason[:tray]
    w.retract_different!(:coffee, :blend)
    refute_kind_of Menu::TwoOrMoreBrews, w.reason[:tray]
    w.assert_same!(:coffee, :blend)
    assert_includes w.reason.explain_not(:tray, :TwoOrMoreBrews), "最大 1 個"
  end

  def test_required_union_on_closed_candidates_proves_difference_not_a_branch
    w = Menu.new_world
    tray = w.individual(:tray, type: :BrewPair)
    tray.items = [:a, :b, :cake]
    w.individual(:a)
    w.individual(:b)
    w.individual(:cake, type: :Sweet)
    refute_kind_of Menu::Drink, w.reason[:a]
    tray.close_property!(:items)
    snap = w.reason
    assert_kind_of Menu::Drink, snap[:a]
    refute_kind_of Menu::Coffee, snap[:a]
    refute_kind_of Menu::Tea, snap[:a]
    assert snap.different?(:a, :b)
    assert_empty snap.different_pairs
    assert_includes snap.explain(:a, :Drink), "必要数"
    assert snap.sparql("ASK { :a a :Drink }")
    refute snap.sparql("ASK { :a a :Drink }", inferred: false)
    refute_includes snap.facts_to_turtle, "owl:differentFrom"
    assert_equal w.to_turtle, snap.to_turtle
    assert snap.diff(Menu.world_from_turtle(snap.facts_to_turtle).reason).empty?
    w.assert_same!(:a, :b)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_saturated_union_excludes_every_branch_or_merges_known_members
    w = Menu.new_world
    w.individual(:tray, type: :SingleBrew).items = [:a, :b, :c]
    w.individual(:a, type: :Coffee)
    w.individual(:b, type: :Tea)
    w.individual(:c)
    snap = w.reason
    assert snap.same_as?(:a, :b)
    refute snap.same_as?(:a, :c)
    refute snap.disjoint_from?(:c, :Tea)
    assert_includes snap.identity_evidence(:a, :b).to_text, ":Coffee または :Tea"
    w.assert_different!(:a, :c)
    after = w.reason
    assert after.disjoint_from?(:c, :Coffee)
    assert after.disjoint_from?(:c, :Tea)
    refute after.disjoint_from?(:c, :Drink)
    assert_includes after.explain_not(:c, :Tea), "上限"
    w[:c].assert_type!(:Coffee)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_complement_requires_exclusion_and_can_force_positive_membership
    schema = Onto.define(prefix: "urn:outside:") do
      concept(:Tray) { property :items, multiple: true }
      concept(:A)
      concept(:Child) { sub_class_of :A }
      concept(:NotA) { equivalent_to complement_of(:A) }
      concept(:One) { equivalent_to exact_cardinality(:items, 1, is_a: complement_of(:A)) }
      concept(:None) { equivalent_to max_cardinality(:items, 0, is_a: complement_of(:A)) }
    end
    w = schema.new_world
    tray = w.individual(:tray, type: :Tray)
    tray.items = [:x, :child]
    tray.close_property!(:items)
    w.individual(:x)
    w.individual(:child, type: :Child)
    snap = w.reason
    refute_kind_of schema::One, snap[:tray]
    refute_kind_of schema::None, snap[:tray]
    assert_includes snap.explain_not(:tray, :One), ":x が :A の補集合"
    tray.assert_type!(:One)
    forced = w.reason
    assert forced.disjoint_from?(:x, :A)
    assert_kind_of schema::NotA, forced[:x]
    assert_equal :count_exclusion, forced.exclusion_proof(:x, :A).kind
    assert_includes forced.explain_not(:x, :A), "必要数"
    tray.retract_type!(:One)
    tray.assert_type!(:None)
    tray.open_property!(:items)
    snap = w.reason
    assert_kind_of schema::A, snap[:x]
    assert_equal :limit_member, snap.evidence(:x, :A).kind
    assert_includes snap.to_mermaid(:x, :A), "補集合"
    refute_kind_of schema::NotA, snap[:x]
    w[:x].assert_type!(:NotA)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_unknown_not_counted_or_merged_by_an_upper_bound_on_a_complement
    schema = Onto.define(prefix: "urn:cap:") do
      concept :Tray do
        property :items, multiple: true
        sub_class_of max_cardinality(:items, 1, is_a: complement_of(:Sweet))
      end
      concept(:Drink) { disjoint_with :Sweet }
      concept :Sweet
    end
    w = schema.new_world
    w.individual(:tray, type: :Tray).items = [:a, :b, :x]
    w.individual(:a, type: :Drink)
    w.individual(:b, type: :Drink)
    w.individual(:x)
    snap = w.reason
    assert snap.same_as?(:a, :b)
    refute snap.same_as?(:a, :x)
    refute_kind_of schema::Sweet, snap[:x]
    w.assert_different!(:a, :x)
    assert_kind_of schema::Sweet, w.reason[:x]
  end

  def test_universal_and_anonymous_minimum_proofs_narrow_without_inventing_ids
    schema = Onto.define(prefix: "urn:narrow:") do
      concept :Tray do
        property :items, multiple: true
        property :main, multiple: true, sub_property_of: :items
      end
      concept(:Flight) { sub_class_of min_cardinality(:main, 2, is_a: union_of(:A, :B)) }
      concept(:NoB) { sub_class_of max_cardinality(:items, 0, is_a: :B) }
      concept(:PairA) { equivalent_to min_cardinality(:items, 2, is_a: :A) }
      concept(:HasA) { equivalent_to some_values_from(:items, is_a: :A) }
      concept(:AtLeastTwo) { sub_class_of min_cardinality(:main, 2) }
      concept(:OnlyAB) { sub_class_of all_values_from(:items, is_a: union_of(:A, :B)) }
      concept(:TwoAB) { equivalent_to min_cardinality(:items, 2, is_a: union_of(:B, :A)) }
      concept(:TwoOutside) { equivalent_to min_cardinality(:items, 2, is_a: complement_of(:C)) }
      concept(:A) { disjoint_with :C }
      concept(:B) { disjoint_with :C }
      concept :C
    end
    w = schema.new_world
    w.individual(:x, type: [:Tray, :Flight])
    w.individual(:y, type: [:Tray, :AtLeastTwo, :OnlyAB])
    snap = w.reason
    assert_kind_of schema::TwoAB, snap[:x]
    assert_kind_of schema::TwoAB, snap[:y]
    assert_kind_of schema::TwoOutside, snap[:x]
    refute_kind_of schema::PairA, snap[:x]
    refute_kind_of schema::HasA, snap[:x]
    w[:x].assert_type!(:NoB)
    snap = w.reason
    assert_kind_of schema::PairA, snap[:x]
    assert_kind_of schema::HasA, snap[:x]
    assert_includes snap.explain(:x, :PairA), "NoB"
    assert_includes snap.to_mermaid(:x, :PairA), "最大 0 個"
    assert_nil snap[:x].items
    assert_equal [:x, :y], snap.individuals.keys
  end

  def test_branch_upper_bounds_can_be_added_even_if_the_branches_overlap
    schema = Onto.define(prefix: "urn:limits:") do
      concept :Limits do
        property :items
        sub_class_of max_cardinality(:items, 2, is_a: :A)
        sub_class_of max_cardinality(:items, 1, is_a: :A)
        sub_class_of max_cardinality(:items, 1, is_a: :B)
      end
      concept(:AtMostTwo) { equivalent_to max_cardinality(:items, 2, is_a: union_of(:A, :B)) }
      concept(:Three) { sub_class_of min_cardinality(:items, 3, is_a: union_of(:A, :B)) }
      concept(:NeedBoth) do
        sub_class_of min_cardinality(:items, 1, is_a: :A)
        sub_class_of min_cardinality(:items, 1, is_a: :B)
      end
      concept(:Two) { equivalent_to min_cardinality(:items, 2, is_a: union_of(:A, :B)) }
      concept :A
      concept :B
    end
    w = schema.new_world
    item = w.individual(:x, type: [:Limits, :NeedBoth])
    snap = w.reason
    assert_kind_of schema::AtMostTwo, snap[:x]
    refute_kind_of schema::Two, snap[:x]
    assert_includes snap.explain(:x, :AtMostTwo), "上限の合計"
    item.assert_type!(:Three)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_turtle_and_normalized_schema_diff
    build = lambda do |method, names, property_type = :object|
      Onto.define(prefix: "urn:card:") do
        concept :Box do
          property :items, type: property_type
          expr = names.one? ? complement_of(names.first) : union_of(*names)
          equivalent_to public_send(method, :items, 2, is_a: expr)
        end
        concept :A
        concept :B
        concept :C
      end
    end
    { min_cardinality: "minQualifiedCardinality", max_cardinality: "maxQualifiedCardinality",
      exact_cardinality: "qualifiedCardinality" }.each do |method, predicate|
      base = build.call(method, [:A, :B])
      assert_includes base.to_turtle, %(owl:#{predicate} "2"^^xsd:nonNegativeInteger ; owl:onClass [ a owl:Class ; owl:unionOf ( :A :B ) ])
      other = build.call(method, [:A])
      assert_includes other.to_turtle, "owl:onClass [ a owl:Class ; owl:complementOf :A ]"
      assert base.diff(build.call(method, [:B, :A, :A])).empty?
      assert_equal [:reasoning], base.diff(other).changes.map(&:impact)
      assert_raises(ArgumentError) { build.call(method, [:A, :Missing]) }
      assert_raises(ArgumentError) { build.call(method, [:Missing]) }
      assert_raises(ArgumentError) { build.call(method, [:A, :B], :string) }
    end
  end
end
