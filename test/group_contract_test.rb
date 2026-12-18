# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shop"

class GroupContractTest < CafeTest
  def setup
    @shop = ShopDemo.world
    @before = @shop.reason
  end

  def rewards(baseline = nil)
    Onto.contract(@shop.schema) do
      each_instance_of :Reward, baseline: baseline do
        entails :Order
        responds_to :points, provided_by: :Reward
        entails_value :buyer, :aya
      end
    end
  end

  def test_dynamic_group_may_empty_but_baseline_protects_old_members
    dynamic = rewards
    guarded = rewards(@before)
    assert guarded.validate(@before).valid?
    result = @shop.transaction(ensure_contract: guarded) { |d| d[:aya].retract_type!(:Member) }
    refute result.committed?
    assert_equal %i[Reward points], result.violations.map(&:property)
    assert @shop.transaction(ensure_contract: dynamic) { |d| d[:aya].retract_type!(:Member) }.committed?
    refute guarded.validate(@shop.reason).valid?
    missing = guarded.validate(@shop.schema.new_world.reason)
    assert_equal [:missing], missing.violations.map(&:value).uniq
  end

  def test_inferred_new_members_and_repeated_validation
    c = rewards(@before)
    @shop.individual(:bob, type: :Member)
    @shop.individual(:next_order, type: :Order) do |o|
      o.items = [:coffee]
      o.buyer = :bob
      o.assert_not!(:buyer, :aya)
    end
    v = c.validate(@shop.reason).violations
    assert_equal [:next_order], v.map(&:id)
    assert_equal [:refuted], v.map(&:value)
    assert c.validate(@before).valid?
  end

  def test_group_filters_repairs_and_merges
    c = rewards(@before)
    other = @shop.dup
    other[:order].items = []
    assert_equal [:validation], @shop.merge(@shop.dup, other, ensure_contract: c).conflicts.map(&:kind).uniq
    @shop.assert_not_type!(:aya, :Member)
    assert_equal [:not_a], @shop.repairs(ensure_contract: c).candidates.map { |item| item.edits.first.kind }
  end

  def test_spec_counts_expanded_checks_and_validates_empty_groups
    result = Onto.spec(Cafe) do
      scenario("plants") do
        each_instance_of :Plant do
          refutes :Dairy
          unknown :CoffeeBean
          unknown_value :made_from, :x
        end
        individual(:a, type: :Plant)
        individual(:b, type: :Plant)
      end
    end
    assert_equal 6, result.assertions
    assert_raises(ArgumentError) { rewards(Cafe.new_world.reason) }
    assert_raises(ArgumentError) { Onto.contract(Cafe) { each_instance_of(:Drink) {} } }
    assert_raises(ArgumentError) { Onto.contract(Cafe) { each_instance_of(:Drink) { entails :Missing } } }
    assert_raises(ArgumentError) { Onto.contract(Cafe) { each_instance_of(:Drink) { refutes_value :price, nil } } }
  end
end
