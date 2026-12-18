# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/classification"

class DataCardinalityTest < Minitest::Test
  Menu = ClassificationDemo::Menu

  def test_open_world_counts_distinct_values_and_preserves_sources
    w = Menu.new_world
    w.source(:catalog, name: "Menu")
    item = w.individual(:coffee)
    item.set!(:price, 480, source: :catalog)
    item.label = ["Coffee", "Coffee"]
    before = w.reason
    assert_equal "480 円", before[:coffee].price_tag
    assert_equal [:catalog], before.method_evidence(:coffee, :price_tag).sources
    assert_includes before.explain(:coffee, :Priced), "functional"
    assert_includes before.to_mermaid(:coffee, :Priced), "inferred"
    assert_equal :refuted, before.classify_value(:coffee, :price, 500)
    assert_equal :unknown, before.classify(:coffee, :SingleLabel)
    assert_equal :unknown, before.classify(:coffee, :Multilingual)
    assert_includes before.explain_not(:coffee, :SingleLabel), "上限"
    item.label = ["Coffee", "珈琲"]
    item.price = nil
    after = w.reason(previous: before)
    assert_equal :entailed, after.classify(:coffee, :Multilingual)
    assert_equal :refuted, after.classify(:coffee, :SingleLabel)
    assert_equal :unknown, after.classify(:coffee, :Priced)
    refute_respond_to after[:coffee], :price_tag
    assert_equal "480 円", before[:coffee].price_tag
    assert_equal :entailed, Menu.subsumption(:Cheap, :Priced)
  end

  def test_functional_literals_conflict_after_identity_and_never_become_individuals
    w = Menu.new_world
    w.individual(:a).price = 480
    w.individual(:b).price = 500
    w.assert_same!(:a, :b)
    error = assert_raises(Onto::InconsistencyError) { w.reason }
    conflict = error.conflicts.find { |c| c.kind == :functional }
    assert_includes conflict.to_text, "500"
    assert_includes conflict.to_mermaid, "480"
    w[:b].price = 480
    assert_equal 480, w.reason[:b].price
  end

  def test_bounds_apply_to_unknown_values_and_finite_datatypes
    s = Onto.define(prefix: "urn:bounds:") do
      concept(:Product) do
        property :flag, type: :boolean
        property :code, type: :string, functional: true
        property :price, type: :integer, domain: :Product
      end
      concept(:FlagPair) { equivalent_to data_exact_cardinality(:flag, 2) }
      concept(:ThreeFlags) { sub_class_of data_min_cardinality(:flag, 3) }
      concept(:One) { equivalent_to data_exact_cardinality(:price, 1) }
      concept(:UpToOne) { equivalent_to data_max_cardinality(:price, 1) }
      concept(:NeedsPrice) { sub_class_of data_min_cardinality(:price, 1) }
      concept(:Free) { sub_class_of data_all_values_from(:price, gte: 0, lte: 0) }
      concept(:TwoFree) do
        sub_class_of :Free
        sub_class_of data_min_cardinality(:price, 2)
      end
      concept(:BadCode) do
        sub_class_of data_some_values_from(:code, length: 2)
        sub_class_of data_some_values_from(:code, length: 3)
      end
      concept(:WithCode) { equivalent_to intersection_of(:Product, data_min_cardinality(:code, 1)) }
    end
    assert_equal %i[BadCode ThreeFlags TwoFree], s.unsatisfiable_concepts
    w = s.new_world
    item = w.individual(:item, type: %i[NeedsPrice Free])
    item.flag = [false, true, false]
    item.code = "a"
    snap = w.reason
    assert_equal 0, snap.property_value(:item, :price)
    refute_includes snap.facts_to_turtle, ":item :price 0"
    %i[One UpToOne Product WithCode FlagPair].each { |type| assert_equal :entailed, snap.classify(:item, type) }
    assert_equal :refuted, snap.classify(:item, :ThreeFlags)
    item.assert_type!(:TwoFree)
    assert_raises(Onto::InconsistencyError) { w.reason }
    bad = s.new_world
    bad.individual(:code, type: :BadCode)
    assert_raises(Onto::InconsistencyError) { bad.reason }
  end

  def test_zero_maximum_functional_range_and_exact_without_known_witness
    s = Onto.define(prefix: "urn:bounds:") do
      concept(:Item) { property :n, type: :integer, functional: true }
      concept(:None) { equivalent_to data_max_cardinality(:n, 0) }
      concept(:Exists) { equivalent_to data_min_cardinality(:n, 1) }
      concept(:One) { equivalent_to data_exact_cardinality(:n, 1) }
      concept(:Low) { equivalent_to data_all_values_from(:n, lt: 10) }
      concept(:High) { equivalent_to data_some_values_from(:n, gte: 10) }
      concept(:Mid) do
        sub_class_of data_some_values_from(:n, gt: 8)
        sub_class_of data_some_values_from(:n, lt: 10)
      end
    end
    w = s.new_world
    w.individual(:none, type: :None)
    w.individual(:one, type: :One)
    w.individual(:mid, type: :Mid)
    snap = w.reason
    assert_equal :refuted, snap.classify(:none, :Exists)
    assert_equal :refuted, snap.classify_value(:none, :n, 1)
    assert_equal :entailed, snap.classify(:none, :Low)
    assert_nil snap.property_value(:one, :n)
    assert_equal :entailed, snap.classify(:one, :Exists)
    assert_equal 9, snap.property_value(:mid, :n)
    assert_equal :refuted, snap.classify(:mid, :High)
    assert_equal :entailed, snap.classify(:mid, :Low)
  end

  def test_owl_mapping_and_invalid_declarations
    text = Menu.to_turtle
    assert_includes text, ":price a owl:FunctionalProperty"
    assert_includes text, 'owl:cardinality "1"^^xsd:nonNegativeInteger'
    assert_includes text, 'owl:minCardinality "2"^^xsd:nonNegativeInteger'
    assert_includes text, 'owl:maxCardinality "1"^^xsd:nonNegativeInteger'
    [[:integer, -1], [:string, 1.5], [:object, 0]].each do |type, n|
      assert_raises(ArgumentError) do
        Onto.define(prefix: "urn:bad:") do
          concept(:X) { property :prop, type: type; equivalent_to data_min_cardinality(:prop, n) }
        end
      end
    end
  end
end
