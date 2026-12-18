# frozen_string_literal: true

require_relative "test_helper"

class RepairSearchTest < Minitest::Test
  Shop = Onto.define(prefix: "urn:search:") do
    concept :Member
    concept :Order do
      property :buyers, multiple: true
      property :pickup, type: :string
      property :takeout, type: :boolean
    end
    concept :Reward do
      sub_class_of :Order
      equivalent_to some_values_from(:buyers, is_a: :Member)
      def points = 10
    end
  end
  Checkout = Onto.profile(Shop) { target(:Order) { required_if :pickup, takeout: true } }
  Reward = Onto.contract(Shop) { responds_to :order, :points, provided_by: :Reward }

  def shop
    w = Shop.new_world
    %i[noise bob aya].each { |id| w.individual(id) }
    w.individual(:order, type: :Order).buyers = [:aya]
    w
  end

  def test_prioritizes_references_and_uses_only_safe_incremental_results
    w = shop
    options = { add: [[:type, :noise, :Member], [:type, :aya, :Member]], retract: [], max_trials: 1 }
    report = w.repairs_for(Reward, **options)
    assert_equal :aya, report.candidates.fetch(0).edits.first.id
    assert_equal({ incremental: 1, full: 0 }, report.diagnostics.inference_counts)
    assert report.truncated?
    w.assert_same!(:noise, :bob)
    report = w.repairs_for(Reward, **options)
    assert_equal({ incremental: 0, full: 1 }, report.diagnostics.inference_counts)
    assert_equal 10, report.candidates.fetch(0).snapshot[:order].points
  end

  def test_proof_guides_withdrawals_and_minimal_solutions_skip_larger_sets
    w = shop
    w[:aya].assert_type!(:Member)
    w[:noise].assert_type!(:Member)
    c = Onto.contract(Shop) { unknown :order, :Reward }
    r = w.repairs_for(c, retract: [[:type, :noise, :Member], [:type, :aya, :Member]],
                      max_changes: 2, max_trials: 2)
    assert_equal [:aya], r.candidates.map { |x| x.edits.first.id }
    assert_equal 2, r.trials
    refute r.truncated?
    assert_equal 1, w.repairs_for(c, max_trials: 1).candidates.size
  end

  def test_prioritizing_one_goal_does_not_reorder_array_values
    w = shop
    c = Onto.contract(Shop) do
      entails_value :order, :buyers, :bob
      entails_value :order, :buyers, :other
    end
    r = w.repairs_for(c, add: [[:value, :order, :buyers, :other], [:value, :order, :buyers, :bob]],
                       retract: [], max_changes: 2)
    assert_equal %i[aya other bob], r.candidates.first.to_world[:order].buyers
  end

  def test_random_small_worlds_match_exhaustive_search
    random = Random.new(65)
    20.times do |i|
      w = shop
      w[:order].takeout = random.rand(2).zero?
      w[:order].close_property!(:buyers) if random.rand(2).zero?
      w.assert_not_type!(:aya, :Member) if random.rand(2).zero?
      w[:bob].assert_type!(:Member) if random.rand(2).zero?
      add = [[:type, :aya, :Member], [:type, :noise, :Member], [:value, :order, :buyers, :bob],
             [:value, :order, :pickup, "12:00"], [:value, :order, :pickup, "13:00"]]
      add << [:type, :bob, :Member] unless w[:bob].asserted_types.include?(:Member)
      retract = []
      retract << [:not_a, :aya, :Member] if w[:aya].negative_types.include?(:Member)
      retract << [:closed, :order, :buyers] if w[:order].closed?(:buyers)
      retract << [:value, :order, :takeout, true] if w[:order].takeout && random.rand(2).zero?
      add.shuffle!(random: random)
      depth = 1 + i % 3
      r = w.repairs_for(Reward, add: add, retract: retract, validate: Checkout, require_valid: true,
                        max_changes: depth, max_trials: 1000, limit: 1000)
      refute r.truncated?
      actual = r.candidates.map do |candidate|
        assert candidate.snapshot.diff(candidate.to_world.reason).empty?
        candidate.edits.map { |e| [e.kind, e.id, e.field, e.value] }.to_set
      end
      expected = exhaustive(w, retract, add, depth)
      assert_equal expected, actual.to_set, "seed 65, world #{i}"
      assert_equal expected.size, actual.size
    end
  end

  private

  # 探索コードと独立に全組み合わせを実行し、全件推論後、最後に極小集合を選ぶ。
  def exhaustive(w, retract, add, depth)
    edits = retract.map { |kind, id, prop, value| [kind, id, prop, value] }
    edits += add.map { |kind, id, prop, value| [kind == :type ? :add_type : :add_value, id, prop, value] }
    valid = []
    1.upto(depth) do |size|
      edits.combination(size) do |subset|
        world = w.dup
        ok = subset.all? do |kind, id, prop, value|
          record = world[id]
          case kind
          when :not_a then record.retract_not_type!(prop)
          when :closed then record.open_property!(prop)
          when :value then record.retract_value!(prop, value)
          when :add_type then record.assert_type!(prop)
          when :add_value
            next false if record.closed?(prop)
            current = record.props[prop]
            next false unless current.nil? || current.is_a?(Array)
            record.set!(prop, current.nil? ? value : current + [value])
          end
          true
        end
        next unless ok

        s = world.reason
        valid << subset.to_set if Reward.validate(s).valid? && Checkout.validate(s).valid?
      rescue Onto::InconsistencyError, Onto::ProjectionError
        next
      end
    end
    valid.reject { |set| valid.any? { |other| other.proper_subset?(set) } }.to_set
  end
end
