# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/pantry"

class NestedUniversalTest < Minitest::Test
  Cafe = PantryDemo::Cafe

  def test_closure_is_local_to_each_property_and_snapshots_retract_only_one_method
    w = PantryDemo.new_world
    open = w.reason
    refute_respond_to open[:order], :plant_option
    assert_includes open.explain_not(:order, :PlantOption), ":ingredients が未閉鎖"
    w[:tea].close_property!(:ingredients)
    first = w.reason
    assert_respond_to first[:order], :plant_option
    refute_respond_to first[:order], :dairy_free_menu
    proof = first.evidence(:order, :PlantOption).premises.last
    assert_equal [:all_values_from, :ingredients, :Plant], proof.object
    assert proof.object.frozen?
    assert_includes proof.to_text, ":leaves"
    assert_includes proof.to_text, ":tea の :ingredients は閉鎖済み"
    assert_includes proof.to_mermaid, ":Plant"
    refute_includes first.to_mermaid(:order, :PlantOption), "未閉鎖"
    w[:order].close_property!(:items)
    pending = w.reason
    assert_includes pending.explain_not(:order, :DairyFreeOrder), ":latte"
    assert_includes pending.to_mermaid(:order, :DairyFreeOrder), ":ingredients が未閉鎖"
    refute_includes pending.to_mermaid(:order, :DairyFreeOrder), '"inferred"'
    w[:latte].close_property!(:ingredients)
    before = w.reason
    assert_equal "全商品で乳製品不使用", before[:order].dairy_free_menu
    assert_equal 1, before.to_mermaid(:order, :DairyFreeOrder).scan('"inferred"').size
    assert_includes before.to_mermaid(:order, :DairyFreeOrder), "i_oats"
    assert_includes before.explain(:order, :DairyFreeOrder), ":oats"
    w[:latte].ingredients = [:milk]
    w[:latte].open_property!(:ingredients)
    after = w.reason
    assert_equal [:dairy_free_menu], before.diff(after)[:order].removed_methods
    assert_includes after.explain_not(:order, :DairyFreeOrder), ":milk"
    assert_includes after.explain_not(:order, :DairyFreeOrder), "反例"
    refute_includes after.to_mermaid(:order, :PlantOption), "反例"
    assert_same before[:oats], before[:order].items.last.ingredients.first
    assert_respond_to before[:order], :dairy_free_menu
  end

  def test_empty_lists_do_not_create_values_and_unregistered_values_stay_unknown
    w = Cafe.new_world
    order = w.individual(:order, type: :Order)
    order.close_property!(:items)
    empty = w.reason
    assert_kind_of Cafe::DairyFreeOrder, empty[:order]
    refute_kind_of Cafe::PlantOption, empty[:order]
    order.items = [:tea]
    assert_includes w.reason.explain_not(:order, :DairyFreeOrder), "未登録"
    tea = w.individual(:tea)
    tea.close_property!(:ingredients)
    snap = w.reason
    assert_kind_of Cafe::PlantOption, snap[:order]
    assert_kind_of Cafe::DairyFreeOrder, snap[:order]
    refute_kind_of Cafe::Product, snap[:tea]
    refute_respond_to snap[:tea], :ingredients
    assert_empty Array(snap.property_value(:tea, :ingredients))
    tea.ingredients = [:unknown]
    assert_includes w.reason.explain_not(:order, :PlantOption), "未登録"
    w.individual(:unknown)
    refute_kind_of Cafe::PlantOption, w.reason[:order]
    refute_includes w.reason.explain_not(:order, :DairyFreeOrder), "反例"
    w[:unknown].assert_type!(:Plant)
    assert_kind_of Cafe::PlantOption, w.reason[:order]
    order.retract_type!(:Order)
    refute_kind_of Cafe::PlantOption, w.reason[:order]
  end

  def test_open_universal_propagates_exclusion_to_two_levels_and_detects_conflict
    w = Cafe.new_world
    w.individual(:order, type: :DairyFreeOrder).items = [:tea]
    w.individual(:tea).ingredients = [:leaf]
    w.individual(:leaf)
    w.individual(:other, type: :Order) do |order|
      order.items = [:tea]
      order.close_property!(:items)
    end
    before = w.reason
    assert before.disjoint_from?(:leaf, :Dairy)
    assert_kind_of Cafe::DairyFreeOrder, before[:other]
    refute_kind_of Cafe::PlantOption, before[:other]
    assert_equal :nested_all, before.exclusion_proof(:leaf, :Dairy).premises.first.kind
    assert_includes before.explain(:other, :DairyFreeOrder), ":order"
    refute_includes before.to_mermaid(:other, :DairyFreeOrder), "未閉鎖"
    assert_equal w.to_turtle, before.to_turtle
    assert before.diff(Cafe.world_from_turtle(before.facts_to_turtle).reason).empty?
    assert before.sparql("ASK { :other a :DairyFreeOrder }")
    refute before.sparql("ASK { :other a :DairyFreeOrder }", inferred: false)
    w[:leaf].assert_type!(:Dairy)
    assert_raises(Onto::InconsistencyError) { w.reason }
    w[:order].retract_type!(:DairyFreeOrder)
    refute_kind_of Cafe::DairyFreeOrder, w.reason[:other]
    assert before.disjoint_from?(:leaf, :Dairy)
  end

  def test_only_possible_witness_gets_the_universal_without_closing_its_values
    w = Cafe.new_world
    order = w.individual(:order, type: :PlantOption)
    order.items = [:a, :b]
    w.individual(:a).ingredients = [:leaf]
    w.individual(:leaf)
    w.individual(:b).ingredients = [:milk]
    w.individual(:milk)
    order.close_property!(:items)
    refute_kind_of Cafe::Plant, w.reason[:leaf]
    w[:milk].assert_type!(:Dairy)
    snap = w.reason
    assert_kind_of Cafe::Plant, snap[:leaf]
    refute_kind_of Cafe::Plant, snap[:milk]
    assert_includes snap.explain(:leaf, :Plant), ":order"
    assert_includes snap.explain(:leaf, :Plant), ":b"
    assert snap.different?(:a, :b)
    w[:leaf].assert_type!(:Dairy)
    assert_raises(Onto::InconsistencyError) { w.reason }
    order.open_property!(:items)
    refute_kind_of Cafe::Plant, w.reason[:leaf]
    assert_kind_of Cafe::PlantOption, w.reason[:order]
    order.retract_type!(:PlantOption)
    order.assert_type!(:Order)
    assert_includes w.reason.explain_not(:order, :PlantOption), "未確定"
    refute_includes w.reason.explain_not(:order, :PlantOption), "反例"
    order.close_property!(:items)
    assert_includes w.reason.explain_not(:order, :PlantOption), "全候補"
    assert_kind_of Cafe::Plant, snap[:leaf]
  end

  def test_aliases_share_universal_guarantees_without_inventing_domain_or_values
    w = Cafe.new_world
    w.individual(:order, type: :PlantOption) do |order|
      order.items = [:a, :b]
      order.close_property!(:items)
    end
    w.individual(:a)
    w.individual(:b)
    w.individual(:other, type: :Order).items = [:b]
    refute_kind_of Cafe::PlantOption, w.reason[:other]
    w.assert_same!(:a, :b)
    before = w.reason
    assert_kind_of Cafe::PlantOption, before[:other]
    assert_includes before.explain(:other, :PlantOption), "同一"
    refute_kind_of Cafe::Product, before[:a]
    refute_respond_to before[:b], :ingredients
    assert_empty Array(before.property_value(:b, :ingredients))
    assert_equal 4, before.individuals.size
    w.retract_same!(:a, :b)
    refute_kind_of Cafe::PlantOption, w.reason[:other]
  end

  def test_only_values_shared_by_every_remaining_candidate_are_forced
    w = Cafe.new_world
    order = w.individual(:order, type: :PlantOption)
    order.items = [:tea, :latte, :other]
    w.individual(:tea).ingredients = [:x, :shared]
    w.individual(:latte).ingredients = [:shared, :y]
    [:x, :y, :shared].each { |id| w.individual(id) }
    order.close_property!(:items)
    refute_kind_of Cafe::Plant, w.reason[:shared]
    w.individual(:other).ingredients = [:milk]
    w.individual(:milk)
    refute_kind_of Cafe::Plant, w.reason[:shared]
    w[:milk].assert_type!(:Dairy)
    snap = w.reason
    assert_kind_of Cafe::Plant, snap[:shared]
    assert snap.disjoint_from?(:shared, :Dairy)
    [:x, :y].each { |id| refute_kind_of Cafe::Plant, snap[id] }
    assert_equal :common_value, snap.evidence(:shared, :Plant).premises.first.kind
    text = snap.explain(:shared, :Plant)
    %w[:order :tea :latte :other :shared].each { |name| assert_includes text, name }
    refute_includes text, "#<"
    order.open_property!(:items)
    refute_kind_of Cafe::Plant, w.reason[:shared]
    order.close_property!(:items)
    w[:tea].ingredients = [:x]
    refute_kind_of Cafe::Plant, w.reason[:shared]
    assert_kind_of Cafe::Plant, snap[:shared]
  end

  def test_anonymous_universal_applies_to_new_edges_and_constrains_existence
    schema = Onto.define(prefix: "urn:negative:") do
      concept :Order do
        property :items, multiple: true
        property :ingredients, multiple: true
        sub_class_of all_values_from(:items, is_a: all_values_from(:ingredients, not_a: :Milk))
      end
      concept(:Plain) { equivalent_to all_values_from(:ingredients, not_a: :Milk) }
      concept(:NeedsMilk) { sub_class_of some_values_from(:ingredients, is_a: :Milk) }
      concept(:Recipe) { sub_class_of has_value(:ingredients, :x) }
      concept :Milk
    end
    w = schema.new_world
    w.individual(:order, type: :Order).items = [:tea]
    w.individual(:tea)
    w.individual(:x)
    first = w.reason
    assert_kind_of schema::Plain, first[:tea]
    assert_nil first.property_value(:tea, :ingredients)
    assert_includes first.explain(:tea, :Plain), ":order"
    w[:tea].assert_type!(:NeedsMilk)
    assert_raises(Onto::InconsistencyError) { w.reason }
    w[:tea].retract_type!(:NeedsMilk)
    w[:tea].assert_type!(:Recipe)
    snap = w.reason
    assert snap.disjoint_from?(:x, :Milk)
    assert_includes snap.exclusion_proof(:x, :Milk).to_text, "has_value"
    refute first.disjoint_from?(:x, :Milk)
  end

  def test_shared_negative_and_nested_guarantees_do_not_pick_a_witness
    schema = Onto.define(prefix: "urn:shared:") do
      concept :Order do
        property :items, multiple: true
        property :ingredients, multiple: true
        property :sources, multiple: true
        sub_class_of some_values_from(:items, is_a: all_values_from(:ingredients, not_a: :Milk))
        sub_class_of some_values_from(:items, is_a: all_values_from(:ingredients, is_a:
          all_values_from(:sources, is_a: union_of(:A, :B))))
      end
      concept :Milk
      concept(:A) { disjoint_with :B }
      concept :B
      concept(:NotA) { sub_class_of complement_of(:A) }
    end
    w = schema.new_world
    w.individual(:order, type: :Order) do |order|
      order.items = [:a, :b]
      order.close_property!(:items)
    end
    w.individual(:a).ingredients = [:shared, :extra]
    w.individual(:b).ingredients = [:shared]
    w.individual(:extra)
    w.individual(:shared).sources = [:origin]
    w.individual(:origin, type: :NotA)
    snap = w.reason
    assert snap.disjoint_from?(:shared, :Milk)
    refute snap.disjoint_from?(:extra, :Milk)
    assert_kind_of schema::B, snap[:origin]
    assert_includes snap.explain(:origin, :B), "全候補"
    refute snap.same_as?(:a, :b)
    w[:shared].assert_type!(:Milk)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_schema_validation_turtle_and_structural_comparison
    build = lambda do |mode|
      Onto.define(prefix: "urn:inner:") do
        concept :Box do
          property :items
          property :contents
          property :price, type: :integer
          expression = case mode
                       when :positive then all_values_from(:contents, is_a: :Thing)
                       when :negative then all_values_from(:contents, not_a: :Thing)
                       when :complement then all_values_from(:contents, is_a: complement_of(:Thing))
                       when :bad_prop then all_values_from(:missing, is_a: :Thing)
                       when :literal then all_values_from(:price, is_a: :Thing)
                       when :bad_class then all_values_from(:contents, not_a: :Missing)
                       when :some then some_values_from(:contents, is_a: :Thing)
                       end
          equivalent_to some_values_from(:items, is_a: expression)
        end
        concept :Thing
      end
    end
    schema = build.call(:negative)
    assert_includes schema.to_turtle, "owl:someValuesFrom [ a owl:Restriction ; owl:onProperty :contents ; owl:allValuesFrom [ a owl:Class ; owl:complementOf :Thing ]"
    assert_includes Cafe.to_turtle, "owl:allValuesFrom [ a owl:Restriction ; owl:onProperty :ingredients ; owl:allValuesFrom"
    assert schema.diff(build.call(:complement)).empty?
    [:some, :positive].each do |mode|
      assert_equal [:reasoning], schema.diff(build.call(mode)).changes.map(&:impact)
    end
    [:bad_prop, :literal, :bad_class].each { |mode| assert_raises(ArgumentError) { build.call(mode) } }
  end

  def test_universals_narrow_the_property_but_widen_the_value_type
    schema = Onto.define(prefix: "urn:guarantee:") do
      concept :Source do
        property :items, multiple: true
        property :main, sub_property_of: :items
        sub_class_of all_values_from(:items, is_a: :Child)
      end
      concept(:Child) { sub_class_of :Base }
      concept :Base
      concept(:AnyBase) { equivalent_to all_values_from(:items, is_a: :Base) }
      concept(:MainBase) { equivalent_to all_values_from(:main, is_a: :Base) }
      concept(:OnlyChildren) { equivalent_to all_values_from(:items, is_a: :Child) }
    end
    w = schema.new_world
    w.individual(:source, type: :Source)
    w.individual(:limited, type: :MainBase)
    w.individual(:general, type: :AnyBase)
    snap = w.reason
    assert_kind_of schema::MainBase, snap[:source]
    assert_kind_of schema::AnyBase, snap[:source]
    assert_kind_of schema::OnlyChildren, snap[:source]
    assert_nil snap[:source].main
    assert_includes snap.explain(:source, :MainBase), ":Source"
    refute_includes snap.explain(:source, :MainBase), "閉鎖済み"
    refute_kind_of schema::AnyBase, snap[:limited]
    refute_kind_of schema::OnlyChildren, snap[:general]
  end

  def test_deep_mixed_path_rechecks_the_root_when_the_leaf_type_changes
    schema = Onto.define(prefix: "urn:path:") do
      concept :Root do
        property :link, multiple: true
        property :marker, type: :integer
        equivalent_to some_values_from(:link, is_a: all_values_from(:link, is_a:
          some_values_from(:link, is_a: all_values_from(:link, is_a: union_of(:A, :B)))))
      end
      concept(:A) { equivalent_to has_value(:marker, 1) }
      concept :B
    end
    [[:root, :a, :b, :c, :leaf], [:leaf, :c, :b, :a, :root]].each do |ids|
      w = schema.new_world
      ids.each { |id| w.individual(id) }
      w[:root].link = [:a]
      w[:a].link = [:b]
      w[:a].close_property!(:link)
      w[:b].link = [:c]
      w[:c].link = [:leaf]
      w[:c].close_property!(:link)
      w[:leaf].marker = 1
      snap = w.reason
      assert_kind_of schema::Root, snap[:root]
      assert_includes snap.explain(:root, :Root), ":leaf"
      assert_includes snap.to_mermaid(:root, :Root), "i_leaf"
      w[:leaf].marker = 0
      refute_kind_of schema::Root, w.reason[:root]
    end
  end
end
