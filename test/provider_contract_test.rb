# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shop"

class ProviderContractTest < Minitest::Test
  def setup
    @schema = Onto.define(prefix: "urn:provider:") do
      concept(:Regular) { def points = raise("never invoke") }
      concept(:Campaign) do
        sub_class_of :Regular
        def points = 30
      end
      concept(:Standard) { sub_class_of :Regular }
    end
    @w = @schema.new_world
    @w.individual(:order, type: :Standard)
    @guard = Onto.contract(@schema) { responds_to :order, :points, provided_by: :Regular }
  end

  def test_inherited_provider_and_override_without_conflict
    assert @guard.validate(@w.reason).valid?
    result = @w.transaction(ensure_contract: @guard, strict_methods: true) do |draft|
      draft[:order].assert_type!(:Campaign)
    end
    refute result.committed?
    assert_equal [:Campaign], result.violations.map(&:value)
    assert_equal [:Regular], @w.reason.method_providers(:order, :points)
    assert @w.transaction(ensure_contract: Onto.contract(@schema) { responds_to :order, :points }) { |d|
      d[:order].assert_type!(:Campaign)
    }.committed?
    assert_includes @w.reason.method_providers(:order, :points), :Regular
  end

  def test_spec_unknown_method_and_definition_errors
    assert_raises(ArgumentError) { Onto.contract(@schema) { responds_to :order, :points, provided_by: :Missing } }
    error = assert_raises(Onto::SpecFailure) do
      Onto.spec(@schema) do
        scenario("owner") do
          individual(:order, type: :Campaign)
          responds_to :order, :points, provided_by: :Regular
        end
      end
    end
    assert_includes error.message, "Campaign"
    @w[:order].retract_type!(:Standard)
    assert_equal false, @guard.validate(@w.reason).violations.first.value
  end

  def test_inferred_provider_required_during_repairs
    shop = ShopDemo.world
    contract = Onto.contract(shop.schema) { responds_to :order, :points, provided_by: :Reward }
    shop.assert_not_type!(:aya, :Member)
    report = shop.repairs(ensure_contract: contract)
    assert_equal [:not_a], report.candidates.map { |c| c.edits.first.kind }
    assert report.apply_to(shop, report.candidates.first).committed?
  end
end
