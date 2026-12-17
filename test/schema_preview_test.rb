# frozen_string_literal: true

require "tmpdir"
require_relative "test_helper"
require_relative "../examples/upgrade"

class SchemaPreviewTest < Minitest::Test
  def schema(&block)
    Onto.define(prefix: "https://example.org/preview#", &block)
  end

  def test_versioned_upgrade_preserves_strict_load_and_reasons_from_facts_only
    old = UpgradeDemo::V1
    fresh = UpgradeDemo::V2
    before = UpgradeDemo.sample
    Dir.mktmpdir do |dir|
      source = before.save(File.join(dir, "v1.json"))
      bytes = File.binread(source)
      assert_raises(ArgumentError) { fresh.load_world(source) }
      preview = old.diff(fresh).preview(old.load_world(source).reason)
      assert preview.success?, preview.explain
      assert_empty preview.issues
      assert_empty preview.conflicts
      assert_equal [:latte], preview.diff.changed_ids
      assert_equal [:CoffeeProduct], preview.diff[:latte].added_types
      assert_equal [:coffee_label], preview.diff[:latte].added_methods
      assert_equal "コーヒー商品", preview.snapshot[:latte].coffee_label
      assert_empty preview.snapshot[:latte].asserted_types
      refute_respond_to before[:latte], :coffee_label
      assert_raises(ArgumentError) { before.diff(preview.snapshot) }
      upgraded = preview.snapshot.save(File.join(dir, "v2.json"))
      assert preview.snapshot.diff(fresh.load_world(upgraded).reason).empty?
      assert_equal bytes, File.binread(source)
      assert_raises(ArgumentError) { fresh.load_world(source) }
    end
  end

  def test_reports_all_invalid_inputs_and_exposes_no_partial_snapshot
    old = schema do
      concept :Item do
        property :price, type: :integer
        property :tags, vocabulary: :A
        property :links, multiple: true
        property :closed_links
      end
      vocabulary(:A) { term :Tea }
    end
    fresh = schema do
      concept :Product do
        property :price, type: :string
        property :tags, vocabulary: :A
        property :links, multiple: false
      end
      vocabulary(:A) { term :Coffee }
    end
    world = old.new_world
    item = world.individual(:tea, type: :Item)
    item.price = 0
    item.links = [:one]
    item.close_property!(:closed_links)
    world.individual(:another).tags = :Tea
    preview = old.diff(fresh).preview(world.reason)
    refute preview.success?
    assert_nil preview.snapshot
    assert_nil preview.diff
    assert_equal [:facts], preview.issues.map(&:stage).uniq
    assert_empty preview.conflicts
    assert_equal [:type, :price, :links, :closed_links, :tags], preview.issues.map(&:field)
    assert_equal :another, preview.issues.last.id
    assert_includes preview.explain, ":Tea"
    assert_raises(FrozenError) { preview.issues.clear }
    assert_raises(FrozenError) { preview.issues.first.message.clear }
  end

  def test_namespace_and_source_identity_are_checked
    left = schema {}
    other = Onto.define(prefix: "urn:other:") {}
    diff = left.diff(other)
    assert_raises(ArgumentError) { diff.preview(schema {}.new_world.reason) }
    assert_raises(ArgumentError) { diff.preview(left.new_world) }
    result = diff.preview(left.new_world.reason)
    refute result.success?
    assert_equal :schema, result.issues.first.stage
    assert_equal :prefix, result.issues.first.field
  end

  def test_incompatible_removal_can_be_unused_and_inferred_types_are_recomputed
    old = schema do
      concept(:Item) { property :tag, type: :integer }
      concept :Positive do
        equivalent_to has_value(:tag, 1)
        def badge = "one"
      end
    end
    fresh = schema { concept(:Item) { property :tag, type: :integer } }
    world = old.new_world
    world.individual(:one, type: :Item).tag = 1
    before = world.reason
    diff = old.diff(fresh)
    refute diff.storage_compatible?
    result = diff.preview(before)
    assert result.success?
    assert_equal [:Positive], result.diff[:one].removed_types
    assert_equal [:badge], result.diff[:one].removed_methods
    assert_includes result.explain, "Positive"
    assert_equal "one", before[:one].badge
  end

  def test_method_changes_without_type_changes
    old = schema do
      concept(:A) { def label = "a" }
      concept(:B) { def previous = true }
    end
    fresh = schema do
      concept :A
      concept :B do
        def label = "b"
        def current = true
      end
    end
    world = old.new_world
    world.individual(:item, type: [:A, :B])
    result = old.diff(fresh).preview(world.reason)
    assert_equal [:item], result.diff.changed_ids
    change = result.diff[:item]
    assert_empty change.added_types
    assert_equal [:current], change.added_methods
    assert_equal [:previous], change.removed_methods
    assert_equal({ label: [:A, :B] }, change.changed_method_owners)
  end

  def test_parent_order_can_change_the_method_owner_without_changing_types
    build = lambda do |parents|
      schema do
        concept(:A) { def label = "a" }
        concept(:B) { def label = "b" }
        concept(:C) { parents.each { |parent| sub_class_of parent } }
      end
    end
    old = build.call([:A, :B])
    fresh = build.call([:B, :A])
    world = old.new_world
    world.individual(:item, type: :C)
    before = world.reason
    diff = old.diff(fresh)
    assert_equal [[:concept, :C, :parents]], diff.changes.map(&:path)
    result = diff.preview(before)
    assert_equal [:item], result.diff.changed_ids
    assert_equal "b", before[:item].label
    assert_equal "a", result.snapshot[:item].label
    assert_equal [:B, :A], result.diff[:item].changed_method_owners[:label]
  end

  def test_a_vocabulary_switch_is_not_an_implicit_conversion_even_for_same_spelling
    build = lambda do |vocab|
      schema do
        vocabulary(:Old) { term :Tag }
        vocabulary(:New) { term :Tag }
        concept(:Item) { property :tag, vocabulary: vocab }
      end
    end
    old = build.call(:Old)
    world = old.new_world
    world.individual(:i).tag = :Tag
    comparison = old.diff(build.call(:New))
    refute comparison.storage_compatible?
    result = comparison.preview(world.reason)
    assert_equal [[:i, :tag]], result.issues.map { |i| [i.id, i.field] }
    assert_nil result.snapshot
  end

  def test_an_inconsistency_only_after_new_inference_is_a_reasoning_issue
    old = schema do
      concept(:A) { property :linked }
      concept :B
    end
    fresh = schema do
      concept(:A) { property :linked, range: :A; disjoint_with :B }
      concept :B
    end
    world = old.new_world
    world.individual(:source).linked = :target
    world.individual(:target, type: :B)
    diff = old.diff(fresh)
    assert diff.storage_compatible?
    result = diff.preview(world.reason)
    refute result.success?
    assert_equal [:reasoning], result.issues.map(&:stage)
    assert_equal [:disjoint], result.conflicts.map(&:kind)
    assert result.conflicts.frozen?
    conflict = result.conflicts.first
    assert_equal :target, conflict.subject
    assert_equal result.explain, conflict.message
    assert_includes conflict.to_text, "range"
    assert_includes conflict.to_mermaid, ":source"
    assert_includes result.explain, ":target"
    assert_nil result.snapshot
    assert_equal [:B], world.reason[:target].all_types
  end

  def test_preserves_closures_duplicates_unknown_ids_and_differences_but_not_derived_edges
    build = lambda do |inverse|
      schema do
        concept :A do
          property :links, inverse_of: inverse
          property :back
        end
      end
    end
    old = build.call(:back)
    fresh = build.call(nil)
    world = old.new_world
    item = world.individual(:a, type: :A)
    item.links = [:b, :unknown, :b]
    item.close_property!(:links)
    world.individual(:b, type: :A)
    world.assert_different!(:b, :unknown)
    result = old.diff(fresh).preview(world.reason)
    assert result.success?
    assert_equal [:b], result.diff.changed_ids
    assert_equal [[:a], nil], result.diff[:b].changed_inferred_properties[:back]
    assert_equal [:b, :unknown, :b], result.snapshot.records[:a].props[:links]
    assert result.snapshot.records[:a].closed?(:links)
    assert result.snapshot.different?(:b, :unknown)
    assert_nil result.snapshot[:b].back
  end
end
