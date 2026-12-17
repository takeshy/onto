# frozen_string_literal: true

require "tmpdir"
require_relative "test_helper"
require_relative "../examples/shop"
require_relative "../examples/catalog"

class FactDiffStorageTest < CafeTest
  def with_file
    Dir.mktmpdir("onto-diff") { |dir| yield File.join(dir, "変更案.json") }
  end

  def test_cafe_apply_and_undo_from_independent_files
    CafeDemo.close_ingredients(@world)
    before = @world.reason
    proposal = @world.dup
    proposal[:oat_latte].ingredients = %i[espresso cow_milk]
    diff = @world.fact_diff(proposal)
    with_file do |path|
      assert_equal File.expand_path(path), diff.save(path)
      raw = File.binread(path)
      data = JSON.parse(raw)
      assert_equal %w[after before format], data.keys.sort
      assert_equal "onto/fact-diff/1", data["format"]
      refute_includes raw, "DairyFree"
      refute_includes raw, "NonDairyIngredient"
      refute_includes raw, "allergy_badge"
      reloaded = Cafe.load_fact_diff(path)
      assert reloaded.frozen?
      assert_equal diff.explain, reloaded.explain
      reloaded.reverse.save(path)
      undo = Cafe.load_fact_diff(path)
      assert_equal [File.basename(path)], Dir.children(File.dirname(path))
      result = reloaded.apply_to(@world, validate: CafeDemo::MenuProfile, strict_methods: true)
      assert result.committed?
      refute_respond_to result.snapshot[:oat_latte], :allergy_badge
      assert @world.same_facts?(proposal)
      assert undo.apply_to(@world).committed?
      assert before.diff(@world.reason).empty?
      assert_respond_to @world.reason[:oat_latte], :allergy_badge
    end
  end

  def test_each_side_selects_its_own_world_format_and_preserves_sources
    left = ShopDemo.world
    right = left.dup
    right.source(:staff, name: "店舗\n担当", url: "https://example.org/")
    right.source(:db, name: "DB")
    right[:order].set!(:items, %i[coffee coffee], source: %i[staff db])
    right[:order].close_property!(:items, source: :db)
    right[:order].set!(:takeout, false, source: :staff)
    right[:order].pickup = nil
    right.assert_not!(:order, :takeout, true, source: :staff)
    right.assert_not_type!(:coffee, :Member, source: :db)
    right.assert_same!(:alias, :aya)
    right.assert_different!(:coffee, :aya)
    right.individual(:extra, type: %i[Member Customer])
    with_file do |path|
      left.fact_diff(right).save(path)
      data = JSON.parse(File.binread(path))
      assert_equal "onto/world/1", data["before"]["format"]
      assert_equal "onto/world/5", data["after"]["format"]
      saved = ShopDemo::Shop.load_fact_diff(path)
      target = left.dup
      assert saved.apply_to(target).committed?
      assert target.same_facts?(right)
      assert_equal %i[db staff], target.reason.value_evidence(:order, :items, :coffee).sources
      assert_equal false, target[:order].takeout
      assert target[:order].props.key?(:pickup)
      assert_equal %i[Member Customer], target[:extra].asserted_types.to_a
      assert saved.reverse.apply_to(target).committed?
      assert target.same_facts?(left)
      refute target[:order].props.key?(:pickup)
    end
  end

  def test_empty_and_intermediate_formats_restore_without_projecting_individuals
    hooks = []
    schema = Onto.define(prefix: "urn:fact-storage:") do
      concept(:Item) do
        property :flag, type: :boolean
        define_singleton_method(:extended) { |_| hooks << :extended }
      end
      concept :Other
    end
    w = schema.new_world
    w.individual(:x, type: :Item)
    w.assert_same!(:x, :alias)
    with_file do |path|
      [2, 3, 4].each do |n|
        w.assert_not!(:x, :flag, false) if n == 3
        w.assert_not_type!(:x, :Other) if n == 4
        w.fact_diff(w).save(path)
        assert_equal "onto/world/#{n}", JSON.parse(File.binread(path))["before"]["format"]
        change = schema.load_fact_diff(path)
        assert change.empty?
        assert_empty hooks
        assert change.apply_to(w).committed?
        assert_equal [:extended], hooks
        hooks.clear
      end
    end
  end

  def test_vocabulary_terms_and_reference_ids_are_restored_as_symbols
    a = CatalogDemo.new_world
    b = a.dup
    b.source(:menu, name: "台帳")
    b[:latte].set!(:category, :Coffee, source: :menu)
    b.assert_not!(:latte, :category, :Roasting, source: :menu)
    b[:latte].made_by = :other
    with_file do |path|
      a.fact_diff(b).save(path)
      change = CatalogDemo::Catalog.load_fact_diff(path)
      assert_equal [:Latte, :Coffee], change[:latte].changed_properties[:category]
      assert_equal [[:category, :Roasting]], change[:latte].added_negatives
      assert change.apply_to(a).committed?
      assert a.same_facts?(b)
      assert_equal :other, a[:latte].made_by
    end
  end

  def test_inconsistent_input_can_be_repaired_but_unsafe_undo_fails
    bad = Cafe.new_world
    bad.individual(:x, type: %i[Dairy Plant])
    good = bad.dup
    good[:x].retract_type!(:Dairy)
    with_file do |path|
      bad.fact_diff(good).save(path)
      change = Cafe.load_fact_diff(path)
      assert change.apply_to(bad).committed?
      failure = change.reverse.apply_to(bad)
      assert_kind_of Onto::InconsistencyError, failure.error
      refute_empty failure.conflicts
      assert bad.same_facts?(good)
    end
  end

  def test_validation_and_changed_target_still_block_loaded_diff
    shop = ShopDemo.world
    shop[:order].pickup = "12:30"
    proposed = shop.dup
    proposed[:order].pickup = nil
    with_file do |path|
      shop.fact_diff(proposed).save(path)
      loaded = ShopDemo::Shop.load_fact_diff(path)
      result = loaded.apply_to(shop, validate: ShopDemo::Checkout)
      refute result.committed?
      assert_equal [:pickup], result.violations.map(&:property)
      shop[:coffee].price = 600
      stale = loaded.apply_to(shop)
      assert stale.stale?
      assert_equal [500, 600], stale.input_diff[:coffee].changed_properties[:price]
      assert_equal "12:30", shop[:order].pickup
    end
  end

  def test_rejects_invalid_envelope_and_incompatible_or_damaged_sides
    with_file do |path|
      @world.fact_diff(@world).save(path)
      valid = JSON.parse(File.binread(path))
      assert_raises(ArgumentError) { Cafe.load_world(path) }
      assert_raises(ArgumentError) { ShopDemo::Shop.load_fact_diff(path) }
      [nil, [], valid["before"], valid.merge("format" => "onto/fact-diff/2"),
       valid.merge("edits" => []), valid.except("after")].each do |bad|
        File.binwrite(path, JSON.generate(bad))
        assert_raises(ArgumentError) { Cafe.load_fact_diff(path) }
      end
      %w[before after].each do |side|
        state = valid.fetch(side)
        [nil, state.merge("version" => "later"), state.merge("prefix" => "urn:other:"),
         state.merge("format" => "unknown"), state.merge("records" => state["records"] * 2),
         state.merge("records" => [state["records"].first.merge("properties" => { "price" => false })])].each do |bad|
          File.binwrite(path, JSON.generate(valid.merge(side => bad)))
          error = assert_raises(ArgumentError) { Cafe.load_fact_diff(path) }
          assert_includes error.message, side
        end
      end
      File.binwrite(path, "{")
      assert_raises(ArgumentError) { Cafe.load_fact_diff(path) }
    end
  end

  def test_failed_overwrite_preserves_original_diff
    with_file do |path|
      @world.fact_diff(@world).save(path)
      saved = File.binread(path)
      invalid = @world.dup
      invalid[:oat_latte].note = "\xff".b
      assert_raises(JSON::GeneratorError) { @world.fact_diff(invalid).save(path) }
      assert_equal saved, File.binread(path)
      assert Cafe.load_fact_diff(path).empty?
      assert_equal [File.basename(path)], Dir.children(File.dirname(path))
    end
  end
end
