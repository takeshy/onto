# frozen_string_literal: true

require_relative "test_helper"

class ClassificationDiffTest < Minitest::Test
  def test_indirect_refutation_and_withdrawal_without_a_membership_change
    w = CafeDemo::CafeOntology.new_world
    w.individual(:latte, type: :Drink).ingredients = [:x]
    w.individual(:x, type: :Ingredient)
    trial = w.what_if { |copy| copy[:x].assert_type!(:Dairy) }
    delta = trial.diff[:latte]
    assert_equal :changed, delta.status
    assert_includes trial.diff.changed_ids, :latte
    assert_equal [:unknown, :refuted], delta.changed_classifications[:DairyFree]
    assert_includes delta.newly_refuted_types, :DairyFree
    assert delta.changed_classifications[:DairyFree].frozen?
    assert_includes trial.explain, "unknown → refuted"
    assert_includes trial.after.diff(trial.before)[:latte].no_longer_refuted_types, :DairyFree
  end

  def test_sparse_states_match_classify_including_disjoint_descendants
    w = CafeDemo::CafeOntology.new_world
    states = [:Ingredient, :Plant, :Dairy].map do |type|
      w.individual(:x, type: type)
      w.reason
    end
    states.product(states).each do |a, b|
      expected = {}
      w.schema.concepts.each_key do |type|
        pair = [a.classify(:x, type), b.classify(:x, type)]
        expected[type] = pair if pair.uniq.size == 2
      end
      assert_equal expected, a.diff(b)[:x].changed_classifications
    end
    assert_empty states.first.diff(w.schema.new_world.reason)[:x].changed_classifications
  end
end
