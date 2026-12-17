# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/provenance"
require "tmpdir"

class SourceWithdrawalTest < CafeTest
  def test_preview_reaches_dependent_individuals
    s = ProvenanceDemo.new_world.reason
    assert_equal %i[value closed], s.facts_from(:menu).map(&:kind)
    assert s.facts_from(:menu).frozen?
    assert_equal %i[menu supplier], s.essential_sources(:latte, :DairyFree)
    assert_equal [:supplier], s.essential_sources(:milk, :Dairy)
    assert_empty s.essential_sources(:milk, :PlantBased)
    assert_equal %i[milk latte], s.depends_on(:supplier)
    trial = s.without_source(:supplier)
    assert trial.success?
    assert_equal [:supplier], trial.diff.changed_sources
    assert_equal [:allergy_badge], trial.diff[:latte].removed_methods
    assert_equal :unknown, trial.snapshot.classify(:latte, :DairyFree)
    assert s[:latte].respond_to?(:allergy_badge)
    assert_raises(KeyError) { s.without_source(:missing) }
    assert_raises(KeyError) { s.facts_from(:missing) }
  end

  def test_multiple_citations_and_alternative_paths
    w = ProvenanceDemo.new_world
    w.source(:lab, name: "Lab")
    w.assert_not_type!(:milk, :Dairy, source: :lab)
    s = w.reason
    assert_equal [:menu], s.essential_sources(:latte, :DairyFree)
    copy = s.without_source(:supplier).snapshot
    assert_equal [:lab], copy.evidence(:milk, :Dairy).sources
    assert_equal :entailed, copy.classify(:latte, :DairyFree)
    w.retract_not_type!(:milk, :Dairy)
    w.assert_not_type!(:milk, :Dairy, source: :supplier)
    w[:milk].assert_type!(:Plant, source: :lab)
    assert_equal [:menu], w.reason.essential_sources(:latte, :DairyFree)
    assert_empty w.reason.essential_sources(:milk, :Dairy)
  end

  def test_missing_value_reopens_list_and_preserves_other_citations
    w = ProvenanceDemo.new_world
    w.source(:lab, name: "Lab")
    r = w[:latte]
    r.set!(:ingredients, %i[milk oat milk], source: :supplier)
    r.cite!(:value, :ingredients, :oat, :lab)
    r.close_property!(:ingredients, source: :menu)
    w.retract_source!(:supplier)
    assert_equal [:oat], r.ingredients
    refute r.closed?(:ingredients)
    assert_equal({ [:value, :ingredients, :oat] => [:lab] }, r.fact_sources)
    refute w.sources.key?(:supplier)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "world.json")
      w.save(path)
      assert w.reason.diff(Cafe.load_world(path).reason).empty?
    end
  end

  def test_false_negative_values_and_closure_only
    schema = Onto.define(prefix: "urn:withdraw:") do
      concept(:Item) do
        property :flag, type: :boolean
        property :parts, multiple: true
      end
    end
    w = schema.new_world
    w.source(:db, name: "DB")
    r = w.individual(:x)
    r.set!(:flag, false, source: :db)
    r.assert_not!(:flag, true, source: :db)
    r.close_property!(:parts, source: :db)
    w.retract_source!(:db)
    assert_nil r.flag
    assert_empty r.negative_assertions
    assert_empty r.fact_sources
    refute r.closed?(:parts)
  end
end
