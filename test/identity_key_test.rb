# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/members"
require "tmpdir"

class IdentityKeyTest < Minitest::Test
  def schema(&block)
    Onto.define(prefix: "urn:keys:", &block)
  end

  def test_inverse_functionality_feeds_a_mixed_key_and_retraction_preserves_the_snapshot
    w = MembersDemo.new_world
    before = w.reason
    assert before.same_as?(:east, :west)
    assert before.same_as?(:app, :store)
    assert_equal "ゴールド会員", before[:store].gold_badge
    assert before[:store].is_a?(MembersDemo::Cafe::Gold)
    assert_equal [:Gold, :Member], before[:store].all_types.sort
    assert_equal [:west, :east], before[:store].shop.map(&:id)
    assert_same before[:east], before[:store].shop.last
    assert_equal [:west], w[:store].shop

    match = before.identity_evidence(:app, :store).premises.first
    assert_equal :has_key, match.kind
    assert_equal :Member, match.subject
    assert_equal [:shop, :number], match.object
    assert_equal [:inherited, :asserted], match.premises.take(2).map(&:kind)
    assert_equal [:west, :west, "A", "A"], match.premises.drop(2).map(&:object)
    assert_includes match.to_text, "inverse_functional"
    assert_includes match.to_mermaid, ":Member のキー"
    assert_includes match.to_mermaid, ":registry"
    assert_raises(FrozenError) { match.object.clear }
    assert_raises(FrozenError) { match.premises.last.object.clear }

    w[:west].registry = :other
    after = w.reason
    refute after.same_as?(:app, :store)
    refute after.different?(:app, :store)
    refute_respond_to after[:store], :gold_badge
    assert_equal Set[[:east, :west], [:app, :store]], before.diff(after).removed_identity_pairs
    assert_equal "ゴールド会員", before[:store].gold_badge
    assert_equal [:west, :east], before[:store].shop.map(&:id)
  end

  def test_one_common_value_per_property_is_enough_including_false
    w = schema do
      concept :A do
        has_key :flag, :codes, :items
        property :items
        property :codes, type: :integer
        property :flag, type: :boolean
      end
    end.new_world
    w.individual(:x, type: :A) { |x| x.items = [:i, :j]; x.codes = [1, 2]; x.flag = false }
    w.individual(:y, type: :A) { |y| y.items = [:j, :k]; y.codes = [2, 3]; y.flag = [true, false] }
    w.individual(:partial, type: :A) { |a| a.items = :j; a.codes = 2 }
    w.individual(:other, type: :A) { |a| a.items = :j; a.codes = 4; a.flag = false }
    w.individual(:outside) { |a| a.items = :j; a.codes = 2; a.flag = false }
    snap = w.reason
    assert_equal Set[[:x, :y]], snap.identity_pairs
    assert_equal [:j, :j, 2, 2, false, false], snap.identity_evidence(:x, :y).premises.first.premises.drop(2).map(&:object)
    refute snap.instance_of?(:outside, :A)
    refute snap.different?(:x, :other)
    refute snap.different?(:x, :partial)
    assert_nil snap.identity_evidence(:x, :partial)
    refute snap.records.key?(:j)
  end

  def test_alternative_keys_and_combining_facts_reach_the_same_fixed_point_in_any_order
    s = schema do
      concept :Account do
        has_key :shop, :number
        has_key :email
        property :email, type: :string
        property :number, type: :integer
        property :shop
      end
    end
    %i[a b c d].permutation.each do |order|
      w = s.new_world
      order.each { |id| w.individual(id, type: :Account) }
      w[:a].email = w[:b].email = "same"
      w[:a].shop = :east
      w[:b].number = 0
      w[:c].shop = [:east, :west]
      w[:c].number = [0, 1]
      w[:d].shop = :west
      w[:d].number = 1
      assert_equal 6, w.reason.identity_pairs.size, order.inspect
    end
  end

  def test_inferred_membership_and_required_values_are_available_to_keys
    w = schema do
      concept :Member do
        has_key :number
        equivalent_to has_value(:registered, true)
        sub_class_of has_value(:number, "fixed")
      end
      concept :Data do
        property :registered, type: :boolean
        property :number, type: :string
      end
    end.new_world
    w.individual(:x).registered = true
    w.individual(:y, type: :Member).number = "fixed"
    snap = w.reason
    assert snap.same_as?(:x, :y)
    proof = snap.identity_evidence(:x, :y).premises.first
    assert_equal [:inferred, :asserted, :required_value, :value], proof.premises.map(&:kind)
    assert_equal 1, w.schema.concepts[:Member].conditions.size
    w[:x].registered = nil
    refute w.reason.same_as?(:x, :y)
  end

  def test_inverse_functionality_uses_derived_edges_without_identifying_targets
    w = schema do
      concept :Node do
        property :tag, inverse_functional: true
        property :special, sub_property_of: :tag
        property :link
        property :code
        property_chain [:link, :code], implies: :tag
      end
    end.new_world
    w.individual(:a).special = :unregistered
    w.individual(:b).link = :middle
    w.individual(:middle).code = :unregistered
    w.individual(:c).tag = [:unregistered, :second]
    snap = w.reason
    assert snap.same_as?(:a, :b)
    assert snap.same_as?(:a, :c)
    refute snap.same_as?(:unregistered, :second)
    assert_includes snap.identity_evidence(:a, :b).to_text, ":special"
    assert_includes snap.identity_evidence(:a, :b).to_text, ":link"
    refute snap.records.key?(:unregistered)
  end

  def test_inverse_upper_bound_and_differences_can_drive_counts
    w = schema do
      concept :Node do
        property :tag, inverse_functional: true, inverse_of: :owner
        property :owner
        property :tags
      end
      concept(:OneOwner) { equivalent_to exact_cardinality(:owner, 1) }
      concept(:Pair) { equivalent_to min_cardinality(:tags, 2) }
    end.new_world
    w.individual(:a).tag = :x
    w.individual(:b).tag = :y
    w.individual(:x)
    w.individual(:y)
    w.individual(:box).tags = [:x, :y]
    refute w.reason.different?(:x, :y)
    w.assert_different!(:a, :b)
    snap = w.reason
    assert snap.instance_of?(:x, :OneOwner)
    assert snap.different?(:x, :y)
    assert snap.instance_of?(:box, :Pair)
    assert_equal :inverse_difference, snap.difference_evidence(:x, :y).kind
    assert_includes snap.explain(:box, :Pair), "inverse_functional"
    assert_includes snap.explain(:x, :OneOwner), "inverse_functional"
    w[:b].tag = :x
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_a_late_type_proof_on_sources_can_change_a_count
    w = schema do
      concept(:Pair) { equivalent_to min_cardinality(:tags, 2) }
      concept(:Left) { disjoint_with :Right }
      concept :Right do
        property :tags
        property :tag, inverse_functional: true
        property :flag, type: :boolean
        equivalent_to has_value(:flag, true)
      end
    end.new_world
    w.individual(:box).tags = [:x, :y]
    w.individual(:x)
    w.individual(:y)
    w.individual(:a, type: :Left).tag = :x
    w.individual(:b).tag = :y
    w[:b].flag = true
    assert w.reason.instance_of?(:box, :Pair)
    w[:b].flag = nil
    refute w.reason.instance_of?(:box, :Pair)
  end

  def test_aliases_of_individuals_do_not_merge_vocabulary_terms
    w = schema do
      vocabulary :Region do
        term :east
        term :west
      end
      concept :Member do
        property :region, vocabulary: :Region
        has_key :region
      end
    end.new_world
    w.individual(:a, type: :Member).region = :east
    w.individual(:b, type: :Member).region = :west
    w.assert_same!(:east, :west)
    refute w.reason.same_as?(:a, :b)
    w[:b].region = :east
    assert w.reason.same_as?(:a, :b)
  end

  def test_symmetric_inverse_functional_property_and_unregistered_sources
    w = schema do
      concept(:Node) { property :pair, symmetric: true, inverse_functional: true }
      concept(:Single) { equivalent_to max_cardinality(:pair, 1) }
    end.new_world
    w.individual(:node).pair = [:a, :b]
    snap = w.reason
    assert snap.same_as?(:a, :b)
    assert snap.instance_of?(:node, :Single)
    refute snap.records.key?(:a)
    refute snap.records.key?(:b)
  end

  def test_explicit_difference_conflicts_with_the_key_and_preserves_the_proof
    w = MembersDemo.new_world
    w.assert_different!(:app, :store)
    error = assert_raises(Onto::InconsistencyError) { w.reason }
    conflict = error.conflicts.first
    assert_equal :identity, conflict.kind
    assert_includes conflict.to_text, ":Member のキー"
    assert_includes conflict.to_mermaid, "inverse_functional"
    w[:store].number = []
    assert w.reason.different?(:app, :store)
  end

  def test_only_assertions_round_trip
    snap = MembersDemo.new_world.reason
    assert_includes snap.to_turtle, ":registry a owl:InverseFunctionalProperty ."
    assert_includes snap.to_turtle, ":Member owl:hasKey ( :shop :number ) ."
    refute_includes snap.to_turtle, "owl:sameAs"
    refute_includes snap.facts_to_turtle, "owl:hasKey"
    s = MembersDemo::Cafe
    assert snap.diff(s.world_from_turtle(snap.facts_to_turtle).reason).empty?
    Dir.mktmpdir do |dir|
      path = File.join(dir, "members.json")
      snap.save(path)
      copy = s.load_world(path)
      assert_empty copy.asserted_identity_pairs
      assert_equal [:west], copy[:store].shop
      assert snap.diff(copy.reason).empty?
    end
  end

  def test_definitions_are_checked_and_normalized
    [[], [:unknown], ["tag"]].each do |args|
      assert_raises(ArgumentError) { schema { concept(:A) { has_key(*args) } } }
    end
    assert_raises(ArgumentError) { schema { concept(:A) { property :tag, inverse_functional: 1 } } }
    assert_raises(ArgumentError) { schema { concept(:A) { property :tag, type: :string, inverse_functional: true } } }
    assert_raises(ArgumentError) do
      schema do
        concept(:A) { property :tag, inverse_functional: true }
        concept(:B) { property :tag }
      end
    end
    s = schema do
      concept(:A) { has_key :number, :shop, :number; has_key :shop, :number }
      concept(:Data) { property :shop; property :number, type: :integer }
    end
    assert_equal [[:shop, :number]], s.concepts[:A].keys
    assert_empty s.concepts[:A].conditions
    assert_raises(FrozenError) { s.concepts[:A].keys.clear }
    assert_equal 1, s.to_turtle.scan("owl:hasKey").size
  end

  def test_schema_diff_and_preview
    old = schema { concept(:A) { property :tag; property :code, type: :integer } }
    updated = schema do
      concept :A do
        property :tag, inverse_functional: true
        property :code, type: :integer
        has_key :code
      end
    end
    diff = old.diff(updated)
    assert diff.storage_compatible?
    assert_equal [[:concept, :A, :keys], [:property, :tag, :inverse_functional]], diff.changes.map(&:path)
    assert_equal [:reasoning], diff.changes.map(&:impact).uniq
    w = old.new_world
    %i[a b].each { |id| w.individual(id, type: :A).code = 0 }
    assert diff.preview(w.reason).snapshot.same_as?(:a, :b)
    w.assert_different!(:a, :b)
    assert_equal :identity, diff.preview(w.reason).conflicts.first.kind
  end
end
