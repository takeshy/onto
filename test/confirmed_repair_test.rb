# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/shop"
require "tmpdir"

class ConfirmedRepairTest < Minitest::Test
  def setup
    @w = ShopDemo.world
    @w.source(:db, name: "Members")
    @w.source(:staff, name: "Staff")
    @w[:aya].retract_type!(:Member)
    @c = Onto.contract(@w.schema) { responds_to :order, :points }
    @member = [:type, :aya, :Member]
    @pickup = [:value, :order, :pickup, "12:30"]
    @report = @w.repairs_for(@c, add: [@member, @pickup], retract: [], max_changes: 2,
                             validate: ShopDemo::Checkout, require_valid: true)
    @candidate = @report.candidates.fetch(0)
  end

  def test_individual_sources_survive_recheck_storage_and_explain_method
    check = @report.recheck(@w, @candidate)
    result = check.apply_to(@w, confirmed_by: { @member => :db, @pickup => :staff })
    assert result.committed?
    s = result.snapshot
    assert_equal [:db], s.method_evidence(:order, :points).sources
    assert_equal [:Member], s.facts_from(:db).map(&:field)
    assert_equal [:pickup], s.facts_from(:staff).map(&:field)
    assert_includes s.depends_on(:db), :order
    refute_respond_to s.without_source(:db).after[:order], :points
    assert_equal 10, s.without_source(:staff).after[:order].points
    assert_empty @candidate.snapshot.facts_from(:db)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "shop.json")
      @w.save(path)
      assert @w.same_facts?(@w.schema.load_world(path))
    end
  end

  def test_one_source_covers_additions_only_and_joint_sources_keep_existing_citations
    @w[:order].set!(:items, [:tea], source: :staff)
    @w.assert_not_type!(:aya, :Member, source: :staff)
    r = @w.repairs_for(@c, add: [@member, [:value, :order, :items, :coffee]],
                       retract: [[:not_a, :aya, :Member]], max_changes: 3)
    s = r.apply_to(@w, r.candidates.first, confirmed_by: :db).snapshot
    assert_equal %i[Member items], s.facts_from(:db).map(&:field).sort
    assert_equal [:tea], s.facts_from(:staff).map(&:value)
    @w[:aya].retract_type!(:Member)
    again = @w.repairs_for(@c, add: [@member], retract: [])
    assert again.apply_to(@w, again.candidates.first, confirmed_by: [:db, :staff]).committed?
    assert_equal [:db, :staff], @w[:aya].fact_sources[[:type, :Member, nil]]
  end

  def test_rejects_partial_extra_invalid_stale_and_failed_validation_atomically
    old = @w.dup
    [:unknown, [], { @member => :db }, { @member => :db, @pickup => :absent },
     { @member => :db, @pickup => :staff, [:type, :order, :Order] => :db }].each do |bad|
      assert_raises(ArgumentError) { @report.apply_to(@w, @candidate, confirmed_by: bad) }
      assert @w.same_facts?(old)
    end
    extra = Onto.contract(@w.schema) { refutes :aya, :Member }
    refute @report.apply_to(@w, @candidate, confirmed_by: :db, ensure_contract: extra).committed?
    assert @w.same_facts?(old)
    @w[:coffee].price = 800
    assert @report.apply_to(@w, @candidate, confirmed_by: :db).stale?
    assert_empty @w.reason.facts_from(:db)
  end

  def test_withdrawal_only_has_nothing_to_confirm
    @w.assert_not_type!(:order, :Order)
    r = @w.repairs
    assert_raises(ArgumentError) { r.apply_to(@w, r.candidates.first, confirmed_by: :staff) }
  end
end
