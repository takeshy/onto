# frozen_string_literal: true

require "tmpdir"
require_relative "test_helper"
require_relative "../examples/catalog"
require_relative "../examples/regions"

class StorageTest < Minitest::Test
  Schema = Onto.define(prefix: "https://example.org/store#") do
    version "one"
    concept :Item do
      property :links
      property :tags, type: :string
      property :amount, type: :integer
      property :enabled, type: :boolean
      property :other
    end
  end

  def with_file
    Dir.mktmpdir("onto-storage") { |dir| yield File.join(dir, "世界.json") }
  end

  def test_separate_world_and_snapshot_saves_and_overwrite
    world = CafeDemo.new_world
    CafeDemo.close_ingredients(world)
    before = world.reason
    world[:oat_latte].ingredients = [:cow_milk]
    with_file do |path|
      assert_equal File.expand_path(path), before.save(path)
      refute_includes File.binread(path), "DairyFree"
      copy = world.schema.load_world(path)
      assert before.diff(copy.reason).empty?
      assert_respond_to copy.reason[:oat_latte], :allergy_badge
      assert copy.reason.different?(:espresso, :oat_milk)
      world.save(path)
      updated = world.schema.load_world(path)
      refute_respond_to updated.reason[:oat_latte], :allergy_badge
      assert_equal [:espresso, :oat_milk], copy[:oat_latte].ingredients
      assert_equal [File.basename(path)], Dir.children(File.dirname(path))
    end
  end

  def test_preserves_array_shapes_unknown_ids_closures_literals_and_differences
    world = Schema.new_world
    item = world.individual(:item, type: :Item)
    item.links = [:b, :a, :b]
    item.tags = ["b", "改行\n引用符\""]
    item.enabled = false
    item.amount = 0
    item.other = []
    item.close_property!(:other)
    world.individual(:second).links = [:item]
    world[:second].other = nil
    world.individual(:third).links = :item
    world.assert_different!(:b, :a)
    with_file do |path|
      world.save(path)
      restored = Schema.load_world(path)
      assert world.reason.diff(restored.reason).empty?
      assert_equal [:b, :a, :b], restored[:item].links
      assert_equal item.tags, restored[:item].tags
      assert_equal false, restored[:item].enabled
      assert_equal 0, restored[:item].amount
      assert_equal [], restored[:item].other
      assert restored[:item].closed?(:other)
      assert_equal [:item], restored[:second].links
      assert_equal :item, restored[:third].links
      assert restored[:second].props.key?(:other)
      refute restored[:third].props.key?(:other)
      assert restored.reason.different?(:a, :b)
      assert_raises(FrozenError) { restored[:item].tags.first.clear }
    end
  end

  def test_saves_only_explicit_links_and_types_and_recovers_terms
    with_file do |path|
      [RegionsDemo.new_world, CatalogDemo.new_world].each do |world|
        snapshot = world.reason
        snapshot.save(path)
        restored = world.schema.load_world(path)
        snapshot.records.each do |id, record|
          assert_equal record.asserted_types, restored[id].asserted_types
          assert_equal record.props, restored[id].props
        end
        assert snapshot.diff(restored.reason).empty?
      end
    end
  end

  def test_unfinished_edits_can_be_saved_without_reasoning
    world = CafeDemo.new_world
    item = world[:oat_latte]
    item.ingredients = [:cow_milk]
    item.assert_type!(:DairyFree)
    with_file do |path|
      world.save(path)
      restored = world.schema.load_world(path)
      assert_raises(Onto::InconsistencyError) { restored.reason }
      restored[:oat_latte].retract_type!(:DairyFree)
      refute_respond_to restored.reason[:oat_latte], :allergy_badge
    end
  end

  def test_rejects_incompatible_or_invalid_documents
    with_file do |path|
      world = Schema.new_world
      world.individual(:p, type: :Item)
      world.save(path)
      valid = JSON.parse(File.binread(path))
      record = valid["records"].first
      assert_raises(ArgumentError) { CatalogDemo::Catalog.load_world(path) }
      invalid = [
        valid.merge("version" => "two"), valid.merge("format" => "unknown"),
        valid.merge("records" => [record, record]), valid.merge("different" => [["x"]]),
        valid.merge("records" => "x"), valid.reject { |key, _| key == "different" }
      ]
      [{"types" => ["Missing"]}, {"closed" => ["tags"]}, {"id" => 3},
       {"properties" => {"unknown" => true}}, {"properties" => {"enabled" => 1}},
       {"properties" => {"links" => [nil]}}].each do |bad|
        invalid << valid.merge("records" => [record.merge(bad)])
      end
      invalid.each do |doc|
        File.binwrite(path, JSON.generate(doc))
        assert_raises(ArgumentError) { Schema.load_world(path) }
      end
      File.binwrite(path, "{")
      assert_raises(ArgumentError) { Schema.load_world(path) }
    end
  end

  def test_failed_write_leaves_previous_file_and_no_temporary_file
    with_file do |path|
      world = Schema.new_world
      world.individual(:x, type: :Item).tags = "元の値"
      world.save(path)
      world[:x].tags = "\xff".b
      assert_raises(JSON::GeneratorError) { world.save(path) }
      assert_equal "元の値", Schema.load_world(path)[:x].tags
      assert_equal [File.basename(path)], Dir.children(File.dirname(path))
    end
  end
end
