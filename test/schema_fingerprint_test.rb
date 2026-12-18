# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/schema_guard"

class SchemaFingerprintTest < Minitest::Test
  def setup
    @old = SchemaGuardDemo.catalog(500)
    @new = SchemaGuardDemo.catalog(400)
    @world = @old.new_world
    @world.individual(:latte, type: :Product).price = 450
  end

  def test_same_namespace_and_version_cannot_hide_a_changed_definition
    assert_match(/\A[0-9a-f]{64}\z/, @old.fingerprint)
    assert_predicate @old.fingerprint, :frozen?
    change = @old.diff(@new)
    assert change.storage_compatible?
    refute change.directly_loadable?
    Dir.mktmpdir do |dir|
      path = @world.save(File.join(dir, "example.json"))
      assert_equal @old.fingerprint, JSON.parse(File.binread(path)).fetch("schema_fingerprint")
      assert_includes assert_raises(ArgumentError) { @new.load_world(path) }.message, "schema_fingerprint"
      before = @old.load_world(path).reason
      assert_equal :entailed, before.classify(:latte, :Cheap)
      preview = change.preview(before)
      assert preview.success?, preview.explain
      preview.snapshot.save(path)
      assert_equal :unknown, @new.load_world(path).reason.classify(:latte, :Cheap)
      assert_raises(ArgumentError) { @old.load_world(path) }
    end
  end

  def test_equivalent_bounds_and_metadata_do_not_change_the_key
    schema = Onto.define(prefix: @old.prefix) do
      title "メニュー"
      concept :Cheap do
        sub_class_of :Product
        equivalent_to data_some_values_from(:price, lte: 499)
        def badge = "お得"
      end
      concept(:Product) { property :price, type: :integer, multiple: false }
    end
    assert_equal @old.fingerprint, schema.fingerprint
    assert @old.diff(schema).directly_loadable?
    Dir.mktmpdir do |dir|
      path = @world.reason.save(File.join(dir, "example.json"))
      assert_equal "お得", schema.load_world(path).reason[:latte].badge
      data = JSON.parse(File.binread(path))
      data.delete("schema_fingerprint")
      File.binwrite(path, JSON.generate(data))
      assert_raises(ArgumentError) { @old.load_world(path) }
    end
  end

  def test_timeline_and_both_diff_forms_check_the_schema
    Dir.mktmpdir do |dir|
      path = File.join(dir, "saved.json")
      @world.timeline.save(path)
      assert_raises(ArgumentError) { @new.load_timeline(path) }
      [true, false].each do |compact|
        @old.new_world.fact_diff(@world).save(path, compact: compact)
        error = assert_raises(ArgumentError) { @new.load_fact_diff(path, base: @new.new_world) }
        assert_includes error.message, "schema_fingerprint"
      end
    end
  end

  def test_opaque_custom_rule_cannot_be_silently_omitted
    rule = Object.new
    def rule.satisfied?(*args) = false
    schema = Onto.define(prefix: @old.prefix) { concept(:Cheap) { equivalent_to rule } }
    assert_raises(ArgumentError) { schema.fingerprint }
    Dir.mktmpdir do |dir|
      assert_raises(ArgumentError) { schema.new_world.save(File.join(dir, "world.json")) }
    end
  end
end
