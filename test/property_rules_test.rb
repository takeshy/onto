# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/origins"

class PropertyRulesTest < Minitest::Test
  Menu = OriginsDemo::Menu

  def test_hierarchy_chain_and_symmetry_feed_projection_and_explanations
    world = OriginsDemo.new_world
    snap = world.reason
    latte = snap[:latte]
    assert_kind_of Menu::Product, latte
    assert_kind_of Menu::Ingredient, snap[:oat_milk]
    assert_equal [snap[:oat_milk]], latte.ingredients
    assert_equal [snap[:oats]], latte.derived_from
    assert_equal [latte], snap[:oats].source_for
    assert_equal [snap[:cookie]], latte.pairs_with
    assert_equal "オーツ麦由来", latte.grain_badge
    assert_equal [:latte], snap.subjects(:derived_from, :oats).map(&:id)
    assert_equal :symmetric, snap.relation_evidence(:latte, :pairs_with, :cookie).kind
    assert_equal :value, snap.relation_evidence(:cookie, :pairs_with, :latte).kind
    assert_equal :inverse, snap.relation_evidence(:oats, :source_for, :latte).kind

    proof = snap.relation_evidence(:latte, :derived_from, :oats)
    assert_equal :property_chain, proof.kind
    assert_equal [:sub_property, :value], proof.premises.map(&:kind)
    assert_equal [:ingredients, :made_from], proof.premises.map(&:predicate)
    assert_equal [proof], snap.shortest_path(:latte, :oats)
    assert_equal [:main_ingredients, :made_from], snap.shortest_path(:latte, :oats, inferred: false).map(&:predicate)
    assert_includes snap.explain_method(:latte, :grain_badge), "プロパティ連鎖"
    assert_includes proof.to_mermaid, "下位プロパティ"
    assert_includes snap.to_mermaid(:latte, :OatBased), '"inferred"'
    assert_raises(FrozenError) { proof.premises.clear }
    assert_raises(FrozenError) { latte.derived_from << snap[:cookie] }

    world[:latte].main_ingredients = []
    after = world.reason
    refute_respond_to after[:latte], :grain_badge
    assert_nil after[:oats].source_for
    change = snap.diff(after)[:latte]
    assert_includes change.removed_methods, :grain_badge
    assert_equal [[:oats], nil], change.changed_inferred_properties[:derived_from]
    assert_equal [snap[:oats]], latte.derived_from
    assert_equal "オーツ麦由来", latte.grain_badge
  end

  def test_exports_and_round_trips_keep_assertions_separate
    world = OriginsDemo.new_world
    snap = world.reason
    assert_equal world.to_turtle, snap.to_turtle
    assert_includes snap.to_turtle, ":main_ingredients rdfs:subPropertyOf :ingredients ."
    assert_includes snap.to_turtle, ":pairs_with a owl:SymmetricProperty ."
    assert_includes snap.to_turtle, ":derived_from owl:propertyChainAxiom ( :ingredients :made_from ) ."
    assert_includes snap.facts_to_turtle, ":latte :main_ingredients :oat_milk ."
    refute_includes snap.facts_to_turtle, ":latte :ingredients"
    refute_includes snap.facts_to_turtle, ":latte :derived_from"
    refute_includes snap.facts_to_turtle, ":latte :pairs_with"
    refute_includes snap.facts_to_turtle, ":oats :source_for"
    query = "ASK { :latte :derived_from :oats ; :pairs_with :cookie ; :ingredients :oat_milk }"
    assert snap.sparql(query)
    refute snap.sparql(query, inferred: false)
    assert snap.diff(Menu.world_from_turtle(snap.facts_to_turtle).reason).empty?
  end

  def test_late_middle_edge_and_another_chain_trigger_all_rules
    schema = Onto.define(prefix: "urn:paths:") do
      property_chain [:derived, :last], implies: :result
      property_chain [:first, :middle, :third], implies: :derived
      concept :Node do
        property :first
        property :middle
        property :third
        property :last
        property :derived, sub_property_of: :ancestor
        property :ancestor, transitive: true
        property :result, inverse_of: :back
        property :back
        property :detail, sub_property_of: :middle
        property :flag, type: :boolean
      end
      concept :Bridge do
        equivalent_to has_value(:flag, true)
        sub_class_of has_value(:detail, :c)
      end
    end
    ids = %i[a b c d e]
    [ids, ids.reverse].each do |order|
      w = schema.new_world
      order.each { |id| w.individual(id, type: :Node) }
      w[:a].first = :b
      w[:c].third = :d
      w[:d].last = :e
      w[:d].ancestor = :e
      w[:b].flag = true
      snap = w.reason
      assert_same snap[:e], snap[:a].result
      assert_same snap[:a], snap[:e].back
      assert_equal [:d, :e], snap[:a].ancestor.map(&:id)
      proof = snap.relation_evidence(:a, :derived, :d)
      assert_equal [:first, :middle, :third], proof.premises.map(&:predicate)
      assert_includes proof.to_text, "has_value"
      w[:b].flag = false
      assert_nil w.reason[:a].result
    end
  end

  def test_multiple_parents_cycles_and_explicit_duplicates
    schema = Onto.define(prefix: "urn:parents:") do
      concept :Item do
        property :role, sub_property_of: [:left, :right, :left]
        property :left, sub_property_of: :top
        property :right, sub_property_of: :top
        property :top, sub_property_of: :left
        property :peer, symmetric: true, inverse_of: :other
        property :other
      end
    end
    w = schema.new_world
    w.individual(:a, type: :Item).role = [:c, :b, :c]
    w[:a].top = [:x, :x, :b]
    w[:a].peer = :b
    w.individual(:b, type: :Item)
    snap = w.reason
    assert_equal [:x, :x, :b, :c], snap.property_value(:a, :top)
    assert_equal [:b, :c, :x], snap.property_value(:a, :left)
    assert_equal [:b, :c], snap.property_value(:a, :right)
    assert_equal [:c, :b, :c], snap.property_value(:a, :role)
    assert_equal :value, snap.relation_evidence(:a, :top, :b).kind
    assert_same snap[:a], snap[:b].peer
    assert_same snap[:b], snap[:a].other
    assert_same snap[:a], snap[:b].other
  end

  def test_unregistered_nodes_can_join_paths_and_supply_range_but_are_not_projected
    schema = Onto.define(prefix: "urn:missing:") do
      concept :Node do
        property :peer, symmetric: true, sub_property_of: :linked
        property :linked, range: :Linked
        property :via_peer
        property_chain [:peer, :peer], implies: :via_peer
      end
      concept :Linked
    end
    w = schema.new_world
    w.individual(:a, type: :Node).peer = :unknown
    w.individual(:b, type: :Node).peer = :unknown
    snap = w.reason
    assert_equal [:a, :b], snap[:a].via_peer.map(&:id)
    assert_equal :unknown, snap[:a].peer
    refute snap.individuals.key?(:unknown)
    assert_kind_of schema::Linked, snap[:a]
    assert_includes snap.explain(:a, :Linked), "対称性"
    assert_includes snap.explain(:a, :Linked), "下位プロパティ"
  end

  def test_closed_and_single_valued_properties_apply_to_inferred_edges
    %i[ingredients derived_from pairs_with].each do |prop|
      w = OriginsDemo.new_world
      w[:latte].close_property!(prop)
      error = assert_raises(Onto::InconsistencyError) { w.reason }
      assert_includes error.message, ":#{prop}"
    end
    w = OriginsDemo.new_world
    w[:latte].derived_from = [:alias]
    w[:latte].close_property!(:derived_from)
    assert_equal [:alias, :oats], w.reason.property_value(:latte, :derived_from)
    w.assert_different!(:alias, :oats)
    assert_raises(Onto::InconsistencyError) { w.reason }

    schema = Onto.define(prefix: "urn:single:") do
      concept :Item do
        property :parent, multiple: false
        property :detail, sub_property_of: :parent
      end
    end
    w = schema.new_world
    w.individual(:a).detail = [:b, :c]
    assert_raises(ArgumentError) { w.reason }
  end

  def test_recursive_chains_match_full_scan_in_either_registration_order
    schema = Onto.define(prefix: "urn:recursive:") do
      concept :Node do
        property :peer, symmetric: true, inverse_of: :back
        property :back
        property :detail, sub_property_of: :link
        property :link, transitive: true
        property :result
      end
      property_chain [:peer, :link], implies: :result
      property_chain [:result, :peer], implies: :result
    end
    ids = %i[a b c d e]
    random = Random.new(412)
    candidates = ids.product(schema.properties.keys, ids)
    24.times do
      facts = candidates.sample(10, random: random)
      expected = full_scan(facts)
      [ids, ids.reverse].each do |order|
        world = schema.new_world
        order.each { |id| world.individual(id) }
        facts.group_by { |s, p, _| [s, p] }.each do |(s, p), rows|
          world[s].public_send("#{p}=", rows.map(&:last))
        end
        snapshot = world.reason
        actual = candidates.select { |s, p, t| Array(snapshot.property_value(s, p)).include?(t) }
        assert_equal expected, actual.to_set, facts.inspect
      end
    end
  end

  private

  # 小さなグラフで、索引も処理待ちキューも使わず全組み合わせを検査する。
  def full_scan(facts)
    edges = facts.to_set
    joins = { [:link, :link] => :link, [:peer, :link] => :result, [:result, :peer] => :result }
    loop do
      known = edges.to_a
      known.each do |s, p, t|
        edges << [t, :peer, s] if p == :peer || p == :back
        edges << [t, :back, s] if p == :peer
        edges << [s, :link, t] if p == :detail
        known.each do |from, q, to|
          next unless from == t

          result = joins[[p, q]]
          edges << [s, result, to] if result
        end
      end
      return edges if edges.size == known.size
    end
  end
end
