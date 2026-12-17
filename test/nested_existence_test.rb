# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/roasts"

class NestedExistenceTest < Minitest::Test
  Cafe = RoastsDemo::Cafe

  def test_two_edges_in_one_proof_and_selective_retraction
    w = RoastsDemo.new_world
    open = w.reason
    assert_equal "地元産の豆を使った商品あり", open[:order].origin_badge
    refute_respond_to open[:order], :local_menu
    proof = open.evidence(:order, :LocalOrder).premises.last
    assert_equal [:some_values_from, :beans, :LocalBean], proof.object
    assert proof.object.frozen?
    assert_equal :latte, proof.premises.first.object
    assert_equal :local, proof.premises.first.premises.last.premises.first.object
    assert_includes proof.to_text, ":beans"
    assert_includes proof.to_mermaid, "LocalBean"
    refute_includes proof.to_text, "#<"
    diagram = open.to_mermaid(:order, :LocalOrder)
    assert_includes diagram, "i_latte"
    assert_includes diagram, "i_local"
    assert_equal 1, diagram.scan('"inferred"').size
    w[:order].close_property!(:items)
    before = w.reason
    assert_equal "全商品に地元産の豆を使用", before[:order].local_menu
    assert_includes before.to_mermaid(:order, :AllLocalOrder), ":beans"
    w[:mocha].beans = [:imported]
    after = w.reason
    assert_equal [:local_menu], before.diff(after)[:order].removed_methods
    assert_includes after.explain_not(:order, :AllLocalOrder), "未確定"
    refute_includes after.to_mermaid(:order, :AllLocalOrder), '"inferred"'
    w[:mocha].close_property!(:beans)
    assert_includes w.reason.explain_not(:order, :AllLocalOrder), "反例"
    refute_includes w.reason.to_mermaid(:order, :LocalOrder), "反例"
    assert_same before[:local], before[:order].items.last.beans.first
    assert_respond_to before[:order], :local_menu
  end

  def test_unknown_and_counterexample_depend_on_both_levels
    w = Cafe.new_world
    order = w.individual(:order, type: :Order)
    order.items = [:product]
    order.close_property!(:items)
    assert_includes w.reason.explain_not(:order, :LocalOrder), "未登録"
    product = w.individual(:product)
    product.beans = [:unknown]
    product.close_property!(:beans)
    refute_includes w.reason.explain_not(:order, :LocalOrder), "反例"
    w.individual(:unknown, type: :ImportedBean)
    snap = w.reason
    assert_includes snap.explain_not(:order, :LocalOrder), "反例"
    assert_includes snap.explain_not(:order, :LocalOrder), ":product"
    assert_includes snap.to_mermaid(:order, :LocalOrder), ":beans"
    order.open_property!(:items)
    refute_includes w.reason.explain_not(:order, :LocalOrder), "反例"
    order.assert_type!(:LocalOrder)
    assert_kind_of Cafe::LocalOrder, w.reason[:order]
    order.close_property!(:items)
    assert_raises(Onto::InconsistencyError) { w.reason }
    order.retract_type!(:LocalOrder)
    order.items = []
    assert_kind_of Cafe::AllLocalOrder, w.reason[:order]
    refute_kind_of Cafe::LocalOrder, w.reason[:order]
  end

  def test_unique_candidate_can_impose_a_second_requirement_without_making_up_a_value
    w = Cafe.new_world
    order = w.individual(:order, type: :LocalOrder)
    order.items = [:a, :b]
    order.close_property!(:items)
    a = w.individual(:a)
    b = w.individual(:b)
    refute_kind_of Cafe::Product, w.reason[:a]
    b.close_property!(:beans)
    forced = w.reason
    assert_kind_of Cafe::Product, forced[:a]
    assert_nil forced[:a].beans
    assert_includes forced.explain(:a, :Product), ":LocalOrder"
    assert_includes forced.explain(:a, :Product), ":b"
    assert_equal [:order, :a, :b], forced.individuals.keys
    a.beans = [:x]
    w.individual(:x)
    refute_kind_of Cafe::LocalBean, w.reason[:x]
    a.close_property!(:beans)
    snap = w.reason
    assert_kind_of Cafe::LocalBean, snap[:x]
    assert_includes snap.explain(:x, :LocalBean), ":order"
    assert snap.sparql("ASK { :x a :LocalBean }")
    refute snap.sparql("ASK { :x a :LocalBean }", inferred: false)
    assert_equal w.to_turtle, snap.to_turtle
    assert snap.diff(Cafe.world_from_turtle(snap.facts_to_turtle).reason).empty?
    b.open_property!(:beans)
    refute_kind_of Cafe::LocalBean, w.reason[:x]
    assert_kind_of Cafe::LocalBean, snap[:x]
  end

  def test_all_requires_each_known_reference_without_requiring_an_outer_value
    w = Cafe.new_world
    order = w.individual(:order, type: :AllLocalOrder)
    refute_kind_of Cafe::LocalOrder, w.reason[:order]
    order.items = [:a, :b]
    a = w.individual(:a)
    b = w.individual(:b)
    snap = w.reason
    assert_kind_of Cafe::LocalOrder, snap[:order]
    assert_kind_of Cafe::Product, snap[:a]
    assert_kind_of Cafe::Product, snap[:b]
    assert_nil snap[:b].beans
    assert_includes snap.explain(:order, :LocalOrder), "AllLocalOrder"
    assert_includes snap.to_mermaid(:order, :LocalOrder), "LocalBean"
    refute_includes snap.to_mermaid(:order, :LocalOrder), "#<"
    b.close_property!(:beans)
    assert_raises(Onto::InconsistencyError) { w.reason }
    b.open_property!(:beans)
    a.beans = [:unknown]
    a.close_property!(:beans)
    assert_kind_of Cafe::LocalOrder, w.reason[:order]
  end

  def test_named_requirement_implies_domain_without_an_identified_value
    schema = Onto.define(prefix: "urn:domain:") do
      concept(:Product) { property :beans, multiple: true, domain: :Product }
      concept(:Local) { sub_class_of some_values_from(:beans, is_a: :Bean) }
      concept(:Other) { disjoint_with :Product }
      concept :Bean
    end
    w = schema.new_world
    w.individual(:item, type: :Local)
    before = w.reason
    assert_kind_of schema::Product, before[:item]
    assert_includes before.explain(:item, :Product), ":Local"
    assert_nil before[:item].beans
    assert_equal [:item], before.individuals.keys
    w[:item].assert_type!(:Other)
    assert_raises(Onto::InconsistencyError) { w.reason }
    w[:item].retract_type!(:Local)
    refute_kind_of schema::Product, w.reason[:item]
    assert_kind_of schema::Product, before[:item]
  end

  def test_three_steps_recheck_the_root_when_only_the_leaf_type_changes
    schema = Onto.define(prefix: "urn:deep:") do
      concept :Selected do
        equivalent_to some_values_from(:items, is_a:
          some_values_from(:beans, is_a: some_values_from(:origin, is_a: union_of(:North, :South))))
      end
      concept :Qualified do
        equivalent_to all_values_from(:items, is_a:
          some_values_from(:beans, is_a: some_values_from(:origin, is_a: complement_of(:Far))))
      end
      concept :Link do
        property :items
        property :beans
        property :origin
        property :code, type: :integer
      end
      concept :North do
        equivalent_to has_value(:code, 1)
        disjoint_with :Far
      end
      concept :South
      concept :Far
    end
    ids = [:root, :drink, :bean, :farm]
    [ids, ids.reverse].each do |order|
      w = schema.new_world
      order.each { |id| w.individual(id, type: :Link) }
      w[:root].items = :drink
      w[:root].close_property!(:items)
      w[:drink].beans = :bean
      w[:bean].origin = :farm
      w[:farm].code = 1
      snap = w.reason
      assert_kind_of schema::Selected, snap[:root]
      assert_kind_of schema::Qualified, snap[:root]
      assert_equal [:Link], snap[:drink].all_types.to_a
      assert_includes snap.explain(:root, :Selected), ":farm"
      assert_includes snap.to_mermaid(:root, :Qualified), ":origin"
      assert_includes snap.to_turtle, "owl:unionOf ( :North :South )"
      assert snap.to_rdf_graph.count.positive?
      w[:farm].code = 0
      refute_kind_of schema::Selected, w.reason[:root]
      refute_kind_of schema::Qualified, w.reason[:root]
    end
  end

  def test_aliases_share_a_nested_guarantee_and_retraction
    schema = Onto.define(prefix: "urn:alias:") do
      concept :Box do
        property :items, multiple: true
        property :beans, multiple: true
        sub_class_of some_values_from(:items, is_a: some_values_from(:beans, is_a: :Coffee))
      end
      concept(:HasCoffee) { equivalent_to some_values_from(:beans, is_a: :Coffee) }
      concept(:OneBean) { equivalent_to min_cardinality(:beans, 1, is_a: :Coffee) }
      concept(:Forbid) { sub_class_of max_cardinality(:beans, 0, is_a: :Coffee) }
      concept :Coffee
    end
    w = schema.new_world
    w.individual(:box, type: :Box) do |r|
      r.items = [:a, :b]
      r.close_property!(:items)
    end
    w.individual(:a)
    w.individual(:b)
    w.assert_same!(:a, :b)
    snap = w.reason
    [:a, :b].each do |id|
      assert_kind_of schema::HasCoffee, snap[id]
      assert_kind_of schema::OneBean, snap[id]
      assert_includes snap.to_mermaid(id, :OneBean), "Coffee"
    end
    assert_includes snap.explain(:b, :HasCoffee), "同一"
    w[:b].assert_type!(:Forbid)
    assert_raises(Onto::InconsistencyError) { w.reason }
    w[:b].retract_type!(:Forbid)
    w.retract_same!(:a, :b)
    refute_kind_of schema::HasCoffee, w.reason[:a]
    refute_kind_of schema::OneBean, w.reason[:b]
  end

  def test_cycles_have_finite_paths_and_anonymous_guarantees_follow_subproperties
    schema = Onto.define(prefix: "urn:cycle:") do
      concept :Route do
        property :link
        property :main, sub_property_of: :link
        sub_class_of some_values_from(:main, is_a: some_values_from(:main, is_a: :Child))
      end
      concept(:TwoSteps) { equivalent_to some_values_from(:link, is_a: some_values_from(:link, is_a: :Base)) }
      concept(:Base)
      concept(:Child) { sub_class_of :Base }
    end
    w = schema.new_world
    w.individual(:x, type: :Route)
    w.individual(:y).link = :y
    snap = w.reason
    assert_kind_of schema::TwoSteps, snap[:x]
    assert_nil snap[:x].link
    refute_kind_of schema::TwoSteps, snap[:y]
    w[:y].assert_type!(:Base)
    assert_kind_of schema::TwoSteps, w.reason[:y]
    w[:x].main = :x
    w[:x].close_property!(:main)
    assert_kind_of schema::Child, w.reason[:x]
  end

  def test_turtle_schema_keys_and_unsupported_nesting
    build = lambda do |inner, leaf, method|
      Onto.define(prefix: "urn:valid:") do
        concept :Box do
          property :items
          property :beans
          property :seeds
          property :price, type: :integer
          nested = some_values_from(inner, is_a: leaf)
          equivalent_to public_send(method, :items, is_a: nested)
        end
        concept :Coffee
      end
    end
    [:some_values_from, :all_values_from].each do |method|
      schema = build.call(:beans, :Coffee, method)
      assert_includes schema.to_turtle, "owl:onProperty :items ; owl:#{method == :some_values_from ? 'some' : 'all'}ValuesFrom [ a owl:Restriction ; owl:onProperty :beans ; owl:someValuesFrom :Coffee ]"
      assert schema.diff(build.call(:beans, :Coffee, method)).empty?
      assert_equal [:reasoning], schema.diff(build.call(:seeds, :Coffee, method)).changes.map(&:impact)
      [[:missing, :Coffee], [:price, :Coffee], [:beans, :Missing]].each do |prop, leaf|
        assert_raises(ArgumentError) { build.call(prop, leaf, method) }
      end
    end
    recursive = Onto.define(prefix: "urn:recursive:") do
      concept :Box do
        property :items
        equivalent_to min_cardinality(:items, 1, is_a: some_values_from(:items, is_a: :Box))
      end
    end
    world = recursive.new_world
    world.individual(:a).items = [:b]
    world.individual(:b).items = [:a]
    assert_equal :unknown, world.reason.classify(:a, :Box)
    world[:a].assert_type!(:Box)
    assert_equal :entailed, world.reason.classify(:a, :Box)
    world[:a].retract_type!(:Box)
    world[:b].items = []
    world[:b].close_property!(:items)
    world[:a].close_property!(:items)
    assert_equal :refuted, world.reason.classify(:a, :Box)
  end
end
