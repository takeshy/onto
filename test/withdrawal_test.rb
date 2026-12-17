# frozen_string_literal: true

require_relative "test_helper"

class WithdrawalTest < CafeTest
  def test_repair_reopens_list_like_source_withdrawal
    w = Cafe.new_world
    w.source(:menu, name: "Menu")
    w.individual(:milk, type: :Dairy)
    d = w.individual(:latte, type: :Drink)
    d.set!(:ingredients, [:milk], source: :menu)
    d.close_property!(:ingredients, source: :menu)
    baseline = w.reason
    d.assert_not!(:ingredients, :milk)
    report = w.repairs(baseline: baseline)
    choice = report.candidates.find { |c| c.edits.first.kind == :value }
    assert_equal :unknown, choice.snapshot.classify(:latte, :DairyFree)
    refute_respond_to choice.snapshot[:latte], :allergy_badge
    assert_equal [[:latte, :ingredients]], choice.opened_properties
    assert_includes choice.explain, "閉鎖を解除"
    assert_empty choice.added_types
    assert report.apply_to(w, choice).committed?
    refute w[:latte].closed?(:ingredients)
    assert w.reason.diff(choice.snapshot).empty?
    assert_equal baseline.without_source(:menu).snapshot.classify(:latte, :DairyFree),
                 w.reason.classify(:latte, :DairyFree)
  end

  def test_removal_of_duplicates_keeps_other_citations_and_replacement_is_distinct
    w = Cafe.new_world
    w.source(:menu, name: "Menu")
    w.individual(:oats, type: :Plant)
    d = w.individual(:latte, type: :Drink)
    d.set!(:ingredients, %i[milk oats milk], source: :menu)
    d.close_property!(:ingredients, source: :menu)
    d.retract_value!(:ingredients, :other)
    assert d.closed?(:ingredients)
    d.retract_value!(:ingredients, :milk)
    assert_equal [:oats], d.ingredients
    assert_equal({ [:value, :ingredients, :oats] => [:menu] }, d.fact_sources)
    assert_equal :unknown, w.reason.classify(:latte, :DairyFree)
    d.close_property!(:ingredients)
    d.ingredients = []
    assert_equal :entailed, w.reason.classify(:latte, :DairyFree)
  end

  def test_reports_new_memberships_and_methods_from_baseline
    w = Cafe.new_world
    w.individual(:latte, type: :Drink).ingredients = [:beans]
    r = w.individual(:beans, type: :Ingredient)
    baseline = w.reason
    r.assert_type!(:CoffeeBean)
    r.assert_not_type!(:CoffeeBean)
    choice = w.repairs(baseline: baseline).candidates.find { |c| c.edits.first.kind == :not_a }
    assert_equal [:ContainsCoffee], choice.added_types[:latte]
    assert_equal [:coffee_badge], choice.added_methods[:latte]
    assert choice.added_types.frozen?
    assert_nil w.repairs.candidates.first.added_types
  end
end
