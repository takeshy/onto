# frozen_string_literal: true

require "tmpdir"
require_relative "test_helper"
require_relative "../examples/accounts"

class AssertedIdentityTest < Minitest::Test
  Shop = AccountsDemo::Shop

  def test_transitive_identity_shares_types_references_and_methods_until_retracted
    world = AccountsDemo.new_world
    world.assert_same!(:store, :app)
    before = world.reason
    assert_equal Set[[:app, :store], [:app, :online]], before.asserted_identity_pairs
    assert_equal 3, before.identity_pairs.size
    assert before.same_as?(:store, :online)
    assert_equal "会員", before[:store].member_badge
    assert_equal [before[:receipt]], before[:online].purchases
    assert_equal [:store, :app, :online], before[:receipt].buyer.map(&:id)
    assert_equal 10, before[:receipt].points
    proof = before.identity_evidence(:store, :online)
    assert_equal 2, proof.premises.size
    assert_includes proof.to_mermaid, "明示"
    assert_includes before.explain_method(:receipt, :points), "同一性"
    assert_raises(FrozenError) { before.asserted_identity_pairs.first.clear }
    assert_raises(FrozenError) { world.asserted_identity_pairs.clear }

    world.retract_same!(:store, :app)
    after = world.reason
    refute after.same_as?(:store, :online)
    refute after.different?(:store, :online)
    refute_respond_to after[:store], :member_badge
    refute_respond_to after[:receipt], :points
    assert_nil after[:online].purchases
    assert_equal 10, before[:receipt].points
    assert_equal [:store], world[:receipt].buyer
    assert_empty world[:online].props
    diff = before.diff(after)
    assert_equal Set[[:app, :store]], diff.removed_asserted_identity_pairs
    assert_equal Set[[:app, :store], [:online, :store]], diff.removed_identity_pairs
    assert_includes diff[:receipt].removed_methods, :points
  end

  def test_redundant_assertions_are_editable_independently_of_the_proof_tree
    world = AccountsDemo.new_world
    before = world.reason
    world.assert_same!(:store, :online)
    triangle = world.reason
    assert_equal :asserted_identity, triangle.identity_evidence(:store, :online).premises.first.kind
    diff = before.diff(triangle)
    refute diff.empty?
    assert_empty diff.added_identity_pairs
    assert_equal Set[[:online, :store]], diff.added_asserted_identity_pairs
    assert_includes diff.explain, "同一性を明示"
    world.retract_same!(:online, :store)
    assert before.diff(world.reason).empty?

    world[:receipt].buyer = [:store, :online]
    world.retract_same!(:app, :online)
    proof = world.reason.identity_evidence(:online, :store)
    assert_includes proof.to_text, "functional"
    assert_equal 1, world.asserted_identity_pairs.size
    world[:receipt].buyer = [:store]
    refute world.reason.same_as?(:store, :online)
  end

  def test_aliases_without_records_and_explicit_reflexivity
    w = Shop.new_world
    w.assert_same!(:x, :x)
    w.assert_same!(:b, :a)
    w.assert_same!(:c, :b)
    w.assert_different!(:c, :d)
    early = w.reason
    assert_empty early.individuals
    assert early.same_as?(:a, :c)
    assert early.different?(:a, :d)
    assert_includes early.asserted_identity_pairs, [:x, :x]
    refute_includes early.identity_pairs, [:x, :x]
    assert_includes early.facts_to_turtle, ":x owl:sameAs :x ."
    assert_includes early.identity_evidence(:x, :x).to_text, "明示"
    w.individual(:a, type: :Member)
    w.individual(:c)
    snap = w.reason
    assert_equal "会員", snap[:c].member_badge
    refute snap.individuals.key?(:b)
    assert_raises(ArgumentError) { w.assert_same!(:a, "b") }
    assert_raises(ArgumentError) { w.retract_same!(:a, :"bad id") }
  end

  def test_disagreement_is_checked_at_reason_time
    world = AccountsDemo.new_world
    world.assert_different!(:online, :store)
    assert_includes world.to_turtle, "owl:sameAs"
    assert_raises(Onto::InconsistencyError) { world.reason }
    world.retract_different!(:store, :online)
    world[:store].assert_type!(:Guest)
    assert_raises(Onto::InconsistencyError) { world.reason }
    world.retract_same!(:app, :store)
    assert world.reason.different?(:online, :store)
  end

  def test_closed_universal_and_cardinality_use_aliases_without_projecting_extra_records
    schema = Onto.define(prefix: "urn:alias:") do
      concept :Box do
        property :items, multiple: true
      end
      concept(:Plant) { disjoint_with :Dairy }
      concept :Dairy
      concept(:OnlyPlants) { equivalent_to all_values_from(:items, is_a: :Plant) }
      concept(:NoMilk) { equivalent_to all_values_from(:items, not_a: :Dairy) }
      concept(:One) { equivalent_to exact_cardinality(:items, 1) }
    end
    world = schema.new_world
    box = world.individual(:box, type: :Box)
    box.items = [:unknown]
    box.close_property!(:items)
    world.individual(:copy)
    world.individual(:oats, type: :Plant)
    world.individual(:milk, type: :Dairy)
    world.assert_same!(:box, :copy)
    assert_includes world.reason.explain_not(:copy, :OnlyPlants), "未登録"
    world.assert_same!(:unknown, :oats)
    snap = world.reason
    assert_kind_of schema::OnlyPlants, snap[:box]
    assert_kind_of schema::OnlyPlants, snap[:copy]
    assert_kind_of schema::NoMilk, snap[:copy]
    assert_kind_of schema::One, snap[:copy]
    assert snap.different?(:unknown, :milk)
    assert_includes snap.explain(:copy, :OnlyPlants), "同一性"
    refute snap.records.key?(:unknown)
    refute snap.records[:copy].closed?(:items)
    world[:copy].items = [:milk]
    assert_raises(Onto::InconsistencyError) { world.reason }
  end

  def test_turtle_import_preserves_only_explicit_pairs_and_rejects_invalid_objects
    world = AccountsDemo.new_world
    world.assert_same!(:external, :unused)
    snap = world.reason
    facts = snap.facts_to_turtle
    assert_equal world.to_turtle, snap.to_turtle
    assert_equal 3, facts.scan("owl:sameAs").size
    refute_includes facts, ":online owl:sameAs :store"
    refute_includes facts, ":store a :Member"
    query = "ASK { :online <http://www.w3.org/2002/07/owl#sameAs> :store }"
    assert snap.sparql(query)
    refute snap.sparql(query, inferred: false)
    copy = Shop.world_from_turtle(facts).reason
    assert snap.diff(copy).empty?
    assert_equal snap.records.keys.sort, copy.records.keys.sort
    ['"name"', '<urn:foreign:name>', '[]'].each do |target|
      assert_raises(ArgumentError) { Shop.world_from_turtle(facts + "\n:online owl:sameAs #{target} .") }
    end
  end

  def test_json_compatibility_and_exact_validation
    world = AccountsDemo.new_world
    before = world.reason
    Dir.mktmpdir do |dir|
      path = File.join(dir, "world.json")
      world.retract_same!(:app, :store)
      world.retract_same!(:app, :online)
      world[:receipt].buyer = [:online, :store]
      world.reason.save(path)
      legacy = JSON.parse(File.binread(path))
      assert_equal "onto/world/1", legacy["format"]
      refute legacy.key?("same")
      assert_empty Shop.load_world(path).asserted_identity_pairs
      assert Shop.load_world(path).reason.same_as?(:online, :store)
      before.save(path)
      doc = JSON.parse(File.binread(path))
      assert_equal "onto/world/2", doc["format"]
      assert_equal [%w[app online], %w[app store]], doc["same"]
      assert before.diff(Shop.load_world(path).reason).empty?
      [doc.reject { |k, _| k == "same" }, legacy.merge("same" => []), doc.merge("same" => nil),
       doc.merge("same" => [["a"]]), doc.merge("same" => [["a", 1]])].each do |bad|
        File.binwrite(path, JSON.generate(bad))
        assert_raises(ArgumentError) { Shop.load_world(path) }
      end
      world.assert_same!(:online, :app)
      world.assert_different!(:online, :app)
      world.save(path)
      assert_raises(Onto::InconsistencyError) { Shop.load_world(path).reason }
    end
  end

  def test_schema_preview_and_editable_copy_keep_declarations_without_promoting_inferences
    world = AccountsDemo.new_world
    world.retract_same!(:app, :online)
    world[:receipt].buyer = [:online, :store]
    before = world.reason
    copy = world.with_term_replacements
    copy.retract_same!(:app, :store)
    assert world.reason.same_as?(:app, :store)
    refute copy.reason.same_as?(:app, :store)

    revised = Onto.define(prefix: Shop.prefix) do
      concept :Member
      concept :Customer
      concept(:Order) { property :buyer, multiple: true }
    end
    preview = Shop.diff(revised).preview(before)
    assert preview.success?, preview.explain
    assert_equal before.asserted_identity_pairs, preview.snapshot.asserted_identity_pairs
    assert preview.snapshot.same_as?(:store, :app)
    refute preview.snapshot.same_as?(:online, :store)
    assert_empty preview.diff.removed_asserted_identity_pairs
    assert_includes preview.diff.removed_identity_pairs, [:online, :store]
  end
end
