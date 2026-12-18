# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shop"

class RepairDiagnosticsTest < Minitest::Test
  def setup
    @shop = ShopDemo.world
    @shop[:aya].retract_type!(:Member)
    @c = Onto.contract(@shop.schema) { responds_to :order, :points }
    @member = [:type, :aya, :Member]
  end

  def test_no_permission_and_provider_explanation
    r = @shop.repairs_for(@c, retract: [])
    assert_equal :no_edits, r.diagnostics.stop_reason
    assert_operator r.diagnostics.excluded[:not_permitted], :>, 0
    %w[points Reward buyer Member 試せる編集がありません].each { |s| assert_includes r.explain_failure, s }
    assert r.diagnostics.frozen?
    assert r.diagnostics.examples.values.all?(&:frozen?)
    assert_nil @shop.repairs_for(@c, add: [@member]).explain_failure
    assert_nil @shop.repairs.explain_failure
  end

  def test_limits_differ_from_exhaustion
    opts = { add: [[:type, :coffee, :Product], @member], retract: [], validate: ShopDemo::Checkout, require_valid: true }
    partial = @shop.repairs_for(@c, **opts, max_trials: 1)
    assert_equal :max_trials, partial.diagnostics.stop_reason
    assert_includes partial.explain_failure, "未探索"
    report = @shop.repairs_for(@c, **opts)
    assert_equal :exhausted, report.diagnostics.stop_reason
    assert_equal({ contract: 1, validation: 1 }, report.diagnostics.rejected)
    assert_includes report.explain_failure, "pickup"
    assert_equal report.trials, report.diagnostics.rejected.values.sum
  end

  def test_missing_protected_facts_sources_and_blocked_additions
    @shop.source(:db, name: "DB")
    @shop[:order].set!(:buyer, :aya, source: :db)
    r = @shop.repairs_for(@c, protect_sources: [:db], protect_facts: [[:type, :order, :Order]],
                             add: [[:value, :order, :buyer, :bob], [:type, :missing, :Member]], retract: [])
    assert_equal 1, r.diagnostics.excluded[:protected_source]
    assert_equal 1, r.diagnostics.excluded[:protected_fact]
    assert_equal 1, r.diagnostics.excluded[:missing_subject]
    assert_equal 1, r.diagnostics.rejected[:blocked]
    missing = @shop.repairs_for(@c, protect_facts: [@member])
    assert_equal 1, missing.diagnostics.excluded[:missing_fact]
    @shop.assert_not_type!(:aya, :Member)
    refuted = @shop.repairs_for(@c, add: [@member], retract: [])
    assert_equal 1, refuted.diagnostics.rejected[:inconsistent]
    assert_includes refuted.explain_failure, "Member"
  end
end
