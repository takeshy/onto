# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/tasting"

class NestedFillerTest < Minitest::Test
  Menu = TastingDemo::Menu

  def test_open_box_proves_existentials_but_all_needs_closure_and_parent
    w = Menu.new_world
    box = w.individual(:box, type: :Box)
    box.items = [:coffee, :tea]
    w.individual(:coffee, type: :Coffee)
    w.individual(:tea, type: :Tea)
    snap = w.reason
    assert_kind_of Menu::HasDrinkChoice, snap[:box]
    assert_kind_of Menu::HasNonCoffee, snap[:box]
    refute_kind_of Menu::TastingBox, snap[:box]
    assert_includes snap.explain_not(:box, :TastingBox), "未閉鎖"
    assert_includes snap.explain_method(:box, :alternative), "補集合"
    assert_includes snap.to_mermaid(:box, :HasDrinkChoice), ":Coffee または :Tea"
    assert_includes snap.to_mermaid(:box, :HasNonCoffee), "補集合"
    box.close_property!(:items)
    box.retract_type!(:Box)
    refute_includes w.reason.to_mermaid(:box, :TastingBox), '"inferred"'
    box.assert_type!(:Box)
    complete = w.reason
    assert_equal "コーヒー・紅茶の飲み比べ", complete[:box].menu_card
    assert_includes complete.to_mermaid(:box, :TastingBox), '"inferred"'
    assert_includes complete.explain_not(:box, :CoffeeFreeBox), "反例"
    box.items = []
    empty = w.reason
    assert_kind_of Menu::TastingBox, empty[:box]
    assert_kind_of Menu::CoffeeFreeBox, empty[:box]
    assert_includes empty.explain_not(:box, :HasDrinkChoice), "空の値集合"
    refute_kind_of Menu::HasNonCoffee, empty[:box]
  end

  def test_universal_union_supplies_anonymous_evidence_and_retracts_without_mutating_snapshots
    w = TastingDemo.new_world
    before = w.reason
    assert_kind_of Menu::Drink, before[:sample]
    assert_kind_of Menu::DrinkChoice, before[:sample]
    refute_kind_of Menu::Tea, before[:sample]
    refute_kind_of Menu::Coffee, before[:sample]
    assert_equal "抽出ガイド付き", before[:gift].brew_guide
    proof = before.evidence(:gift, :HasDrinkChoice).premises.last
    assert_equal [:union_of, [:Coffee, :Tea]], proof.object
    assert proof.object.frozen?
    assert proof.object.last.frozen?
    assert_includes proof.to_text, "全称制約"
    assert_includes proof.to_mermaid, "Coffee"
    refute_includes proof.to_text, "#<Onto"
    w[:sample].assert_type!(:NoCoffee)
    after = w.reason
    assert_equal "茶葉を蒸らす", after[:sample].steep
    assert_equal "コーヒー以外もあり", after[:gift].alternative
    assert_includes after.explain_method(:sample, :steep), "NoCoffee"
    assert_same after[:sample], after[:gift].items.first
    assert after.sparql("ASK { :sample a :Tea }")
    refute after.sparql("ASK { :sample a :Tea }", inferred: false)
    assert_equal w.to_turtle, after.to_turtle
    assert after.diff(Menu.world_from_turtle(after.facts_to_turtle).reason).empty?
    w[:sample].retract_type!(:NoCoffee)
    assert before.diff(w.reason).empty?
    assert_respond_to after[:sample], :steep
    refute_respond_to before[:sample], :steep
    w[:gift].retract_type!(:TastingBox)
    refute_kind_of Menu::DrinkChoice, w.reason[:sample]
  end

  def test_unregistered_and_unknown_are_not_negative_evidence
    w = Menu.new_world
    box = w.individual(:box, type: :Box)
    box.items = [:unknown]
    box.close_property!(:items)
    assert_includes w.reason.explain_not(:box, :TastingBox), "未登録"
    w.individual(:unknown)
    snap = w.reason
    assert_includes snap.explain_not(:box, :TastingBox), "未確定"
    refute_kind_of Menu::HasNonCoffee, snap[:box]
    refute_includes snap.explain_not(:box, :HasNonCoffee), "反例"
    w[:unknown].assert_type!(:Coffee)
    assert_includes w.reason.explain_not(:box, :HasNonCoffee), "反例"
    box.open_property!(:items)
    refute_includes w.reason.explain_not(:box, :HasNonCoffee), "反例"
    w[:unknown].retract_type!(:Coffee)
    w[:unknown].assert_type!(:Snack)
    assert_includes w.reason.explain_not(:box, :TastingBox), "反例"
    box.assert_type!(:TastingBox)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_only_remaining_union_witness_is_required_after_closure
    w = Menu.new_world
    box = w.individual(:box, type: :HasDrinkChoice)
    box.items = [:cake, :x, :unknown]
    w.individual(:cake, type: :Snack)
    w.individual(:x)
    box.close_property!(:items)
    refute_kind_of Menu::DrinkChoice, w.reason[:x]
    w.individual(:unknown)
    refute_kind_of Menu::DrinkChoice, w.reason[:x]
    w[:unknown].assert_type!(:Snack)
    snap = w.reason
    assert_kind_of Menu::DrinkChoice, snap[:x]
    refute_kind_of Menu::Coffee, snap[:x]
    assert_includes snap.explain(:x, :DrinkChoice), "存在条件"
    assert_includes snap.explain(:x, :DrinkChoice), "閉鎖"
    assert_includes snap.explain(:x, :DrinkChoice), "どれにも"
    box.open_property!(:items)
    refute_kind_of Menu::DrinkChoice, w.reason[:x]
    w[:x].assert_type!(:Snack)
    box.close_property!(:items)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_complement_witness_and_named_witness_are_forced_only_when_unique
    schema = Onto.define(prefix: "urn:forced:") do
      concept :Box do
        property :items, multiple: true
        sub_class_of some_values_from(:items, is_a: complement_of(:Coffee))
      end
      concept(:NeedsTea) { sub_class_of some_values_from(:items, is_a: :Tea) }
      concept(:Tea) { disjoint_with :Coffee }
      concept :Coffee
    end
    w = schema.new_world
    box = w.individual(:box, type: :Box)
    box.items = [:known, :sample]
    w.individual(:known, type: :Coffee)
    w.individual(:sample)
    refute w.reason.disjoint_from?(:sample, :Coffee)
    box.close_property!(:items)
    snap = w.reason
    assert snap.disjoint_from?(:sample, :Coffee)
    assert_equal :required_exclusion, snap.exclusion_proof(:sample, :Coffee).kind
    assert_includes snap.explain_not(:sample, :Coffee), "存在条件"
    box.assert_type!(:NeedsTea)
    assert_kind_of schema::Tea, w.reason[:sample]
    box.open_property!(:items)
    refute_kind_of schema::Tea, w.reason[:sample]
  end

  def test_unnamed_union_is_reused_without_a_named_union_class
    schema = Onto.define(prefix: "urn:anonymous:") do
      concept(:OtherBox) { equivalent_to all_values_from(:items, is_a: union_of(:A, :B, :C)) }
      concept(:HasChoice) { equivalent_to some_values_from(:items, is_a: union_of(:A, :B)) }
      concept :Selection do
        property :items, multiple: true
        sub_class_of all_values_from(:items, is_a: union_of(:Child, :B))
      end
      concept(:Child) { sub_class_of :A }
      concept(:A) { sub_class_of :Base }
      concept(:B) { sub_class_of :Base }
      concept :Base
      concept :C
    end
    w = schema.new_world
    other = w.individual(:other)
    other.items = [:item]
    other.close_property!(:items)
    w.individual(:item)
    w.individual(:source, type: :Selection).items = [:item]
    snap = w.reason
    assert_equal [:Base], snap[:item].all_types.to_a
    assert_kind_of schema::OtherBox, snap[:other]
    assert_kind_of schema::HasChoice, snap[:other]
    assert_includes snap.explain(:other, :OtherBox), "Selection"
    assert_includes snap.to_mermaid(:other, :OtherBox), "または"
    # 値の列挙は開いているが、Selection の全称制約が全候補を保証する。
    assert_kind_of schema::OtherBox, snap[:source]
    assert_includes snap.explain(:source, :OtherBox), "Selection"
    refute_includes snap.to_mermaid(:source, :OtherBox), "未閉鎖"
    w[:source].retract_type!(:Selection)
    w[:item].assert_type!(:A)
    refute_kind_of schema::OtherBox, w.reason[:source]
    refute_includes snap.facts_to_turtle, ":item a :Base"
  end

  def test_unnamed_existence_entails_broader_ranges_and_detects_incompatible_requirements
    schema = Onto.define(prefix: "urn:bounds:") do
      concept :Selection do
        property :items, multiple: true
        sub_class_of some_values_from(:items, is_a: union_of(:A, :B))
      end
      concept(:HasBase) { equivalent_to some_values_from(:items, is_a: :Base) }
      concept(:One) { equivalent_to min_cardinality(:items, 1, is_a: :Base) }
      concept(:NotC) { equivalent_to some_values_from(:items, is_a: complement_of(:C)) }
      concept(:NoBase) { sub_class_of max_cardinality(:items, 0, is_a: :Base) }
      concept(:NoA) { sub_class_of all_values_from(:items, not_a: :A) }
      concept(:NoB) { sub_class_of all_values_from(:items, is_a: complement_of(:B)) }
      concept(:HasB) { equivalent_to some_values_from(:items, is_a: :B) }
      concept(:OnlyC) { sub_class_of all_values_from(:items, is_a: :C) }
      concept(:A) { sub_class_of :Base }
      concept(:B) { sub_class_of :Base }
      concept(:Base) { disjoint_with :C }
      concept :C
    end
    w = schema.new_world
    item = w.individual(:box, type: :Selection)
    snap = w.reason
    assert_nil snap[:box].items
    assert_kind_of schema::HasBase, snap[:box]
    assert_kind_of schema::One, snap[:box]
    assert_kind_of schema::NotC, snap[:box]
    [:OnlyC, :NoBase].each do |type|
      item.assert_type!(type)
      assert_raises(Onto::InconsistencyError) { w.reason }
      item.retract_type!(type)
    end
    item.assert_type!(:NoA)
    assert_kind_of schema::HasB, w.reason[:box]
    assert_includes w.reason.explain(:box, :HasB), "NoA"
    assert_nil w.reason[:box].items
    item.assert_type!(:NoB)
    assert_raises(Onto::InconsistencyError) { w.reason }
    w = schema.new_world
    w.individual(:box, type: [:NotC, :OnlyC])
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_existence_and_universal_condition_combine_without_creating_individuals
    w = Menu.new_world
    w.individual(:a, type: [:HasDrinkChoice, :CoffeeFreeBox])
    w.individual(:b, type: [:TastingBox, :HasNonCoffee])
    w.individual(:c, type: :TastingBox)
    snap = w.reason
    assert_kind_of Menu::HasNonCoffee, snap[:a]
    assert_kind_of Menu::HasDrinkChoice, snap[:b]
    refute_kind_of Menu::HasDrinkChoice, snap[:c]
    assert_nil snap[:a].items
    assert_nil snap[:b].items
    assert_includes snap.explain(:a, :HasNonCoffee), "CoffeeFreeBox"
    assert_includes snap.to_mermaid(:b, :HasDrinkChoice), "HasNonCoffee"
    assert_equal [:a, :b, :c], snap.individuals.keys
  end

  def test_aliases_share_anonymous_choices_and_exclusions_without_choosing_a_branch
    schema = Onto.define(prefix: "urn:alias:") do
      concept :Box do
        property :items, multiple: true
        sub_class_of some_values_from(:items, is_a: complement_of(:C))
        sub_class_of some_values_from(:items, is_a: union_of(:A, :B))
      end
      concept :A
      concept :B
      concept :C
    end
    w = schema.new_world
    w.individual(:x)
    w.individual(:y)
    w.individual(:box, type: :Box) do |box|
      box.items = [:x, :y]
      box.close_property!(:items)
    end
    w.assert_same!(:x, :y)
    snap = w.reason
    rule = schema::Box.meta.restrictions.last.required
    [:x, :y].each do |id|
      assert snap.disjoint_from?(id, :C)
      assert rule.satisfied?(snap, id)
      assert_empty snap[id].all_types
    end
    assert_includes snap.explain_not(:y, :C), "同一性"
    assert_includes rule.evidence(snap, :y).to_text, "同一性"
    w.retract_same!(:x, :y)
    refute w.reason.disjoint_from?(:y, :C)
    refute rule.satisfied?(w.reason, :x)
    assert rule.satisfied?(snap, :x)
  end

  def test_turtle_validation_and_schema_diff
    ttl = Menu.to_turtle
    assert_includes ttl, "owl:someValuesFrom [ a owl:Class ; owl:unionOf ( :Coffee :Tea ) ]"
    assert_includes ttl, "owl:allValuesFrom [ a owl:Class ; owl:unionOf ( :Coffee :Tea ) ]"
    assert_includes ttl, "owl:someValuesFrom [ a owl:Class ; owl:complementOf :Coffee ]"
    assert_includes ttl, "owl:allValuesFrom [ a owl:Class ; owl:complementOf :Coffee ]"
    make = lambda do |mode, property_type, *names|
      Onto.define(prefix: "urn:filler:") do
        concept :Box do
          property :items, type: property_type
          rule = case mode
                 when :old then all_values_from(:items, not_a: names.first)
                 when :new then all_values_from(:items, is_a: complement_of(names.first))
                 when :invalid then all_values_from(:items, not_a: union_of(*names))
                 when :deep then some_values_from(:items, is_a: some_values_from(:items, is_a: :A))
                 else public_send(mode, :items, is_a: union_of(*names))
                 end
          equivalent_to rule
        end
        concept :A
        concept :B
        concept :C
      end
    end
    assert make.call(:old, :object, :A).diff(make.call(:new, :object, :A)).empty?
    assert_includes make.call(:deep, :object).to_turtle, "owl:someValuesFrom [ a owl:Restriction"
    assert_raises(ArgumentError) { make.call(:invalid, :object, :A, :B) }
    [:some_values_from, :all_values_from].each do |mode|
      assert_raises(ArgumentError) { make.call(mode, :object, :A, :Missing) }
      assert_raises(ArgumentError) { make.call(mode, :string, :A, :B) }
      schema = make.call(mode, :object, :A, :B)
      assert schema.diff(make.call(mode, :object, :B, :A)).empty?
      assert_equal [:reasoning], schema.diff(make.call(mode, :object, :A, :C)).changes.map(&:impact)
    end
  end
end
