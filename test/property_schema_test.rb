# frozen_string_literal: true

require_relative "test_helper"

class PropertySchemaTest < Minitest::Test
  def schema(&block)
    Onto.define(prefix: "urn:props:", &block)
  end

  def test_invalid_options_and_references
    [{ symmetric: :yes }, { symmetric: true, type: :integer },
     { sub_property_of: [] }, { sub_property_of: false }, { sub_property_of: :unknown },
     { sub_property_of: :price }, { sub_property_of: :items, type: :string },
     { vocabulary: :Tags, symmetric: true }].each do |options|
      assert_raises(ArgumentError, options.inspect) do
        schema do
          vocabulary(:Tags) { term :Tag }
          concept :Product do
            property :price, type: :integer
            property :items
            property :detail, **options
          end
        end
      end
    end
    assert_raises(ArgumentError) do
      schema do
        concept(:First) { property :peer, symmetric: true }
        concept(:Second) { property :peer }
      end
    end
  end

  def test_invalid_chain_shape_and_property_types
    [[:p, :p], [[:p], :p], [[:p, :missing], :p], [[:p, :p], :missing],
     [[:price, :p], :p], [[:p, :p], :price], [[:p, :tag], :p]].each do |path, result|
      assert_raises(ArgumentError, [path, result].inspect) do
        schema do
          property_chain path, implies: result
          vocabulary(:Tags) { term :Tag }
          concept :Product do
            property :p
            property :price, type: :integer
            property :tag, vocabulary: :Tags
          end
        end
      end
    end
  end

  def build_schema(parents, path)
    schema do
      if path
        property_chain path, implies: :derived
        property_chain path, implies: :derived
      end
      concept :Product do
        property :detail, sub_property_of: parents
        property :items
        property :parts
        property :peer, symmetric: !path.nil?
        property :derived
      end
    end
  end

  def test_immutable_declarations_diff_and_preview
    parents = [:parts, :items, :parts]
    path = [:items, :peer]
    fresh = build_schema(parents, path)
    parents.clear
    path.reverse!
    assert_equal Set[:detail, :items, :parts], fresh.super_properties_of(:detail)
    assert_equal [[[:items, :peer], :derived]], fresh.property_chains
    assert_raises(FrozenError) { fresh.property_chains.first.first.clear }
    assert_raises(FrozenError) { fresh.super_properties_of(:detail).clear }
    assert fresh.diff(build_schema([:items, :parts], [:items, :peer])).empty?
    refute fresh.diff(build_schema([:items, :parts], path)).empty?

    old = build_schema(nil, nil)
    diff = old.diff(fresh)
    assert diff.storage_compatible?
    assert_equal [:reasoning], diff.changes.map(&:impact).uniq
    assert_equal [[:property, :detail, :super_properties], [:property, :peer, :symmetric],
                  [:property_chains]], diff.changes.map(&:path).sort

    world = old.new_world
    world.individual(:a, type: :Product).detail = :b
    world.individual(:b)
    world.individual(:c).peer = :b
    before = world.reason
    after = diff.preview(before).snapshot
    assert_same after[:c], after[:a].derived
    assert_nil before[:a].derived
  end

  def requirements
    schema do
      concept :Product do
        property :primary, sub_property_of: :middle
        property :middle, sub_property_of: :items
        property :items
      end
      concept :Coffee
      concept :NeedsTwo do
        sub_class_of min_cardinality(:primary, 2)
        sub_class_of some_values_from(:primary, is_a: :Coffee)
      end
      concept(:Pair) { equivalent_to min_cardinality(:items, 2) }
      concept(:WithCoffee) { equivalent_to some_values_from(:items, is_a: :Coffee) }
      concept(:NoCoffee) { sub_class_of all_values_from(:items, not_a: :Coffee) }
      concept(:Special) { equivalent_to has_value(:primary, :shot) }
      concept(:PrimaryCoffee) { equivalent_to some_values_from(:primary, is_a: :Coffee) }
    end
  end

  def test_anonymous_requirements_propagate_only_upwards
    menu = requirements
    world = menu.new_world
    world.individual(:a, type: :NeedsTwo)
    world.individual(:b, type: :WithCoffee)
    snap = world.reason
    assert_kind_of menu::Pair, snap[:a]
    assert_kind_of menu::WithCoffee, snap[:a]
    assert_nil snap.property_value(:a, :items)
    assert_nil snap.property_value(:a, :primary)
    refute_kind_of menu::PrimaryCoffee, snap[:b]
    assert_includes snap.explain(:a, :WithCoffee), "NeedsTwo"
    world[:a].assert_type!(:NoCoffee)
    assert_raises(Onto::InconsistencyError) { world.reason }
  end

  def test_closed_super_property_limits_possible_witnesses
    world = requirements.new_world
    world.individual(:a).close_property!(:items)
    snap = world.reason
    [:Special, :PrimaryCoffee].each do |type|
      assert_includes snap.explain_not(:a, type), ":items"
    end
    world[:a].assert_type!(:PrimaryCoffee)
    assert_raises(Onto::InconsistencyError) { world.reason }
    world[:a].items = [:shot]
    world[:a].assert_type!(:NeedsTwo)
    error = assert_raises(Onto::InconsistencyError) { world.reason }
    assert_includes error.message, "最大 1 個"
  end
end
