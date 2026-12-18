# frozen_string_literal: true

require_relative "test_helper"
require_relative "../benchmark/reason"

class DefinitionIndexTest < Minitest::Test
  class FullScan < Onto::Reasoner
    private

    def classify_individual(id, _candidates)
      super(id, @schema.concepts.values.select { |meta| !meta.axioms.empty? || meta.refutable? })
    end
  end

  def test_only_matching_definitions_are_visited
    world = ReasonBenchmark.codes(1, 100)
    snapshot = world.reason
    index = world.schema.definition_index
    assert_equal 100, index.definitions.size
    record = snapshot.records.fetch(:item0)
    relations = Onto::Relations.new(world.schema, snapshot.records)
    assert_equal [:Code0], index.candidates(record, relations).map(&:name)
    world[:item0].code = "99"
    assert_equal [:Code99], world.reason[:item0].inferred_types
    assert_equal [:Code0], snapshot[:item0].inferred_types
  end

  def test_matches_full_scan_including_evidence_order_and_refutations
    schema = Onto.define(prefix: "urn:codes:") do
      concept(:Featured) do
        sub_class_of :Code2
        equivalent_to has_value(:enabled, false)
      end
      concept(:Item) do
        property :code, type: :integer, multiple: true
        property :excluded, type: :integer, multiple: true, disjoint_with: :code
        property :enabled, type: :boolean
      end
      8.times { |i| concept(:"Code#{i}") { equivalent_to has_value(:code, i) } }
      concept(:NotEnabled) { equivalent_to has_value(:enabled, false) }
      concept(:NeedsCode) { sub_class_of has_value(:code, 0) }
    end
    random = Random.new(1729)
    32.times do
      world = schema.new_world
      %i[a b c].shuffle(random: random).each do |id|
        item = world.individual(id, type: [:Item, :NeedsCode].sample(random: random))
        item.code = [1, 2, 3, 4].sample(random.rand(5), random: random)
        item.excluded = [5, 6].sample(random.rand(3), random: random)
        item.enabled = false if random.rand(2).zero?
      end
      world.assert_not!(:b, :code, 7)
      world.assert_same!(:a, :b)
      snapshot = world.reason
      full = FullScan.new(schema, snapshot.records, snapshot.different_pairs,
                          asserted_identity_pairs: world.asserted_identity_pairs).run
      assert_empty full.diff(snapshot).changed_ids
      assert_equal :refuted, snapshot.classify(:a, :Code7)
      snapshot.records.each_key do |id|
        assert_equal full[id].all_types, snapshot[id].all_types
        assert_equal schema.concepts.keys.map { |type| full.classification(id, type) },
                     schema.concepts.keys.map { |type| snapshot.classification(id, type) }
      end
    end
  end

  def test_absence_can_still_be_refuted_by_ranges_closure_or_another_requirement
    schema = Onto.define(prefix: "urn:bounds:") do
      concept :Limited do
        property :price, type: :integer
        property :link, multiple: true
        property :code, type: :string
        sub_class_of data_all_values_from(:price, lt: 500)
      end
      concept(:High) { equivalent_to has_value(:price, 600) }
      concept(:Linked) { equivalent_to has_value(:link, :target) }
      concept(:Red) { equivalent_to has_value(:code, "red") }
      concept(:Blue) { equivalent_to has_value(:code, "blue") }
      concept :Combination do
        equivalent_to has_value(:code, "blue")
        sub_class_of has_value(:link, :target)
      end
    end
    world = schema.new_world
    world.individual(:item, type: :Limited).close_property!(:link)
    snapshot = world.reason
    %i[High Linked Combination].each { |type| assert_equal :refuted, snapshot.classify(:item, type) }
    # Blue と Combination の同値定義は同じ。空の閉鎖と矛盾する必要条件は両方に効く。
    assert_equal :entailed, schema.subsumption(:Blue, :Combination)
    assert_equal :refuted, snapshot.classify(:item, :Blue)
    assert_includes snapshot.explain_not(:item, :Blue), ":Combination"
    assert_equal :unknown, snapshot.classify(:item, :Red)
    world[:item].open_property!(:link)
    assert_equal :unknown, world.reason.classify(:item, :Blue)
  end

  def test_narrower_terms_in_multiple_buckets_and_multiple_negative_edges
    schema = Onto.define(prefix: "urn:terms:") do
      vocabulary :Menu do
        term(:Coffee) { pref_label "Coffee" }
        term :Latte do
          pref_label "Latte"
          broader :Coffee
        end
      end
      concept(:Item) { property :kind, vocabulary: :Menu, multiple: true }
      concept(:Coffee) { equivalent_to has_value(:kind, :Coffee, include_narrower: true) }
      concept(:Latte) { equivalent_to has_value(:kind, :Latte) }
    end
    world = schema.new_world
    world.individual(:a).kind = [:Latte]
    world.individual(:b).kind = %i[Latte Coffee]
    world.individual(:c)
    world.assert_not!(:c, :kind, :Coffee)
    snapshot = world.reason
    %i[a b].each { |id| assert_equal %i[Coffee Latte], snapshot[id].all_types }
    assert_equal :unknown, snapshot.classify(:c, :Coffee)
    world.assert_not!(:c, :kind, :Latte)
    assert_equal :refuted, world.reason.classify(:c, :Coffee)
  end

  def test_disjoint_pairs_keep_declaration_order_and_are_checked_once
    schema = Onto.define(prefix: "urn:pairs:") do
      concept(:A) { disjoint_with :C }
      concept(:B) { disjoint_with :C }
      concept(:C)
      concept(:Both) do
        sub_class_of :B
        sub_class_of :A
      end
      8.times { |i| concept(:"Unused#{i}") { disjoint_with :C } }
    end
    world = schema.new_world
    item = world.individual(:x, type: :Both)
    assert schema.concepts_disjoint?(:C, :Both)
    assert_equal :A, world.reason.exclusion_evidence(:x, :C).subject
    item.assert_type!(:C)
    error = assert_raises(Onto::InconsistencyError) { world.reason }
    assert_equal %i[A B], error.conflicts.map { |conflict| conflict.evidence.premises.first.subject }
  end

  def test_extension_order_is_shared_but_hooks_run_on_every_new_instance
    hooks = []
    schema = Onto.define(prefix: "urn:hooks:") do
      concept(:Item) { define_singleton_method(:extended) { |obj| hooks << obj } }
    end
    world = schema.new_world
    %i[a b].each { |id| world.individual(id, type: :Item) }
    before, after = world.reason, world.reason
    assert_equal [before[:a], before[:b], after[:a], after[:b]], hooks
    assert_equal 4, hooks.uniq.size
    assert hooks.all?(&:frozen?)
  end
end
