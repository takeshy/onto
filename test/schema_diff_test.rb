# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/upgrade"

class SchemaDiffTest < Minitest::Test
  def schema(&block)
    Onto.define(prefix: "https://example.org/diff#", &block)
  end

  def test_equivalent_definitions_compare_by_content
    old = schema do
      concept :Menu do
        property :has, inverse_of: :of
        property :of
        pref_label "Menu", lang: :en
        alt_label "List", lang: :en
        equivalent_to some_values_from(:has, is_a: :Item)
        equivalent_to min_cardinality(:has, 2)
        equivalent_to all_values_from(:has, not_a: :Menu)
        disjoint_with :Item
      end
      concept :Item
      vocabulary :Terms do
        term(:Coffee) { broader :Drink }
        term :Drink
      end
    end
    fresh = schema do
      vocabulary :Terms do
        term(:Drink) { narrower :Coffee }
        term :Coffee
      end
      concept(:Item) { disjoint_with :Menu }
      concept :Menu do
        alt_label "List", lang: "EN"
        pref_label "Menu", lang: :en
        property :of, inverse_of: :has
        property :has
        equivalent_to all_values_from(:has, not_a: :Menu)
        equivalent_to min_cardinality(:has, 2)
        equivalent_to some_values_from(:has, is_a: :Item)
      end
    end
    result = old.diff(fresh)
    assert result.empty?, result.explain
    assert result.storage_compatible?
    assert result.directly_loadable?
    assert_equal old.fingerprint, fresh.fingerprint
    assert_equal "", result.explain
    assert_raises(ArgumentError) { old.diff(old.new_world) }
  end

  def test_schema_version_and_classification_are_separate_changes
    diff = UpgradeDemo::V1.diff(UpgradeDemo::V2)
    refute diff.empty?
    refute diff.storage_compatible?
    assert_equal [[:version]], diff.storage_changes.map(&:path)
    assert_equal ["1", "2"], [diff.changes.first.before, diff.changes.first.after]
    assert_equal [:concept, :CoffeeProduct, :axioms], diff.changes.last.path
    assert_equal :reasoning, diff.changes.last.impact
    assert_includes diff.explain, "CoffeeProduct"
    assert_raises(FrozenError) { diff.changes.clear }
    assert_raises(FrozenError) { diff.changes.last.path.clear }
    assert_raises(FrozenError) { diff.changes.last.after.first.clear }
  end

  def test_changes_to_types_properties_and_methods
    old = schema do
      concept :Item do
        property :price, type: :integer
        property :links, multiple: true
        def display(currency:) = currency
      end
      concept :Removed
    end
    fresh = schema do
      concept :New
      concept :Item do
        sub_class_of :New
        property :price, type: :string
        property :links, multiple: false, domain: :Item, range: :New
        def display = "new"
      end
    end
    diff = old.diff(fresh)
    assert_equal [[:concept, :Removed], [:property, :links, :multiple], [:property, :price, :type]],
                 diff.storage_changes.map(&:path)
    changes = diff.changes.to_h { |c| [c.path, c] }
    assert_equal :removed, changes.fetch([:concept, :Removed]).kind
    assert_equal :added, changes.fetch([:concept, :New]).kind
    assert_equal :api, changes.fetch([:concept, :Item, :method, :display]).impact
    assert_equal :reasoning, changes.fetch([:concept, :Item, :parents]).impact
    assert_equal :New, changes.fetch([:property, :links, :range]).after
    refute_includes fresh.diff(old).storage_changes.map(&:path), [:property, :links, :multiple]
  end

  def test_vocabulary_changes_include_expanded_has_value_and_metadata
    build = lambda do |second|
      schema do
        concept :Drink do
          property :tag, vocabulary: :V
          equivalent_to has_value(:tag, :Coffee, include_narrower: true)
        end
        vocabulary :V do
          term :Coffee
          term :Latte, deprecated: second, replaced_by: (second ? :Coffee : nil) do
            pref_label(second ? "Latte" : "Milk coffee")
            broader :Coffee if second
          end
          term :Old unless second
        end
      end
    end
    diff = build.call(false).diff(build.call(true))
    assert_equal [[:vocabulary, :V, :term, :Old]], diff.storage_changes.map(&:path)
    paths = diff.changes.map(&:path)
    %i[deprecated replaced_by annotations broader].each do |field|
      assert_includes paths, [:vocabulary, :V, :term, :Latte, field]
    end
    assert_includes paths, [:concept, :Drink, :axioms]
  end

  def test_metadata_changes_are_reported_but_do_not_block_storage
    old = schema { concept(:Drink) { pref_label "Drink" } }
    fresh = schema { concept(:Drink) { pref_label "Beverage" } }
    diff = old.diff(fresh)
    assert diff.storage_compatible?
    assert_equal [:metadata], diff.changes.map(&:impact)
    assert_equal :changed, diff.changes.first.kind
    assert_equal "Drink", diff.changes.first.before.first.text
    assert_includes diff.explain, "Beverage"
    assert diff.preview(old.new_world.reason).diff.empty?
  end
end
