# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/provenance"

class ProofSetTest < CafeTest
  def setup
    w = ProvenanceDemo.new_world
    w.source(:farm, name: "Farm")
    w[:milk].assert_type!(:PlantBased, source: :farm)
    @s = w.reason
  end

  def test_two_paths_for_membership_and_refutation
    paths = @s.proofs(@s[:latte], :DairyFree)
    assert_equal 2, paths.size
    assert_same @s.evidence(:latte, :DairyFree), paths[0]
    assert_equal [%i[farm menu], %i[menu supplier]], paths.map(&:sources).sort
    assert paths.complete?
    assert paths.frozen?
    assert_equal [[:farm], [:supplier]], @s.proofs(:milk, :Dairy).map(&:sources).sort
    assert_empty @s.proofs(:milk, :CoffeeBean)
    assert @s.diff(@s.to_world.reason).empty?
  end

  def test_limits_and_invalid_arguments
    paths = @s.proofs(:latte, :DairyFree, limit: 1)
    assert paths.truncated?
    assert_equal 1, paths.length
    assert_equal 0, paths.trials
    paths = @s.proofs(:latte, :DairyFree, max_trials: 1)
    refute paths.complete?
    assert_equal 1, paths.trials
    assert_raises(ArgumentError) { @s.proofs(:latte, :DairyFree, limit: 0) }
    assert_raises(ArgumentError) { @s.proofs(:latte, :DairyFree, max_trials: 1.5) }
  end

  def test_no_proof_from_artificial_empty_closure
    paths = ProvenanceDemo.new_world.reason.proofs(:latte, :DairyFree)
    assert_equal 1, paths.size
    assert paths.complete?
    assert_equal %i[menu supplier], paths.first.sources
  end

  def test_cyclic_references_do_not_supply_their_own_proof
    w = Cafe.new_world
    %i[a b].each do |id|
      r = w.individual(id, type: :Ingredient)
      r.made_from = [id == :a ? :b : :a]
      r.close_property!(:made_from)
    end
    assert_empty w.reason.proofs(:a, :NonDairyIngredient)
    w.assert_not_type!(:a, :Dairy)
    assert_equal 1, w.reason.proofs(:b, :NonDairyIngredient).size
  end
end
