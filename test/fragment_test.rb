# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shop"

class FragmentTest < Minitest::Test
  def test_diamond_dependencies_and_projection_are_isolated
    schema = Onto.define(prefix: "https://example.org/shop#", fragments: [ShopDemo::Products, ShopDemo::Orders]) do
      import ShopDemo::Customers
      title "Coffee shop"
      version "1"
    end
    assert_equal %i[products customers orders], schema.fragments.keys
    assert schema.fragments.frozen?
    refute_same schema::Product, ShopDemo::Shop::Product
    assert schema.diff(ShopDemo::Shop).empty?
    before = ShopDemo.world.reason
    assert_equal 10, before[:order].points
    after = ShopDemo::Shop.diff(schema).preview(before).after
    assert_equal 10, after[:order].points
    assert_kind_of schema::Reward, after[:order]
    refute_kind_of ShopDemo::Shop::Reward, after[:order]
    assert_includes schema.to_turtle, "owl:intersectionOf"
    assert_equal [:required_if], ShopDemo::Checkout.validate(before).violations.map(&:rule)
  end

  def test_forward_references_and_vocabulary_use_the_host_namespace
    terms = Onto.fragment(:terms) do
      vocabulary(:Menu) { term(:Latte) { pref_label "Latte" } }
      concept(:Product) { property :category, vocabulary: :Menu }
    end
    special = Onto.fragment(:special) do
      concept :Special do
        sub_class_of :Product
        equivalent_to has_value(:category, :Latte)
      end
    end
    %w[a b].each do |name|
      s = Onto.define(prefix: "https://example.org/#{name}#", fragments: [special, terms])
      w = s.new_world
      w.individual(:cup, type: :Product).category = :Latte
      assert_kind_of s::Special, w.reason[:cup]
      assert_includes s.vocabulary(:Menu)[:Latte].iri, "/#{name}#"
    end
    assert_raises(ArgumentError) { Onto.define(prefix: "urn:x:", fragments: [special]) }
  end

  def test_cycles_conflicting_definitions_and_invalid_parts
    a = b = nil
    a = Onto.fragment(:a) { import b }
    b = Onto.fragment(:b) { import a }
    err = assert_raises(ArgumentError) { Onto.define(prefix: "urn:x:") { import a } }
    assert_includes err.message, "a → b → a"
    duplicate = Onto.fragment(:products) { concept :Other }
    collision = Onto.fragment(:collision) { concept :Product }
    metadata = Onto.fragment(:meta) { version "extra" }
    [duplicate, collision, metadata, :unknown].each do |part|
      assert_raises(ArgumentError) { Onto.define(prefix: "urn:x:") { import ShopDemo::Products, part } }
    end
    assert_raises(ArgumentError) { Onto.fragment(:empty) }
  end
end
