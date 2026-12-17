# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/cafe_spec"

class SpecTest < Minitest::Test
  Cafe = CafeDemo::CafeOntology

  def test_independent_scenarios
    result = CafeSpec.run
    assert_equal 3, result.scenarios
    assert_equal 5, result.assertions
  end

  def test_checks_run_after_edits_and_report_all_mismatches
    failure = assert_raises(Onto::SpecFailure) do
      Onto.spec(Cafe) do
        scenario "milk check" do
          entails :x, :DairyFree
          refutes :x, :Drink
          responds_to :x, :allergy_badge
          individual(:x, type: :Drink)
        end
      end
    end
    %w[milk unknown entailed allergy_badge ingredients].each { |word| assert_includes failure.message, word }
  end

  def test_inconsistent_is_specific_to_logical_inconsistency
    assert_raises(Onto::SpecFailure) do
      Onto.spec(Cafe) { scenario("valid") { inconsistent } }
    end
    assert_raises(Onto::SpecFailure) do
      Onto.spec(Cafe) do
        scenario("invalid") do
          individual(:x, type: [:Plant, :Dairy])
          entails :x, :Plant
        end
      end
    end
    assert_raises(ArgumentError) do
      Onto.spec(Cafe) do
        scenario("typo") do
          inconsistent
          individual(:x, type: :UnknownType)
        end
      end
    end
    assert_raises(ArgumentError) do
      Onto.spec(Cafe) do
        scenario("mixed") do
          inconsistent
          unknown :x, :Dairy
        end
      end
    end
    assert_raises(ArgumentError) { Onto.spec(Cafe) { scenario("empty") {} } }
    assert_raises(ArgumentError) { Onto.spec(Cafe) {} }
  end
end
