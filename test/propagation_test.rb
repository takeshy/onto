# frozen_string_literal: true

require_relative "test_helper"
require_relative "../benchmark/reason"

class PropagationTest < Minitest::Test
  def test_chain_reaches_the_same_fixed_point_in_either_registration_order
    [true, false].each do |reverse|
      world = ReasonBenchmark.chain(300, reverse: reverse)
      before = world.reason
      assert_equal 300, before.instances_of(:Reachable).size
      assert_includes before.explain(:n0, :Reachable), ":n299"
      world[:n149].next_node = nil
      assert_equal 150, world.reason.instances_of(:Reachable).size
      assert_kind_of ReasonBenchmark::Chain::Reachable, before[:n0]
    end
  end

  def test_dependency_index_includes_inferred_inverse_edges_and_parent_rechecks
    schema = Onto.define(prefix: "urn:chain:") do
      concept :Highlighted do
        sub_class_of :Selected
        equivalent_to has_value(:flag, true)
      end
      concept :Selected do
        equivalent_to some_values_from(:outgoing, is_a: :Selected)
      end
      concept :Node do
        property :flag, type: :boolean
        property :incoming, inverse_of: :outgoing
        property :outgoing
      end
    end
    world = schema.new_world
    world.individual(:first, type: :Node).flag = true
    world.individual(:second).incoming = :first
    world.individual(:third).incoming = :second
    world.individual(:last, type: :Selected).incoming = :third
    snap = world.reason
    assert_kind_of schema::Highlighted, snap[:first]
    assert_includes snap.explain(:first, :Highlighted), "逆関係"
    assert_equal 4, snap.instances_of(:Selected).size
  end

  def test_inferred_disjointness_affects_counts_and_universals
    schema = Onto.define(prefix: "urn:ingredients:") do
      concept(:Blend) { equivalent_to min_cardinality(:parts, 2) }
      concept(:Safe) { equivalent_to all_values_from(:contents, not_a: :Dairy) }
      concept :Oat do
        disjoint_with :Dairy
        equivalent_to has_value(:code, "oat")
      end
      concept :Ingredient do
        property :parts, multiple: true
        property :contents, multiple: true
        property :code, type: :string
      end
      concept :Dairy
    end
    world = schema.new_world
    world.individual(:blend).parts = [:milk, :oat]
    world.individual(:safe).contents = [:oat]
    world[:safe].close_property!(:contents)
    world.individual(:milk, type: :Dairy)
    world.individual(:oat, type: :Ingredient).code = "oat"
    snap = world.reason
    assert_kind_of schema::Blend, snap[:blend]
    assert_kind_of schema::Safe, snap[:safe]
    assert_includes snap.explain(:safe, :Safe), ":Oat"
    assert_includes snap.explain(:blend, :Blend), ":Oat"
  end

  def test_extension_without_dependency_metadata_can_observe_an_unrelated_record
    custom = Class.new do
      def satisfied?(ctx, id)
        id == :watcher && ctx.instance_of?(:signal, :Ready)
      end
    end.new
    schema = Onto.define(prefix: "urn:watch:") do
      concept(:Alert) { equivalent_to custom }
      concept :Ready do
        property :enabled, type: :boolean
        equivalent_to has_value(:enabled, true)
      end
    end
    world = schema.new_world
    world.individual(:watcher)
    world.individual(:signal).enabled = true
    assert_kind_of schema::Alert, world.reason[:watcher]
  end

  def test_random_graphs_match_full_scan_with_cycles_and_unregistered_targets
    random = Random.new(27)
    ids = Array.new(18) { |i| :"id#{i}" }
    schema = Onto.define(prefix: "urn:random:") do
      concept :Node do
        property :links, multiple: true, inverse_of: :incoming
        property :incoming, multiple: true
      end
      concept :Reachable do
        sub_class_of :Node
        equivalent_to some_values_from(:links, is_a: :Reachable)
      end
    end
    60.times do |i|
      world = schema.new_world
      seeds = ids.sample(random.rand(1..4), random: random)
      graph = ids.to_h { |id| [id, []] }
      ids.shuffle(random: random).each do |id|
        rec = world.individual(id, type: seeds.include?(id) ? :Reachable : :Node)
        rec.links = (ids + [:missing]).sample(random.rand(4), random: random)
        rec.incoming = ids.sample(random.rand(2), random: random)
        graph[id].concat(rec.links)
        rec.incoming.each { |source| graph[source] << id }
      end

      expected = seeds.to_set
      loop do
        size = expected.size
        graph.each { |id, targets| expected << id if targets.any? { |target| expected.include?(target) } }
        break if expected.size == size
      end
      assert_equal expected, world.reason.instances_of(:Reachable).map(&:id).to_set, "graph #{i}"
    end
  end
end
