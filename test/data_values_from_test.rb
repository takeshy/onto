# frozen_string_literal: true

require "tmpdir"
require_relative "test_helper"
require_relative "../examples/prices"

class DataValuesFromTest < Minitest::Test
  Menu = PricesDemo::Menu

  def test_one_witness_must_meet_both_bounds_and_edit_retracts_only_its_methods
    w = PricesDemo.new_world
    before = w.reason
    assert_equal "500円未満", before[:latte].price_badge
    assert_kind_of Menu::LunchOffer, before[:latte]
    assert_kind_of Menu::ShortLabel, before[:latte]
    refute_kind_of Menu::LowPricesOnly, before[:latte]
    proof = before.evidence(:latte, :LunchOffer).premises.last
    assert_equal :data_some_values_from, proof.kind
    assert_equal({ gte: 300, lt: 500 }, proof.object)
    assert_equal [480], proof.premises.map(&:object)
    assert proof.object.frozen?
    assert_includes before.explain_method(:latte, :price_badge), "480"
    assert_includes before.to_mermaid(:latte, :LunchOffer), "480"
    assert_includes before.to_mermaid(:latte, :LunchOffer), '"inferred"'
    assert_includes before.explain_not(:latte, :LowPricesOnly), "反例"
    w[:latte].price = [299, 500]
    split = w.reason
    refute_kind_of Menu::LunchOffer, split[:latte]
    assert_includes split.explain_not(:latte, :LunchOffer), "未確定"
    refute_includes split.to_mermaid(:latte, :LunchOffer), '"inferred"'
    w[:latte].price = [550, 500]
    after = w.reason
    refute_respond_to after[:latte], :price_badge
    assert_respond_to after[:latte], :print_label
    assert_equal [:price_badge], before.diff(after)[:latte].removed_methods
    assert_equal [550, 480], before[:latte].price
    assert_equal "500円未満", before[:latte].price_badge
  end

  def test_open_world_and_single_value_shape
    schema = Onto.define(prefix: "urn:price:") do
      concept(:Item) { property :price, type: :integer, multiple: false }
      concept(:Cheap) { equivalent_to data_some_values_from(:price, lt: 500) }
      concept(:Capped) { equivalent_to data_all_values_from(:price, lt: 500) }
      concept(:High) { equivalent_to has_value(:price, 600) }
    end
    w = schema.new_world
    item = w.individual(:item, type: :Item)
    unknown = w.reason
    assert_includes unknown.explain_not(:item, :Cheap), "未入力"
    refute_kind_of schema::Capped, unknown[:item]
    item.price = 499
    snap = w.reason
    assert_kind_of schema::Cheap, snap[:item]
    refute_kind_of schema::Capped, snap[:item]
    item.price = 600
    snap = w.reason
    assert_includes snap.explain_not(:item, :Cheap), "未確定"
    assert_includes snap.explain_not(:item, :Capped), "反例"
    item.assert_type!(:Cheap)
    assert_equal 600, w.reason[:item].price
    item.assert_type!(:Capped)
    assert_raises(Onto::InconsistencyError) { w.reason }
    item.price = nil
    assert_includes w.reason.explain_not(:item, :High), "反例"
    assert_raises(ArgumentError) { item.close_property!(:price) }
  end

  def test_anonymous_existence_implies_domain_and_broader_intervals_without_guessing_a_value
    schema = Onto.define(prefix: "urn:anonymous:") do
      concept(:AboveZero) { equivalent_to data_some_values_from(:price, gt: 0) }
      concept(:Special) { sub_class_of data_some_values_from(:price, gte: 1, lte: 3) }
      concept(:One) { equivalent_to has_value(:price, 1) }
      concept(:Item) { property :price, type: :integer, domain: :Item }
    end
    w = schema.new_world
    w.individual(:a, type: :Special)
    snap = w.reason
    assert_kind_of schema::AboveZero, snap[:a]
    assert_kind_of schema::Item, snap[:a]
    refute_kind_of schema::One, snap[:a]
    assert_nil snap[:a].price
    assert_includes snap.explain(:a, :AboveZero), "Special"
    assert_includes snap.explain(:a, :Item), "domain"
    assert_includes snap.to_mermaid(:a, :AboveZero), "1 以上"
    refute_includes snap.facts_to_turtle, ":a :price"
    w.individual(:b, type: :Item).price = 2
    refute_kind_of schema::Special, w.reason[:b]
  end

  def test_all_does_not_supply_existence_and_two_existentials_may_have_separate_values
    schema = Onto.define(prefix: "urn:many:") do
      concept :Item do
        property :n, type: :integer, multiple: true
      end
      concept(:Negative) { equivalent_to data_some_values_from(:n, lt: 0) }
      concept(:Positive) { equivalent_to data_some_values_from(:n, gt: 0) }
      concept(:Nonnegative) { equivalent_to data_all_values_from(:n, gte: 0) }
      concept(:NoPositive) { sub_class_of data_all_values_from(:n, lte: 0) }
      concept(:Zero) { equivalent_to has_value(:n, 0) }
    end
    w = schema.new_world
    item = w.individual(:x, type: [:Item, :Negative, :Positive])
    assert_nil w.reason[:x].n
    item.assert_type!(:Nonnegative)
    error = assert_raises(Onto::InconsistencyError) { w.reason }
    assert_includes error.message, ":n"
    item.retract_type!(:Negative)
    item.retract_type!(:Positive)
    item.assert_type!(:NoPositive)
    snap = w.reason
    assert_nil snap[:x].n
    refute_kind_of schema::Zero, snap[:x]
    assert_includes snap.explain_not(:x, :Positive), "反例"
    assert_includes snap.to_mermaid(:x, :Negative), "全称制約"
    item.n = [0]
    assert_kind_of schema::Zero, w.reason[:x]
    item.n = [0, 1]
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_disjoint_universal_ranges_allow_no_values_until_existence_is_required
    schema = Onto.define(prefix: "urn:no-prices:") do
      concept(:FreeOnly) { equivalent_to data_all_values_from(:price, gte: 0, lte: 0) }
      concept(:BelowZero) { sub_class_of data_all_values_from(:price, lt: 0) }
      concept(:AboveZero) { sub_class_of data_all_values_from(:price, gt: 0) }
      concept(:HasPrice) { sub_class_of data_some_values_from(:price, gte: -9, lte: 9) }
      concept(:Item) { property :price, type: :integer }
    end
    w = schema.new_world
    item = w.individual(:x, type: [:Item, :BelowZero, :AboveZero])
    empty = w.reason
    assert_nil empty[:x].price
    assert_kind_of schema::FreeOnly, empty[:x]
    assert_includes empty.explain(:x, :FreeOnly), "BelowZero"
    assert_includes empty.explain(:x, :FreeOnly), "AboveZero"
    item.assert_type!(:HasPrice)
    assert_raises(Onto::InconsistencyError) { w.reason }
    item.retract_type!(:BelowZero)
    refute_kind_of schema::FreeOnly, w.reason[:x]
    assert_kind_of schema::FreeOnly, empty[:x]
  end

  def test_unique_integer_is_inferred_from_two_constraints_and_is_not_persisted
    w = PricesDemo.new_world
    snap = w.reason
    assert_equal [499], snap[:special].price
    assert_nil w[:special].price
    assert_kind_of Menu::Cheap, snap[:special]
    assert_kind_of Menu::LunchOffer, snap[:special]
    assert_kind_of Menu::LowPricesOnly, snap[:special]
    assert_kind_of Menu::PricedAt499, snap[:special]
    proof = snap.value_evidence(:special, :price, 499)
    assert_equal :range_value, proof.kind
    assert_equal [:data_some_values_from, :data_all_values_from], proof.premises.map(&:kind)
    assert_includes proof.to_mermaid, "498 より大きい"
    assert_equal [:special], snap.subjects(:price, 499).map(&:id)
    assert snap.sparql("ASK { :special :price 499 }")
    refute snap.sparql("ASK { :special :price 499 }", inferred: false)
    assert_equal w.to_turtle, snap.to_turtle
    refute_includes snap.facts_to_turtle, ":special :price"
    assert snap.diff(Menu.world_from_turtle(snap.facts_to_turtle).reason).empty?
    Dir.mktmpdir do |dir|
      copy = Menu.load_world(snap.save(File.join(dir, "data.json")))
      assert_nil copy[:special].price
      assert snap.diff(copy.reason).empty?
    end
  end

  def test_alias_and_has_value_trigger_reclassification_and_counterexamples
    w = Menu.new_world
    w.individual(:x, type: :PricedAt499)
    w.individual(:y)
    w.assert_same!(:x, :y)
    snap = w.reason
    assert_kind_of Menu::Cheap, snap[:y]
    assert_includes snap.explain(:y, :Cheap), "has_value"
    w[:y].assert_type!(:LowPricesOnly)
    w[:x].price = [500]
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_unicode_length_empty_string_and_mermaid_escaping
    schema = Onto.define(prefix: "urn:labels:") do
      concept(:Item) { property :label, type: :string }
      concept(:Two) { equivalent_to data_some_values_from(:label, length: 2) }
      concept(:Short) { equivalent_to data_some_values_from(:label, min_length: 1, max_length: 3) }
      concept(:Blank) { sub_class_of data_some_values_from(:label, max_length: 0) }
      concept(:Limited) { sub_class_of data_all_values_from(:label, max_length: 2) }
    end
    w = schema.new_world
    item = w.individual(:x, type: :Item)
    item.label = "茶🍵"
    assert_kind_of schema::Two, w.reason[:x]
    item.label = "e\u0301"
    assert_kind_of schema::Two, w.reason[:x]
    item.label = "<|>"
    assert_includes w.reason.to_mermaid(:x, :Short), "#60;#124;#62;"
    item.assert_type!(:Limited)
    assert_raises(Onto::InconsistencyError) { w.reason }
    item.label = nil
    item.assert_type!(:Blank)
    snap = w.reason
    assert_equal "", snap[:x].label
    assert snap[:x].label.frozen?
    refute_kind_of schema::Short, snap[:x]
    assert_includes snap.to_turtle, "xsd:length 2"
    assert_includes snap.to_turtle, "xsd:maxLength 0"
  end

  def test_turtle_and_boundaries
    w = PricesDemo.new_world
    [299, 300, 499, 500].each do |n|
      w[:latte].price = [n]
      assert_equal (300...500).cover?(n), w.reason[:latte].is_a?(Menu::LunchOffer)
    end
    ttl = Menu.to_turtle
    assert_includes ttl, "owl:onDatatype xsd:integer"
    assert_includes ttl, "owl:withRestrictions ( [ xsd:minInclusive 300 ] [ xsd:maxExclusive 500 ] )"
    assert_includes ttl, "owl:allValuesFrom [ a rdfs:Datatype"
    assert_includes ttl, "owl:onDatatype xsd:string"
    assert_includes ttl, "[ xsd:minLength 1 ] [ xsd:maxLength 4 ]"
    assert_includes ttl, "xsd:minExclusive 498"
  end

  def test_validation_and_semantic_schema_diff
    build = lambda do |type, method, opts|
      Onto.define(prefix: "urn:validation:") do
        concept(:Special) { equivalent_to public_send(method, :value, **opts) }
        concept(:Item) { property :value, type: type }
      end
    end
    [:data_some_values_from, :data_all_values_from].each do |method|
      [{}, { lt: nil }, { gt: 1.5 }, { gte: 0, gt: 1 }, { lte: 2, lt: 1 }, { gt: 1, lt: 2 },
       { gte: 2, lte: 1 }, { min_length: 0, gte: 1 }, { unknown: 1 }, { length: 0 }].each do |opts|
        assert_raises(ArgumentError, opts.inspect) { build.call(:integer, method, opts) }
      end
      [{ length: -1 }, { length: 1, min_length: 0 }, { max_length: 1, min_length: 2 }, { gt: 0 }].each do |opts|
        assert_raises(ArgumentError, opts.inspect) { build.call(:string, method, opts) }
      end
      [:object, :boolean].each do |type|
        assert_raises(ArgumentError) { build.call(type, method, lt: 5) }
      end
      original = build.call(:integer, method, gt: -1, lt: 500)
      assert original.diff(build.call(:integer, method, lte: 499, gte: 0)).empty?
      diff = original.diff(build.call(:integer, method, gte: 0, lte: 500))
      assert_equal [:reasoning], diff.changes.map(&:impact)
      assert diff.storage_compatible?
    end
  end
end
