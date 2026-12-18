# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/upgrade"

class SchemaContractTest < Minitest::Test
  def schema(&block) = Onto.define(prefix: "urn:migrate:", &block)

  def test_loss_of_inferred_membership_is_reviewable_and_baseline_is_preserved
    old, fresh = UpgradeDemo::V2, UpgradeDemo::V1
    w = old.new_world
    w.individual(:latte).category = :Latte
    before = w.reason
    calls = 0
    protect = Onto.contract(old) do
      each_instance_of :CoffeeProduct, baseline: before do
        calls += 1
        responds_to :coffee_label, provided_by: :CoffeeProduct
      end
      entails_value :latte, :category, :Latte
    end
    preview = old.diff(fresh).preview(before, ensure_contract: protect)
    refute preview.success?
    assert_empty preview.before_contract_violations
    assert_equal %i[CoffeeProduct coffee_label], preview.contract_violations.map(&:property)
    assert_equal [:contract], preview.issues.map(&:stage).uniq
    assert_equal [:latte], preview.diff.changed_ids
    refute_respond_to preview.after[:latte], :coffee_label
    assert_respond_to before[:latte], :coffee_label
    assert_equal preview.contract_violations, protect.for_schema(fresh).validate(preview.after).violations
    assert_equal 1, calls
    assert_raises(ArgumentError) { protect.validate(preview.after) }
  end

  def test_new_schema_can_fix_an_existing_violation
    old, fresh = UpgradeDemo::V1, UpgradeDemo::V2
    c = Onto.contract(old) { entails :latte, :CoffeeProduct }
    preview = old.diff(fresh).preview(UpgradeDemo.sample, ensure_contract: [c])
    assert preview.success?
    assert_equal [:unknown], preview.before_contract_violations.map(&:value)
    assert_empty preview.contract_violations
    assert preview.contract_violations.frozen?
  end

  def test_invalid_contract_migration_is_distinct_from_failure_after_reasoning
    old = schema do
      concept(:A) { property :cost, type: :integer }
      concept :B
    end
    fresh = schema { concept :A }
    contracts = [
      Onto.contract(old) { unknown :x, :B },
      Onto.contract(old) { each_instance_of(:A) { unknown_value :cost, 5 } },
      Onto.contract(old) { each_instance_of(:B) { entails :A } },
      Onto.contract(old) { responds_to :x, :price, provided_by: :B }
    ]
    p = old.diff(fresh).preview(old.new_world.reason, ensure_contract: contracts)
    refute p.success?
    assert_equal [:contract_migration] * 4, p.issues.map(&:stage)
    assert_nil p.contract_violations
    assert_nil p.snapshot
    wrong = schema { concept(:A) { property :cost, type: :string } }
    assert_raises(ArgumentError) { contracts[1].for_schema(wrong) }
    assert_raises(ArgumentError) { contracts[0].for_schema(UpgradeDemo::V1) }
    assert_raises(ArgumentError) { fresh.diff(old).preview(fresh.new_world.reason, ensure_contract: contracts) }
  end

  def test_changing_selected_provider_and_losing_derived_relation
    old = schema do
      concept(:A) do
        property :peer, symmetric: true
        def points = 1
      end
      concept(:B) { sub_class_of :A }
    end
    fresh = schema do
      concept(:A) do
        property :peer
        def points = 1
      end
      concept(:B) do
        sub_class_of :A
        def points = 2
      end
    end
    w = old.new_world
    w.individual(:a, type: :B).peer = :b
    w.individual(:b)
    c = Onto.contract(old) do
      responds_to :a, :points, provided_by: :A
      entails_value :b, :peer, :a
    end
    p = old.diff(fresh).preview(w.reason, ensure_contract: c)
    assert_empty p.before_contract_violations
    assert_equal [:B, :unknown], p.contract_violations.map(&:value)
    assert_equal 2, p.after[:a].points
  end

  def test_inconsistent_target_does_not_report_contract_success
    old = schema { concept :A; concept :B }
    fresh = schema do
      concept(:A) { disjoint_with :B }
      concept :B
    end
    w = old.new_world
    w.individual(:x, type: %i[A B])
    c = Onto.contract(old) { entails :x, :A }
    preview = old.diff(fresh).preview(w.reason, ensure_contract: c)
    assert_equal [:reasoning], preview.issues.map(&:stage)
    refute_empty preview.conflicts
    assert_nil preview.contract_violations
  end
end
