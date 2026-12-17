# frozen_string_literal: true

require_relative "test_helper"

class SchemaTest < Minitest::Test
  def schema(&definition)
    Onto.define(prefix: "https://example.org/test#", &definition)
  end

  def test_forward_references_and_disjointness_on_both_sides
    s = schema do
      concept(:LeftChild) { sub_class_of :Left }
      concept(:Left) { disjoint_with :Right }
      concept(:RightChild) { sub_class_of :Right }
      concept :Right
    end
    assert s.concepts_disjoint?(:LeftChild, :RightChild)
    assert s.concepts_disjoint?(:RightChild, :LeftChild)
    world = s.new_world
    world.individual(:root, type: :Left)
    refute_kind_of s::LeftChild, world.reason[:root]
  end

  def test_unknown_and_cyclic_inheritance_are_rejected
    assert_raises(ArgumentError) { schema { concept(:A) { sub_class_of :Missing } } }
    assert_raises(ArgumentError) { schema { concept(:A) { disjoint_with :Missing } } }
    assert_raises(ArgumentError) do
      schema do
        concept(:A) { sub_class_of :B }
        concept(:B) { sub_class_of :A }
      end
    end
  end

  def test_undeclared_restriction_targets_are_rejected
    assert_raises(ArgumentError) do
      schema do
        concept :A do
          property :links
          equivalent_to all_values_from(:links, not_a: :Unknown)
        end
      end
    end
    assert_raises(ArgumentError) do
      schema do
        concept(:A) { equivalent_to all_values_from(:unknown, not_a: :A) }
      end
    end
  end

  def test_literal_properties_cannot_be_closed_or_used_in_object_restrictions
    %i[integer string boolean].each do |type|
      s = schema { concept(:A) { property :value, type: type } }
      rec = s.new_world.individual(:item, type: :A)
      assert_raises(ArgumentError) { rec.close_property!(:value) }
      refute rec.closed?(:value)
      assert_raises(ArgumentError) do
        schema do
          concept :A do
            property :value, type: type
            equivalent_to all_values_from(:value, not_a: :A)
          end
        end
      end
    end
  end

  def test_invalid_values_cannot_replace_a_valid_reference
    drink = CafeDemo.new_world[:oat_latte]
    assert_raises(ArgumentError) { drink.price = "850" }
    assert_raises(ArgumentError) { drink.ingredients = [:espresso, 850] }
    assert_equal [:espresso, :oat_milk], drink.ingredients
  end

  def test_property_cannot_mask_the_identity_or_type_of_a_projection
    %i[id all_types freeze].each do |name|
      assert_raises(ArgumentError) { schema { concept(:A) { property name } } }
    end
  end

  def test_concepts_cannot_override_identity_and_membership_queries
    %i[id asserted_types inferred_types all_types is_a? kind_of? respond_to?].each do |name|
      error = assert_raises(ArgumentError) do
        schema { concept(:Drink) { define_method(name) { :incorrect } } }
      end
      assert_includes error.message, ":#{name}"
    end
  end

  def test_private_methods_from_included_modules_cannot_hide_identity
    mixin = Module.new do
      private

      def id = :wrong
    end
    assert_raises(ArgumentError) { schema { concept(:Drink) { include mixin } } }
  end
end
