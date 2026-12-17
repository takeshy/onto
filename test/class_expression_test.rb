# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/service"

class ClassExpressionTest < Minitest::Test
  Cafe = ServiceDemo::Cafe

  def test_union_and_complement_need_positive_evidence
    world = ServiceDemo.new_world
    world.individual(:unknown)
    snap = world.reason
    assert_equal "カフェの注文票", snap[:tea].receipt
    assert_kind_of Cafe::NotTakeaway, snap[:tea]
    refute_kind_of Cafe::NotDineIn, snap[:tea]
    assert snap.disjoint_from?(:tea, :NotDineIn)
    assert_equal :union_of, snap.evidence(:tea, :CafeOrder).premises.first.kind
    assert_equal :complement_of, snap.evidence(:tea, :NotTakeaway).premises.first.kind
    assert_includes snap.explain_method(:tea, :receipt), "DineIn"
    assert_includes snap.to_mermaid(:tea, :CafeOrder), '"inferred"'
    assert_includes snap.to_mermaid(:tea, :NotTakeaway), "排他的"
    refute_kind_of Cafe::CafeOrder, snap[:unknown]
    refute_kind_of Cafe::NotDineIn, snap[:unknown]
    refute snap.disjoint_from?(:unknown, :DineIn)
    assert_includes snap.explain_not(:unknown, :NotDineIn), "未確定"
    assert_includes snap.explain_not(:unknown, :CafeOrder), "Takeaway"
    refute_includes snap.to_mermaid(:unknown, :CafeOrder), '"inferred"'
  end

  def test_forced_choice_and_retraction_keep_prior_proofs_and_methods
    world = ServiceDemo.new_world
    before = world.reason
    assert_kind_of Cafe::Order, before[:coffee]
    assert_equal :union_ancestor, before.evidence(:coffee, :Order).kind
    refute_respond_to before[:coffee], :pack
    refute_respond_to before[:coffee], :table_service
    world[:coffee].assert_type!(:NotDineIn)
    after = world.reason
    assert_equal "持ち帰り用に包装", after[:coffee].pack
    proof = after.evidence(:coffee, :Takeaway)
    assert_equal :union_member, proof.kind
    assert_equal [:asserted, :complement_excluded], proof.premises.map(&:kind)
    assert_includes proof.to_text, "NotDineIn"
    assert_includes after.to_mermaid(:coffee, :Takeaway), "候補が一つ"
    assert after.different?(:coffee, :tea)
    assert_equal [:pack], before.diff(after)[:coffee].added_methods
    assert after.sparql("ASK { :coffee a :Takeaway }")
    refute after.sparql("ASK { :coffee a :Takeaway }", inferred: false)
    refute_includes after.facts_to_turtle, ":coffee a :Takeaway"
    assert after.diff(Cafe.world_from_turtle(after.facts_to_turtle).reason).empty?
    world[:coffee].retract_type!(:NotDineIn)
    assert before.diff(world.reason).empty?
    assert_respond_to after[:coffee], :pack
    refute_respond_to before[:coffee], :pack
  end

  def test_excluding_union_excludes_both_branches_and_vice_versa
    w = Cafe.new_world
    w.individual(:a, type: :OutsideCafe)
    w.individual(:b, type: [:NotDineIn, :NotTakeaway])
    snap = w.reason
    assert_kind_of Cafe::NotDineIn, snap[:a]
    assert_kind_of Cafe::NotTakeaway, snap[:a]
    assert_equal :union_branch_excluded, snap.exclusion_proof(:a, :Takeaway).kind
    assert_kind_of Cafe::OutsideCafe, snap[:b]
    assert_includes snap.explain_not(:b, :CafeOrder), "全候補"
    assert_includes snap.to_mermaid(:b, :CafeOrder), "反例"
    w[:b].assert_type!(:CafeOrder)
    error = assert_raises(Onto::InconsistencyError) { w.reason }
    assert_includes error.message, "和集合"
  end

  def test_necessary_union_is_not_sufficient_and_may_entail_a_wider_union
    schema = Onto.define(prefix: "urn:choice:") do
      concept(:Wide) { equivalent_to union_of(:A, :B, :C) }
      concept(:Choice) { sub_class_of union_of(:Child, :B) }
      concept(:Child) { sub_class_of :A }
      concept :A
      concept :B
      concept :C
    end
    w = schema.new_world
    w.individual(:x, type: :Choice)
    w.individual(:y, type: [:Child, :B])
    snap = w.reason
    assert_kind_of schema::Wide, snap[:x]
    assert_includes snap.explain(:x, :Wide), "Choice"
    refute_kind_of schema::A, snap[:x]
    refute_kind_of schema::B, snap[:x]
    assert_kind_of schema::Wide, snap[:y]
    refute_kind_of schema::Choice, snap[:y]
    assert_includes schema.to_turtle, ":Choice rdfs:subClassOf [ a owl:Class ; owl:unionOf ( :B :Child ) ]"
  end

  def test_negative_propagation_requires_all_other_conjuncts
    schema = Onto.define(prefix: "urn:and:") do
      concept :Ticket do
        sub_class_of :Order
        equivalent_to union_of(:A, :B)
        equivalent_to complement_of(:Cancelled)
      end
      concept(:Rejected) { disjoint_with :Ticket }
      concept(:Active) { sub_class_of complement_of(:Cancelled) }
      concept :Order
      concept :A
      concept :B
      concept :Cancelled
    end
    w = schema.new_world
    item = w.individual(:x, type: [:Rejected, :A])
    w.individual(:y, type: [:Rejected, :Active])
    w.individual(:z, type: [:A, :Active])
    snap = w.reason
    refute_kind_of schema::Cancelled, snap[:x]
    refute snap.disjoint_from?(:y, :A)
    refute_kind_of schema::Ticket, snap[:z]
    refute_includes snap.to_mermaid(:z, :Ticket), '"inferred"'
    item.assert_type!(:Order)
    w[:y].assert_type!(:Order)
    w[:z].assert_type!(:Order)
    snap = w.reason
    assert_kind_of schema::Cancelled, snap[:x]
    assert_equal :double_negation, snap.evidence(:x, :Cancelled).kind
    assert_includes snap.explain(:x, :Cancelled), "Order"
    assert snap.disjoint_from?(:y, :A)
    assert snap.disjoint_from?(:y, :B)
    assert_kind_of schema::Ticket, snap[:z]
    assert_includes snap.to_mermaid(:z, :Ticket), '"inferred"'
    assert_includes schema.to_turtle, "owl:intersectionOf ( :Order [ a owl:Class ; owl:unionOf"
    assert_includes schema.to_turtle, ":Active rdfs:subClassOf [ a owl:Class ; owl:complementOf :Cancelled ]"
  end

  def test_shared_exclusions_and_common_parent_after_one_candidate_is_removed
    schema = Onto.define(prefix: "urn:common:") do
      concept(:Mixed) { equivalent_to union_of(:A, :B, :C) }
      concept(:A) { sub_class_of :Parent; disjoint_with :Other }
      concept(:B) { sub_class_of :Parent; disjoint_with :Child }
      concept(:Child) { sub_class_of :Other }
      concept(:NoChild) { equivalent_to complement_of(:Child) }
      concept(:NoC) { equivalent_to complement_of(:C) }
      concept :C
      concept :Parent
      concept :Other
    end
    w = schema.new_world
    item = w.individual(:x, type: :Mixed)
    refute_kind_of schema::Parent, w.reason[:x]
    refute_kind_of schema::NoChild, w.reason[:x]
    item.assert_type!(:NoC)
    snap = w.reason
    assert_kind_of schema::Parent, snap[:x]
    assert_kind_of schema::NoChild, snap[:x]
    refute snap.disjoint_from?(:x, :Other)
    assert_equal :union_disjoint, snap.exclusion_proof(:x, :Child).kind
    assert_includes snap.explain(:x, :NoChild), "NoC"
  end

  def test_universal_exclusion_drives_choice_then_has_value_and_some_values_from
    schema = Onto.define(prefix: "urn:linked:") do
      concept(:Pickup) { equivalent_to some_values_from(:items, is_a: :Packed) }
      concept(:Packed) { equivalent_to has_value(:box, true) }
      concept :Wrapped do
        property :box, type: :boolean
        sub_class_of has_value(:box, true)
      end
      concept(:Item) { equivalent_to union_of(:Open, :Wrapped) }
      concept(:NotOpen) { equivalent_to complement_of(:Open) }
      concept :Open
      concept :Order do
        property :items, multiple: true
        sub_class_of all_values_from(:items, not_a: :Open)
      end
    end
    w = schema.new_world
    w.individual(:order, type: :Order).items = [:x]
    w.individual(:x)
    w.individual(:y, type: :Item)
    w.assert_same!(:x, :y)
    snap = w.reason
    assert_kind_of schema::NotOpen, snap[:y]
    assert_kind_of schema::Wrapped, snap[:x]
    assert_kind_of schema::Pickup, snap[:order]
    assert_equal true, snap[:x].box
    assert_includes snap.explain(:order, :Pickup), "全称制約"
    assert_equal w.to_turtle, snap.to_turtle
    w[:y].assert_type!(:Open)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_one_way_complement_and_cycles_do_not_create_unsupported_types
    schema = Onto.define(prefix: "urn:cycle:") do
      concept(:A) { equivalent_to union_of(:B, :C) }
      concept(:B) { equivalent_to union_of(:A, :D) }
      concept(:C) { disjoint_with :D }
      concept :D
      concept(:NonC) { sub_class_of complement_of(:C) }
      concept(:Outside) { disjoint_with :NonC }
    end
    w = schema.new_world
    w.individual(:x, type: :Outside)
    w.individual(:y, type: :D)
    snap = w.reason
    refute_kind_of schema::C, snap[:x]
    refute_kind_of schema::A, snap[:x]
    refute_kind_of schema::B, snap[:x]
    assert_kind_of schema::A, snap[:y]
    refute_kind_of schema::NonC, snap[:y]
    assert_includes snap.explain(:y, :A), "D"
    w.individual(:z, type: [:C, :NonC])
    error = assert_raises(Onto::InconsistencyError) { w.reason }
    assert_includes error.message, "補集合"
  end

  def test_validation_and_semantic_schema_diff
    build = lambda do |*names|
      Onto.define(prefix: "urn:check:") do
        concept(:Choice) { equivalent_to union_of(*names) }
        concept :A
        concept :B
        concept :C
      end
    end
    [[], [:A], [:A, :A], [:A, :Missing], [:A, "B"], [:A, [:B]]].each do |args|
      assert_raises(ArgumentError) { build.call(*args) }
    end
    assert_raises(ArgumentError) do
      Onto.define(prefix: "urn:bad:") { concept(:Test) { sub_class_of complement_of(:Missing) } }
    end
    schema = build.call(:A, :B)
    assert schema.diff(build.call(:B, :A, :A)).empty?
    assert_equal [:reasoning], schema.diff(build.call(:A, :C)).changes.map(&:impact)
    assert schema::Choice.meta.axioms.first.names.frozen?
    assert_includes schema.to_turtle, "owl:unionOf ( :A :B )"
  end
end
