# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shifts"
require "tmpdir"

class PropertyExclusionsTest < Minitest::Test
  def schema(&block)
    Onto.define(prefix: "https://example.org/edges#", &block)
  end

  def conflict(w)
    error = assert_raises(Onto::InconsistencyError) { w.reason }
    item = error.conflicts.find { |c| c.kind == :negative_property }
    refute_nil item
    assert_equal 2, item.evidence.premises.size
    assert_includes item.to_mermaid, "e0 --> e1"
    item
  end

  def test_open_negative_is_retractable_and_snapshot_specific
    w = ShiftsDemo.new_world
    w[:aya].assert_not!(:assigned, w[:morning])
    before = w.reason
    assert_equal Set[[:assigned, :morning]], before.records[:aya].negative_assertions
    assert_equal :refuted, before.classify_value(:aya, :assigned, :morning)
    assert_equal :unknown, before.classify_value(:aya, :assigned, :night)
    assert_equal :refuted, before.classify(:aya, :Opener)
    assert_includes before.explain_not(:aya, :Opener), "明示した否定"
    assert_includes before.to_mermaid(:aya, :Opener), "明示した否定"
    assert_includes before.explain_not(:kei, :Opener), "排他性"
    assert_equal :negative_assertion, before.negative_evidence(:aya, :assigned, :morning).kind
    refute before.records[:aya].closed?(:assigned)
    refute_respond_to before[:aya], :duty
    w.retract_not!(:aya, :assigned, :morning)
    unknown = w.reason
    assert_equal :unknown, unknown.classify(:aya, :Opener)
    assert_nil unknown.negative_evidence(:aya, :assigned, :morning)
    assert_equal [[:assigned, :morning]], before.diff(unknown)[:aya].removed_negatives
    assert_equal [[:assigned, :morning]], unknown.diff(before)[:aya].added_negatives
    assert_includes before.diff(unknown).explain, "否定を撤回"
    w[:aya].assigned = :morning
    after = w.reason
    assert_equal :entailed, after.classify_value(:aya, :assigned, :morning)
    assert_equal "開店準備", after[:aya].duty
    assert_equal :refuted, before.classify(:aya, :Opener)
    assert_raises(FrozenError) { before.records[:aya].negative_assertions.first.clear }
  end

  def test_reflexive_applies_globally_and_feeds_existing_rules
    w = schema do
      concept :A do
        property :knows, reflexive: true, sub_property_of: :near, domain: :Person
        property :near
      end
      concept :Person
      concept(:Connected) { equivalent_to some_values_from(:near, is_a: :Person) }
    end.new_world
    w.individual(:x)
    s = w.reason
    assert_equal :reflexive, s.relation_evidence(:x, :knows, :x).kind
    assert s.instance_of?(:x, :Connected)
    assert_includes s.explain(:x, :Connected), "反射的"
    refute_includes s.facts_to_turtle, ":x :knows :x"
    w[:x].close_property!(:knows)
    assert_raises(Onto::InconsistencyError) { w.reason }
    w[:x].knows = :x
    assert_equal :value, w.reason.relation_evidence(:x, :knows, :x).kind
  end

  def test_incompatible_reflexive_axioms_do_not_need_an_asserted_individual
    s = schema do
      concept :A do
        property :p, reflexive: true, sub_property_of: :q
        property :q, asymmetric: true
      end
    end
    assert_includes conflict(s.new_world).to_text, "非対称性"
    s = schema do
      concept :A do
        property :p, reflexive: true, disjoint_with: :q
        property :q, reflexive: true
      end
    end
    assert_includes conflict(s.new_world).to_text, "排他"
    assert_empty ShiftsDemo::Cafe.new_world.reason.records
  end

  def test_asymmetry_forbids_reverse_and_self_and_proves_difference
    w = ShiftsDemo.new_world
    s = w.reason
    assert_equal :refuted, s.classify_value(:kei, :mentors, :aya)
    assert_equal :refuted, s.classify_value(:kei, :mentors, :kei)
    assert_equal :unknown, s.classify_value(:kei, :mentors, :morning)
    assert_equal :entailed, s.classify_value(:morning, :can_cover, :morning)
    assert s.different?(:aya, :kei)
    assert_includes s.negative_evidence(:kei, :mentors, :aya).to_text, "非対称性"
    w[:kei].mentors = :aya
    assert_includes conflict(w).to_text, "非対称性"
    w[:kei].mentors = nil
    w.assert_same!(:kei, :aya)
    assert_includes conflict(w).to_text, "同一"
  end

  def test_irreflexivity_allows_cycles_but_not_merged_endpoints
    w = ShiftsDemo::Cafe.new_world
    w.individual(:x).replaces = :y
    w.individual(:y).replaces = :x
    s = w.reason
    assert s.different?(:x, :y)
    assert_equal :irreflexive, s.negative_evidence(:y, :replaces, :y).kind
    w.assert_same!(:x, :y)
    assert_includes conflict(w).to_text, "非反射性"
  end

  def test_denials_travel_to_subproperties_inverses_symmetric_edges_and_aliases
    w = schema do
      concept :Node do
        property :p, sub_property_of: :top, inverse_of: :q
        property :top, symmetric: true
        property :q
        property :other, sub_property_of: :top
      end
    end.new_world
    %i[a b c d].each { |id| w.individual(id) }
    w.assert_same!(:a, :c)
    w.assert_same!(:b, :d)
    w.assert_not!(:a, :top, :b)
    s = w.reason
    assert_equal :refuted, s.classify_value(:d, :p, :c)
    assert_equal :refuted, s.classify_value(:d, :q, :c)
    text = s.negative_evidence(:d, :q, :c).to_text
    %w[同一性 逆関係 上位プロパティ 明示した否定].each { |label| assert_includes text, label }
    w[:d].q = :c
    assert_includes conflict(w).to_text, "明示した否定"
    w[:d].q = nil
    w[:a].retract_not!(:top, :b)
    w[:a].assert_not!(:p, :b)
    assert_equal :unknown, w.reason.classify_value(:a, :top, :b)
    assert_equal :unknown, w.reason.classify_value(:a, :other, :b)
  end

  def test_chain_and_inferred_identity_can_contradict_a_negative_assertion
    w = schema do
      property_chain [:p, :q], implies: :r
      concept :Node do
        property :p
        property :q
        property :r
        property :token, inverse_functional: true
      end
    end.new_world
    w.individual(:a).p = :b
    w.individual(:b).q = :c
    w.individual(:c).token = :t
    w.individual(:d).token = :u
    w.assert_not!(:a, :r, :d)
    snap = w.reason
    assert snap.different?(:c, :d)
    assert_equal :unknown, snap.classify_value(:b, :q, :u)
    refute snap.records.key?(:t)
    w[:d].token = :t
    text = conflict(w).to_text
    assert_includes text, "inverse_functional"
    assert_includes text, ":q"
  end

  def test_disjoint_properties_make_endpoints_distinct_and_feed_counts
    w = schema do
      disjoint_properties :east, :west, :north
      concept :Node do
        property :east, sub_property_of: :all
        property :west, sub_property_of: :all
        property :north, sub_property_of: :all
        property :all
      end
      concept(:Three) { equivalent_to min_cardinality(:all, 3) }
    end.new_world
    w.individual(:x) { |x| x.east = :a; x.west = :b; x.north = :c }
    w.individual(:y).west = :a
    snap = w.reason
    assert snap.instance_of?(:x, :Three)
    assert snap.different?(:x, :y)
    assert_equal :property_difference, snap.difference_evidence(:a, :b).kind
    assert_equal :refuted, snap.classify_value(:x, :west, :a)
    assert_equal :refuted, snap.classify_value(:x, :east, :b)
    assert_includes snap.explain(:x, :Three), "排他性"
    assert_equal 3, snap.to_turtle.scan("owl:propertyDisjointWith").length
    w[:x].east = :b
    assert_includes conflict(w).to_text, "排他性"
  end

  def test_has_value_requirement_is_checked_after_positive_inference
    w = ShiftsDemo.new_world
    w[:aya].assert_type!(:Opener)
    assert_includes conflict(w).to_text, "has_value"
    w.retract_not!(:aya, :assigned, :morning)
    assert_equal :required_value, w.reason.value_evidence(:aya, :assigned, :morning).kind
  end

  def data_schema
    schema do
      vocabulary :Roasts do
        term :Light
        term(:Medium) { broader :Light }
      end
      concept :A do
        property :cost, type: :integer, disjoint_with: :discount
        property :discount, type: :integer
        property :flag, type: :boolean, multiple: true
        property :note, type: :string
        property :roast, vocabulary: :Roasts
        property :link
      end
      concept(:Off) { equivalent_to has_value(:flag, false) }
      concept(:LightRoast) { equivalent_to has_value(:roast, :Light, include_narrower: true) }
    end
  end

  def test_literal_negation_and_disjoint_data_properties
    w = data_schema.new_world
    x = w.individual(:x)
    x.assert_not!(:flag, false)
    x.cost = 0
    x.assert_not!(:roast, :Light)
    s = w.reason
    assert_equal :refuted, s.classify(:x, :Off)
    assert_equal :unknown, s.classify_value(:x, :flag, true)
    assert_equal :unknown, s.classify(:x, :LightRoast)
    assert_equal :refuted, s.classify_value(:x, :discount, 0)
    x.assert_not!(:roast, :Medium)
    assert_equal :refuted, w.reason.classify(:x, :LightRoast)
    x.flag = true
    assert_equal :entailed, w.reason.classify_value(:x, :flag, true)
    x.flag = [false, true]
    assert_includes conflict(w).to_text, "false"
    x.flag = nil
    x.discount = 0
    assert_includes conflict(w).to_text, "排他性"
  end

  def test_facts_only_json_and_turtle_round_trips
    s = data_schema
    w = s.new_world
    x = w.individual(:x)
    w.individual(:alias)
    w.assert_same!(:x, :alias)
    note = +"冷たい"
    x.assert_not!(:note, note)
    note.clear
    x.assert_not!(:cost, 0)
    x.assert_not!(:flag, false)
    x.assert_not!(:link, :missing)
    x.assert_not!(:roast, :Light)
    x.discount = 3
    snap = w.reason
    assert_equal :refuted, snap.classify_value(:alias, :note, "冷たい")
    assert_raises(FrozenError) { snap.records[:x].negative_assertions.first.last.clear }
    ttl = snap.facts_to_turtle
    assert_equal 5, ttl.scan("owl:NegativePropertyAssertion").size
    assert_equal 2, ttl.scan("owl:targetIndividual").size
    assert_equal 3, ttl.scan("owl:targetValue").size
    refute_includes ttl, "owl:targetValue 3"
    assert snap.diff(s.world_from_turtle(ttl).reason).empty?
    assert_raises(ArgumentError) { s.world_from_turtle(ttl.sub("targetValue", "targetIndividual")) }
    assert_raises(ArgumentError) { s.world_from_turtle(ttl.sub("sourceIndividual :x", "sourceIndividual :missing")) }
    Dir.mktmpdir do |dir|
      path = File.join(dir, "world.json")
      snap.save(path)
      data = JSON.parse(File.binread(path))
      assert_equal "onto/world/3", data["format"]
      assert_equal 5, data["negative"].size
      assert snap.diff(s.load_world(path).reason).empty?
      data["negative"] << ["unknown", "flag", true]
      File.binwrite(path, JSON.generate(data))
      assert_raises(ArgumentError) { s.load_world(path) }
    end
  end

  def test_schema_preview_and_diff_keep_negative_facts
    old = schema { concept(:A) { property :p; property :q } }
    fresh = schema { concept(:A) { property :p, reflexive: true, disjoint_with: :q; property :q, asymmetric: true } }
    diff = old.diff(fresh)
    assert diff.storage_compatible?
    assert_equal [:reasoning], diff.changes.map(&:impact).uniq
    assert_equal 3, diff.changes.size
    w = old.new_world
    w.individual(:x)
    w.assert_not!(:x, :p, :x)
    preview = diff.preview(w.reason)
    refute preview.success?
    assert_equal :negative_property, preview.conflicts.first.kind
    copy = w.dup
    copy.retract_not!(:x, :p, :x)
    assert diff.preview(copy.reason).success?
    refute w.reason.diff(copy.reason).empty?
    assert_equal :refuted, w.reason.classify_value(:x, :p, :x)
  end

  def test_validations_and_turtle_declarations
    %i[reflexive irreflexive asymmetric].each do |flag|
      assert_raises(ArgumentError) { schema { concept(:A) { property :p, **{flag => 1} } } }
      assert_raises(ArgumentError) { schema { concept(:A) { property :p, type: :integer, **{flag => true} } } }
    end
    assert_raises(ArgumentError) { schema { concept(:A) { property :p, disjoint_with: :missing } } }
    assert_raises(ArgumentError) { schema { disjoint_properties :p } }
    assert_raises(ArgumentError) do
      schema { concept(:A) { property :p, disjoint_with: :q; property :q, type: :string } }
    end
    w = ShiftsDemo.new_world
    [nil, [], false, "morning"].each { |value| assert_raises(ArgumentError) { w.assert_not!(:aya, :assigned, value) } }
    assert_raises(ArgumentError) { w.assert_not!(:aya, :missing, :x) }
    ttl = w.to_turtle
    assert_includes ttl, ":mentors a owl:AsymmetricProperty ."
    assert_includes ttl, ":can_cover a owl:ReflexiveProperty ."
    assert_includes ttl, ":replaces a owl:IrreflexiveProperty ."
    assert_includes ttl, ":assigned owl:propertyDisjointWith :unavailable ."
    assert_equal ttl, w.reason.to_turtle
  end
end
