# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/picks"

class IntersectionTest < Minitest::Test
  def test_same_witness_and_immutable_snapshots
    world = PicksDemo.new_world
    initial = world.reason
    assert_equal :unknown, initial.classify(:iced, :Pick)
    assert_includes initial.explain_not(:iced, :Pick), ":Sweet"
    assert_equal :refuted, initial.classify(:water, :Pick)
    assert_equal :unknown, initial.classify(:order, :PickOrder)
    refute_includes initial.to_mermaid(:iced, :Pick), '"inferred"'
    world[:iced].assert_type!(:Plain)
    before = world.reason
    assert_equal "対象ドリンクあり", before[:order].offer
    assert_equal "無糖のコーヒー・紅茶", before[:iced].badge
    proof = before.evidence(:iced, :Pick).premises.first
    assert_equal :intersection_of, proof.kind
    assert_equal [:complement_of, :union_of], proof.premises.map(&:kind)
    assert_equal [[:complement_of, :Sweet], [:union_of, [:Coffee, :Tea]]], proof.object
    assert_raises(FrozenError) { proof.object.last.last << :Other }
    assert_includes proof.to_text, ":Plain"
    assert_includes proof.to_mermaid, "かつ"
    assert_includes before.to_mermaid(:iced, :Pick), '"inferred"'
    assert_includes before.explain_method(:order, :offer), ":Coffee"
    assert_equal world.to_turtle, before.to_turtle
    refute_includes before.facts_to_turtle, ":iced a :Pick"
    assert before.diff(PicksDemo::Cafe.world_from_turtle(before.facts_to_turtle).reason).empty?

    world[:iced].retract_type!(:Plain)
    world[:iced].assert_type!(:Sweet)
    assert_equal :unknown, world.reason.classify(:order, :PickOrder)
    world[:order].close_property!(:items)
    after = world.reason
    assert_equal :refuted, after.classify(:iced, :Pick)
    assert_equal :refuted, after.classify(:order, :PickOrder)
    assert_includes after.explain_not(:order, :PickOrder), ":Sweet"
    assert_equal [:offer], before.diff(after)[:order].removed_methods
    refute_respond_to after[:iced], :badge
    assert_respond_to before[:iced], :badge
    assert_respond_to before[:order], :offer
  end

  def test_necessary_conditions_and_other_conjuncts_are_preserved
    schema = build do
      concept :Special do
        sub_class_of :Order
        equivalent_to intersection_of(:A, :B)
        equivalent_to has_value(:paid, true)
      end
      concept(:Required) { sub_class_of intersection_of(:A, :B) }
      concept(:Order) { property :paid, type: :boolean }
      concept :A
      concept :B
    end
    w = schema.new_world
    w.individual(:x, type: :Required)
    w.individual(:y, type: :Special)
    w.individual(:z, type: [:B, :A])
    snap = w.reason
    assert_equal :intersection_member, snap.evidence(:x, :A).kind
    assert_equal :entailed, snap.classify(:y, :B)
    assert_equal true, snap[:y].paid
    assert_equal :unknown, snap.classify(:z, :Required)
    w[:z].paid = true
    missing = w.reason
    refute_includes missing.to_mermaid(:z, :Special), '"inferred"'
    assert_includes missing.explain_not(:z, :Special), ":Order"
    w[:z].assert_type!(:Order)
    assert_equal :entailed, w.reason.classify(:z, :Special)
    assert_includes schema.to_turtle, ":Required rdfs:subClassOf [ a owl:Class ; owl:intersectionOf ( :A :B ) ]"
  end

  def test_negative_intersection_needs_all_remaining_conditions_and_parent
    schema = build do
      concept :Both do
        sub_class_of :Parent
        equivalent_to intersection_of(:A, :B)
      end
      concept(:Out) { disjoint_with :Both }
      concept(:NotBoth) { equivalent_to complement_of(intersection_of(:A, :B)) }
      concept :Parent
      concept :A
      concept :B
    end
    w = schema.new_world
    item = w.individual(:x, type: :Out)
    assert_equal :unknown, w.reason.classify(:x, :NotBoth)
    item.assert_type!(:Parent)
    snap = w.reason
    assert_equal :entailed, snap.classify(:x, :NotBoth)
    [:A, :B].each { |name| assert_equal :unknown, snap.classify(:x, name) }
    item.assert_type!(:A)
    after = w.reason
    assert_equal :refuted, after.classify(:x, :B)
    assert_equal :intersection_branch_excluded, after.exclusion_proof(:x, :B).kind
    assert_includes after.explain_not(:x, :B), ":Parent"
    item.assert_type!(:B)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_nested_disjunction_commons_and_only_remaining_branch
    schema = build do
      concept(:Choice) { sub_class_of union_of(intersection_of(:A, :B), intersection_of(:A, :C)) }
      concept(:NoB) { sub_class_of complement_of(:B) }
      concept :A
      concept :B
      concept :C
    end
    w = schema.new_world
    w.individual(:item, type: :Choice)
    before = w.reason
    assert_equal :entailed, before.classify(:item, :A)
    [:B, :C].each { |name| assert_equal :unknown, before.classify(:item, name) }
    w[:item].assert_type!(:NoB)
    after = w.reason
    assert_equal :entailed, after.classify(:item, :C)
    assert_includes after.explain(:item, :C), ":NoB"
    assert_includes after.explain(:item, :C), ":Choice"
    refute_includes after.explain(:item, :C), "#<"
  end

  def test_nested_complements_and_unions_keep_anonymous_constraints_across_aliases
    schema = build do
      concept(:Forced) { sub_class_of intersection_of(:A, union_of(:B, :C)) }
      concept(:NoChoice) { equivalent_to complement_of(union_of(:B, :C)) }
      concept(:Twice) { equivalent_to complement_of(complement_of(intersection_of(:A, :B))) }
      concept(:Either) { equivalent_to union_of(:B, :C) }
      concept :A
      concept :B
      concept :C
    end
    w = schema.new_world
    w.individual(:x, type: :Forced)
    w.individual(:y)
    w.assert_same!(:x, :y)
    w.individual(:z, type: :NoChoice)
    w.individual(:t, type: :Twice)
    snap = w.reason
    assert_equal :entailed, snap.classify(:y, :Either)
    assert_includes snap.explain(:y, :Either), ":Forced"
    assert_equal :refuted, snap.classify(:y, :NoChoice)
    [:B, :C].each do |name|
      assert_equal :unknown, snap.classify(:y, name)
      assert_equal :refuted, snap.classify(:z, name)
    end
    [:A, :B].each { |name| assert_equal :entailed, snap.classify(:t, name) }
    assert snap[:y].all_types.all?(Symbol)
    assert_includes schema.to_turtle, "owl:complementOf [ a owl:Class ; owl:unionOf ( :B :C ) ]"
  end

  def test_all_and_some_with_the_same_intersection
    schema = build do
      concept :Box do
        property :items
        sub_class_of all_values_from(:items, is_a: intersection_of(:A, :B))
      end
      concept(:WithBoth) { equivalent_to some_values_from(:items, is_a: intersection_of(:A, :B)) }
      concept(:OnlyA) { equivalent_to all_values_from(:items, is_a: :A) }
      concept(:NeitherPair) { sub_class_of all_values_from(:items, is_a: complement_of(intersection_of(:A, :B))) }
      concept :A
      concept :B
    end
    w = schema.new_world
    w.individual(:box, type: :Box).items = [:x]
    w.individual(:other, type: :WithBoth).items = [:y]
    w.individual(:none, type: :NeitherPair).items = [:z]
    w.individual(:x)
    w.individual(:y)
    w.individual(:z, type: :A)
    snap = w.reason
    assert_equal :entailed, snap.classify(:box, :OnlyA)
    assert_equal :entailed, snap.classify(:box, :WithBoth)
    assert_equal :refuted, snap.classify(:z, :B)
    assert_equal :refuted, snap.classify(:none, :WithBoth)
    assert_equal :unknown, snap.classify(:y, :A)
    w[:other].close_property!(:items)
    after = w.reason
    [:A, :B].each do |name|
      assert_equal :entailed, after.classify(:x, name)
      assert_equal :entailed, after.classify(:y, name)
    end
    assert_includes after.explain(:x, :B), "全称制約"
    assert_includes after.explain(:y, :A), "存在条件"
    assert_includes schema.to_turtle, "owl:allValuesFrom [ a owl:Class ; owl:intersectionOf"
  end

  def test_an_open_violation_traces_the_member_and_counterexample
    w = PicksDemo.new_world
    w[:iced].assert_type!(:Sweet)
    w[:iced].assert_type!(:Pick)
    error = assert_raises(Onto::InconsistencyError) { w.reason }
    item = error.conflicts.find { |c| c.evidence.premises.first.predicate == :equivalent_to }
    assert_equal :requirement, item.kind
    assert_equal :not_intersection, item.evidence.premises.last.kind
    assert_includes item.to_text, ":Sweet"
    assert_includes item.to_mermaid, "かつ"
    refute_includes item.to_text, "#<"
  end

  def test_one_member_per_item_and_qualified_counts
    schema = build do
      concept(:Pair) { equivalent_to exact_cardinality(:items, 2, is_a: intersection_of(:A, :B)) }
      concept(:WithBoth) { equivalent_to min_cardinality(:items, 1, is_a: intersection_of(:A, :B)) }
      concept(:None) { equivalent_to max_cardinality(:items, 0, is_a: intersection_of(:A, :B)) }
      concept(:Box) { property :items }
      concept :A
      concept :B
    end
    w = schema.new_world
    box = w.individual(:box)
    box.items = [:x, :y]
    w.individual(:x, type: :A)
    w.individual(:y, type: :B)
    assert_equal :unknown, w.reason.classify(:box, :WithBoth)
    box.close_property!(:items)
    box.assert_type!(:Pair)
    snap = w.reason
    assert snap.different?(:x, :y)
    assert_equal :entailed, snap.classify(:x, :B)
    assert_equal :entailed, snap.classify(:y, :A)
    assert_includes snap.explain(:box, :WithBoth), "かつ"
    box.retract_type!(:Pair)
    box.assert_type!(:None)
    after = w.reason
    assert_equal :refuted, after.classify(:x, :B)
    assert_equal :refuted, after.classify(:y, :A)
    assert_includes after.explain_not(:x, :B), "個数の上限"
    assert_includes schema.to_turtle, "owl:onClass [ a owl:Class ; owl:intersectionOf ( :A :B ) ]"
  end

  def test_incompatible_operands_exclude_even_unknown_individuals_and_open_witnesses
    schema = build do
      concept(:A) { disjoint_with :B }
      concept :B
      concept(:Child) { sub_class_of :A }
      concept(:Impossible) { equivalent_to intersection_of(:Child, :B) }
      concept(:Never) { equivalent_to intersection_of(:A, complement_of(:A)) }
      concept(:Empty) { equivalent_to max_cardinality(:items, 0, is_a: intersection_of(:A, :B)) }
      concept :NeedsBoth do
        property :items
        sub_class_of some_values_from(:items, is_a: intersection_of(:Child, :B))
      end
    end
    w = schema.new_world
    x = w.individual(:x)
    snapshot = w.reason
    [:Impossible, :Never, :NeedsBoth].each { |name| assert_equal :refuted, snapshot.classify(:x, name) }
    assert_equal :entailed, snapshot.classify(:x, :Empty)
    assert_includes snapshot.explain_not(:x, :Impossible), "排他的"
    x.assert_type!(:NeedsBoth)
    error = assert_raises(Onto::InconsistencyError) { w.reason }
    assert_includes error.conflicts.first.to_text, ":Child"
  end

  def test_schema_keys_are_recursive_and_order_independent
    make = lambda do |mode|
      build do
        concept :Named do
          equivalent_to case mode
                        when :flat then intersection_of(:C, :B, :A, :C)
                        when :nested then intersection_of(:A, intersection_of(:B, :C))
                        when :other then intersection_of(:A, union_of(:C, :B))
                        when :missing then intersection_of(:A, complement_of(:Unknown))
                        when :single then intersection_of(:A, :A)
                        when :string then intersection_of(:A, "B")
                        when :invalid then intersection_of(:A, some_values_from(:missing_property, is_a: :B))
                        end
        end
        concept(:A) { property :p }
        concept :B
        concept :C
      end
    end
    assert make.call(:flat).diff(make.call(:nested)).empty?
    assert_equal [:reasoning], make.call(:flat).diff(make.call(:other)).changes.map(&:impact)
    %i[single missing string invalid].each { |mode| assert_raises(ArgumentError) { make.call(mode) } }
    assert_includes make.call(:other).to_turtle, "owl:intersectionOf ( :A [ a owl:Class ; owl:unionOf ( :B :C ) ] )"
  end

  private

  def build(&block)
    Onto.define(prefix: "https://example.org/and#", &block)
  end
end
