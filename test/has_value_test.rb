# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/catalog"

class HasValueTest < Minitest::Test
  Schema = Onto.define(prefix: "https://example.org/values#") do
    concept :Local do
      sub_class_of :Product
      equivalent_to has_value(:source, :farm)
      def origin_badge = "地元"
    end
    concept :FreeSample do
      sub_class_of :Product
      equivalent_to has_value(:price, 0)
      equivalent_to has_value(:paid, false)
    end
    concept :Beverage do
      equivalent_to has_value(:categories, :Drink, include_narrower: true)
    end
    concept :CoffeeOnly do
      equivalent_to has_value(:categories, :Coffee)
    end
    concept :Product do
      property :source, multiple: true, inverse_of: :supplies
      property :supplies, multiple: true
      property :price, type: :integer
      property :paid, type: :boolean, multiple: false
      property :categories, vocabulary: :Terms, multiple: true
    end
    concept :Farm do
      disjoint_with :Factory
    end
    concept :Factory
    vocabulary :Terms do
      term(:Latte) { broader :Coffee }
      term(:Coffee) { broader :Drink }
      term(:Drink) { related :Cup }
      term :Cup
    end
  end

  def setup
    @world = Schema.new_world
    @item = @world.individual(:item, type: :Product)
  end

  def test_inverse_and_ancestry_are_evidence_and_editing_retracts_behavior
    farm = @world.individual(:farm, type: :Farm)
    farm.supplies = :item
    before = @world.reason
    assert_equal "地元", before[:item].origin_badge
    assert_equal :inverse, before.evidence(:item, :Local).premises.last.premises.first.kind
    assert_includes before.explain_method(:item, :origin_badge), "逆関係"
    assert_includes before.to_mermaid(:item, :Local), '"inferred"'
    assert_includes before.to_turtle, "owl:onProperty :source ; owl:hasValue :farm"
    refute_includes before.to_turtle, ":item :source :farm"
    farm.supplies = []
    assert_includes before.diff(@world.reason)[:item].removed_methods, :origin_badge
    assert_equal "地元", before[:item].origin_badge
  end

  def test_a_known_id_needs_no_type_but_parent_is_required
    record = @world.individual(:unknown)
    record.source = :farm
    before = @world.reason
    assert_equal [before[:unknown]], before.subjects(:source, :farm)
    refute_kind_of Schema::Local, before[:unknown]
    refute_includes before.to_mermaid(:unknown, :Local), '"inferred"'
    record.assert_type!(:Product)
    assert_kind_of Schema::Local, @world.reason[:unknown]
  end

  def test_closed_candidates_are_not_automatically_different
    @item.source = [:a, :b]
    @item.close_property!(:source)
    @world.assert_different!(:a, :farm)
    assert_includes @world.reason.explain_not(:item, :Local), "未確定"
    @item.assert_type!(:Local)
    assert @world.reason[:item].origin_badge
    @world.assert_different!(:b, :farm)
    error = assert_raises(Onto::InconsistencyError) { @world.reason }
    assert_includes error.message, "別個体"
    @item.retract_type!(:Local)
    snap = @world.reason
    assert_includes snap.explain_not(:item, :Local), "反例"
    assert_includes snap.to_mermaid(:item, :Local), "別個体"
    @item.open_property!(:source)
    assert_includes @world.reason.explain_not(:item, :Local), "未確定"
  end

  def test_closed_empty_or_disjoint_target_is_a_counterexample
    @item.close_property!(:source)
    assert_includes @world.reason.explain_not(:item, :Local), "空の値集合"
    @item.assert_type!(:Local)
    assert_raises(Onto::InconsistencyError) { @world.reason }
    @item.source = :factory
    @world.individual(:farm, type: :Farm)
    @world.individual(:factory, type: :Factory)
    assert_raises(Onto::InconsistencyError) { @world.reason }
  end

  def test_false_is_a_value_and_all_conditions_are_required
    @item.price = 0
    refute_kind_of Schema::FreeSample, @world.reason[:item]
    @item.paid = true
    before = @world.reason
    refute_includes before.to_mermaid(:item, :FreeSample), '"inferred"'
    assert_includes before.explain_not(:item, :FreeSample), "false"
    @item.paid = false
    snap = @world.reason
    assert_kind_of Schema::FreeSample, snap[:item]
    assert_equal [snap[:item]], snap.subjects(:paid, false)
    assert_equal false, snap.evidence(:item, :FreeSample).premises.last.object
    assert_includes snap.to_turtle, "owl:hasValue false"
    assert_includes snap.to_turtle, "owl:hasValue 0"
    assert_includes snap.explain(:item, :FreeSample), "false"
    @item.price = 1
    refute_kind_of Schema::FreeSample, @world.reason[:item]
  end

  def test_exact_and_recursive_term_matching_agree_with_search
    @item.categories = [:Cup, :Latte, :Latte]
    snapshot = @world.reason
    root = Schema.vocabulary(:Terms)[:Drink]
    assert_empty snapshot.subjects(:categories, root)
    assert_empty snapshot.instances_of(:CoffeeOnly)
    assert_equal [snapshot[:item]], snapshot.instances_of(:Beverage)
    assert_equal snapshot.instances_of(:Beverage), snapshot.subjects(:categories, root, include_narrower: true)
    proof = snapshot.evidence(:item, :Beverage).premises.first
    assert_equal [:value, :broader, :broader], proof.premises.map(&:kind)
    assert_includes proof.to_text, ":Coffee の上位語は :Drink"
    assert_includes snapshot.to_mermaid(:item, :Beverage), ":Latte → :Coffee → :Drink"
    assert_includes snapshot.to_turtle, "owl:hasValue <#{Schema.vocabulary(:Terms)[:Coffee].iri}>"
    assert_includes snapshot.to_turtle, "owl:someValuesFrom [ a owl:Class ; owl:oneOf ( <#{root.iri}>"
    @item.categories = :Cup
    refute_kind_of Schema::Beverage, @world.reason[:item]
    @item.categories = :Drink
    assert_kind_of Schema::Beverage, @world.reason[:item]
    @item.categories = :Coffee
    assert_kind_of Schema::CoffeeOnly, @world.reason[:item]
  end

  def test_multiple_parents_give_one_shortest_path_and_one_hit
    schema = Onto.define(prefix: "urn:tags:") do
      vocabulary :Tags do
        term(:Leaf) { broader :Branch; broader :Root }
        term(:Branch) { broader :Root }
        term :Root
      end
      concept(:Item) { property :tag, vocabulary: :Tags }
      concept(:Tagged) { equivalent_to has_value(:tag, :Root, include_narrower: true) }
    end
    world = schema.new_world
    world.individual(:i, type: :Item).tag = :Leaf
    snap = world.reason
    assert_equal [snap[:i]], snap.subjects(:tag, :Root, include_narrower: true)
    assert_equal [:value, :broader], snap.evidence(:i, :Tagged).premises.first.premises.map(&:kind)
    assert_includes snap.to_mermaid(:i, :Tagged), ":Leaf → :Root"
  end

  def test_catalog_reasons_without_mutating_assertions_or_previous_results
    world = CatalogDemo.new_world
    before = world.reason
    assert_equal "コーヒー商品", before[:latte].coffee_label
    assert before.sparql("ASK { :latte a :CoffeeProduct }")
    refute before.sparql("ASK { :latte a :CoffeeProduct }", inferred: false)
    refute_includes before.facts_to_turtle, "CoffeeProduct"
    after_import = world.schema.world_from_turtle(before.facts_to_turtle).reason
    assert before.diff(after_import).empty?
    world[:latte].category = :Roasting
    after = world.reason
    assert_includes before.diff(after)[:latte].removed_methods, :coffee_label
    refute_respond_to after[:latte], :coffee_label
    assert_includes after.explain_not(:latte, :CoffeeProduct), "下位語"
    assert_equal "コーヒー商品", before[:latte].coffee_label
  end

  def test_strings_are_copied_and_escaped
    text = String.new("a\"b|c\n<d>")
    schema = Onto.define(prefix: "urn:s:") do
      concept(:Tagged) { equivalent_to has_value(:tag, text) }
      concept(:Item) { property :tag, type: :string }
    end
    world = schema.new_world
    world.individual(:i, type: :Item).tag = text
    text.clear
    snapshot = world.reason
    assert_kind_of schema::Tagged, snapshot[:i]
    graph = snapshot.to_mermaid(:i, :Tagged)
    assert_includes graph, "#quot;"
    assert_includes graph, "#124;"
    refute_includes graph, "<d>"
    assert snapshot.sparql("ASK { :Tagged owl:equivalentClass [ owl:hasValue ?v ] . :i :tag ?v }")
  end

  def test_invalid_values_and_options_are_rejected_during_schema_definition
    [[:price, nil, false], [:price, [0], false], [:price, "0", false],
     [:price, 0, true], [:price, 0, :yes], [:missing, 0, false], [:tag, :Other, true]].each do |prop, value, flag|
      assert_raises(ArgumentError) do
        Onto.define(prefix: "urn:t:") do
          vocabulary(:V) { term :X }
          concept :Item do
            property :price, type: :integer
            property :tag, vocabulary: :V
            equivalent_to has_value(prop, value, include_narrower: flag)
          end
        end
      end
    end
    assert_raises(ArgumentError) { @world.reason.subjects(:source, :farm, include_narrower: true) }
  end
end
