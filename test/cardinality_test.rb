# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/orders"

class CardinalityTest < Minitest::Test
  Shop = OrdersDemo::Shop

  def test_open_closed_distinct_and_reopened
    w = OrdersDemo.new_world
    w[:order].open_property!(:items)
    open = w.reason
    refute_kind_of Shop::SmallOrder, open[:order]
    assert_includes open.explain_not(:order, :SmallOrder), "未確定"
    refute_includes open.to_mermaid(:order, :PairOrder), '"inferred"'
    w[:order].close_property!(:items)
    closed = w.reason
    assert_kind_of Shop::SmallOrder, closed[:order]
    refute_respond_to closed[:order], :offer
    assert_includes closed.explain_not(:order, :PairOrder), "互いに異なる"
    assert_includes closed.to_mermaid(:order, :PairOrder), "最大 2 個"
    refute_includes closed.to_mermaid(:order, :PairOrder), '"inferred"'

    w.assert_different!(:latte, :cake)
    pair = w.reason
    assert_equal "ペア割引", pair[:order].offer
    assert_includes pair.to_mermaid(:order, :PairOrder), '"inferred"'
    assert_includes pair.explain_method(:order, :offer), "閉鎖済み"
    proof = pair.evidence(:order, :PairOrder).premises.last
    assert_equal :exact_cardinality, proof.kind
    assert_equal [:min_cardinality, :max_cardinality], proof.premises.map(&:kind)
    assert_includes proof.to_mermaid, "ちょうど 2 個"
    w[:order].open_property!(:items)
    refute_respond_to w.reason[:order], :offer
    assert_equal "ペア割引", pair[:order].offer
  end

  def test_too_many_ids_only_conflict_when_distinctness_is_proved
    w = OrdersDemo.new_world
    w[:order].items = [:latte, :cake, :extra]
    assert_includes w.reason.explain_not(:order, :SmallOrder), "未確定"
    w[:order].assert_type!(:SmallOrder)
    refute w.reason.same_as?(:latte, :cake)
    w[:order].retract_type!(:SmallOrder)
    [:latte, :cake, :extra].combination(2) { |a, b| w.assert_different!(a, b) }
    snap = w.reason
    assert_includes snap.explain_not(:order, :SmallOrder), "上限 2 個"
    assert_includes snap.to_mermaid(:order, :PairOrder), "反例"
    w[:order].assert_type!(:PairOrder)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_zero_and_anonymous_requirements
    schema = Onto.define(prefix: "urn:count:") do
      concept :Item do
        property :parts
        property :primary, sub_property_of: :parts
      end
      concept(:Empty) { equivalent_to exact_cardinality(:parts, 0) }
      concept(:NoPrimary) { equivalent_to max_cardinality(:primary, 0) }
      concept(:NeedsPart) { sub_class_of some_values_from(:primary, is_a: :Item) }
      concept(:Double) { sub_class_of exact_cardinality(:primary, 2) }
      concept(:Two) { equivalent_to min_cardinality(:parts, 2) }
      concept(:Single) { sub_class_of max_cardinality(:parts, 1) }
    end
    w = schema.new_world
    x = w.individual(:x)
    refute_kind_of schema::Empty, w.reason[:x]
    x.close_property!(:parts)
    assert_kind_of schema::Empty, w.reason[:x]
    assert_kind_of schema::NoPrimary, w.reason[:x]
    x.open_property!(:parts)
    x.assert_type!(:Empty)
    x.assert_type!(:NeedsPart)
    assert_raises(Onto::InconsistencyError) { w.reason }
    x.retract_type!(:NeedsPart)
    x.retract_type!(:Empty)
    x.assert_type!(:Double)
    snap = w.reason
    assert_kind_of schema::Two, snap[:x]
    assert_nil snap.property_value(:x, :primary)
    x.assert_type!(:Single)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_exactly_one_needs_a_lower_bound_and_multiple_false_proves_nothing
    schema = Onto.define(prefix: "urn:one:") do
      concept :Product do
        property :maker, functional: true
        property :brand, multiple: false
      end
      concept(:Made) { equivalent_to exact_cardinality(:maker, 1) }
      concept(:Branded) { equivalent_to exact_cardinality(:brand, 1) }
      concept(:Impossible) { sub_class_of min_cardinality(:maker, 2) }
    end
    w = schema.new_world
    x = w.individual(:x)
    refute_kind_of schema::Made, w.reason[:x]
    x.maker = :vendor
    x.brand = :company
    assert_kind_of schema::Made, w.reason[:x]
    refute_kind_of schema::Branded, w.reason[:x]
    x.assert_type!(:Impossible)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_validation_and_schema_diff
    [:max_cardinality, :exact_cardinality].each do |method|
      [-1, 1.5, "1", nil].each do |count|
        assert_raises(ArgumentError) do
          Onto.define(prefix: "urn:bad:") do
            concept(:Product) { property :items; equivalent_to public_send(method, :items, count) }
          end
        end
      end
      assert_raises(ArgumentError) do
        Onto.define(prefix: "urn:bad:") do
          concept(:Product) { property :price, type: :integer; sub_class_of public_send(method, :price, 1) }
        end
      end
    end
    [{ type: :boolean, inverse_functional: true }, { functional: :yes }].each do |options|
      assert_raises(ArgumentError) do
        Onto.define(prefix: "urn:bad:") { concept(:Product) { property :flag, **options } }
      end
    end
    build = lambda do |flag, count|
      Onto.define(prefix: "urn:change:") do
        concept :Product do
          property :maker, functional: flag
          equivalent_to exact_cardinality(:maker, count)
          sub_class_of max_cardinality(:maker, count)
        end
      end
    end
    diff = build.call(false, 2).diff(build.call(true, 1))
    assert diff.storage_compatible?
    assert_equal [:reasoning], diff.changes.map(&:impact).uniq
    assert_equal [:axioms, :functional, :restrictions], diff.changes.map { |change| change.path.last }.sort
  end
end
