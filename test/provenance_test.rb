# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/provenance"
require "tmpdir"

class ProvenanceTest < Minitest::Test
  def setup
    @world = ProvenanceDemo.new_world
  end

  def test_asserted_type_and_negative_type_reach_membership_method_and_conflict
    s = @world.reason
    assert_equal %i[menu supplier], s.method_evidence(:latte, :allergy_badge).sources
    assert_equal [:supplier], s.evidence(:milk, :Dairy).sources
    assert_equal [:menu], s.value_evidence(:latte, :ingredients, :milk).sources
    assert_includes s.explain(:latte, :DairyFree), "原材料メーカー"
    assert_includes s.evidence(:latte, :DairyFree).to_mermaid, "レシピ台帳"
    trial = s.what_if { |w| w[:milk].assert_type!(:Dairy, source: :menu) }
    refute trial.success?
    conflict = trial.conflicts.find { |c| c.kind == :exclusion }
    assert_equal %i[menu supplier], conflict.evidence.sources
    @world[:milk].retract_not_type!(:Dairy)
    @world[:milk].assert_type!(:PlantBased, source: :supplier)
    assert_equal %i[menu supplier], @world.reason.evidence(:latte, :DairyFree).sources
    assert_equal [], @world.reason.evidence(:milk, :Ingredient).sources
  end

  def test_replacement_and_retraction_do_not_leak_into_old_snapshots
    before = @world.reason
    copy = before.to_world
    copy.source(:vendor, name: "別のメーカー")
    copy[:milk].assert_not_type!(:Dairy, source: [:vendor, :supplier])
    delta = before.diff(copy.reason)
    assert_equal [:vendor], delta.changed_sources
    assert_equal [[:supplier], [:supplier, :vendor]], delta[:milk].changed_fact_sources[[:not_a, :Dairy, nil]]
    assert_equal :changed, delta[:milk].status
    assert_includes delta.explain, "vendor"
    refute before.sources.key?(:vendor)
    refute @world.sources.key?(:vendor)
    copy[:latte].ingredients = []
    assert_empty copy[:latte].fact_sources
    copy[:milk].retract_not_type!(:Dairy)
    assert_empty copy[:milk].fact_sources
    assert_empty copy.reason.evidence(:latte, :DairyFree).sources
    assert_equal %i[menu supplier], before.evidence(:latte, :DairyFree).sources
  end

  def test_sources_follow_inferred_edges_and_negative_assertions
    schema = Onto.define(prefix: "urn:origin:") do
      concept(:Item) do
        property :friend, symmetric: true
        property :flag, type: :boolean
      end
      concept(:Off) { equivalent_to has_value(:flag, false) }
    end
    w = schema.new_world
    w.source(:db, name: "Database")
    w.individual(:x).set!(:friend, :y, source: :db)
    w.individual(:y).set!(:flag, false, source: :db)
    w.assert_not!(:x, :flag, false, source: :db)
    s = w.reason
    assert_equal [:db], s.negative_evidence(:x, :flag, false).sources
    assert_equal [:db], s.evidence(:x, :Off).sources
    assert_equal [:db], s.evidence(:y, :Off).sources
    assert_equal [:db], s.relation_evidence(:y, :friend, :x).sources
    w.retract_not!(:x, :flag, false)
    assert_empty w.reason.evidence(:x, :Off).sources
  end

  def test_json_and_schema_preview_preserve_only_explicit_citations
    @world[:milk].assert_type!(:PlantBased, source: [:menu, :supplier])
    @world[:latte].set!(:note, "daily", source: :menu)
    @world.assert_not!(:milk, :price, 0, source: :supplier)
    s = @world.reason
    assert s.schema.diff(s.schema).preview(s).diff.empty?
    refute_includes s.to_turtle, "原材料メーカー"
    Dir.mktmpdir do |dir|
      path = s.save(File.join(dir, "world.json"))
      data = JSON.parse(File.binread(path))
      assert_equal "onto/world/5", data["format"]
      refute_includes File.binread(path), "DairyFree"
      copy = s.schema.load_world(path).reason
      assert s.diff(copy).empty?
      assert_equal [:supplier], copy.negative_evidence(:milk, :price, 0).sources
      data["citations"].first[-1] = ["missing"]
      File.binwrite(path, JSON.generate(data))
      assert_raises(ArgumentError) { s.schema.load_world(path) }
      data["citations"] = [["milk", "type", "Dairy", nil, ["supplier"]]]
      File.binwrite(path, JSON.generate(data))
      assert_raises(ArgumentError) { s.schema.load_world(path) }
    end
  end

  def test_validation_and_frozen_copies
    title = +"supplier"
    @world.source(:new, name: title)
    title.clear
    s = @world.reason
    assert_equal "supplier", s.sources[:new][:name]
    assert_raises(FrozenError) { s.sources[:new][:name].clear }
    assert_raises(FrozenError) { s.records[:milk].fact_sources.values.first.clear }
    assert_raises(ArgumentError) { @world.source(:new, name: "again") }
    assert_raises(ArgumentError) { @world[:milk].assert_type!(:Dairy, source: :missing) }
    assert_raises(ArgumentError) { @world[:latte].set!(:ingredients, [], source: []) }
    assert s.diff(@world.reason).empty?
    @world[:latte].open_property!(:ingredients)
    refute @world[:latte].fact_sources.key?([:closed, :ingredients, nil])
  end
end
