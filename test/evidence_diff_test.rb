# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/provenance"

class EvidenceDiffTest < CafeTest
  def test_source_replacement_reaches_the_method_even_when_types_stay
    w = ProvenanceDemo.new_world
    w.source(:lab, name: "Lab")
    before = w.reason
    diff = before.what_if do |copy|
      copy.retract_not_type!(:milk, :Dairy)
      copy.assert_not_type!(:milk, :Dairy, source: :lab)
    end.diff
    assert_equal %i[milk latte], diff.changed_ids
    assert_includes diff[:milk].changed_evidence, :Dairy
    change = diff[:latte]
    assert_empty change.changed_classifications
    assert_equal [:DairyFree], change.changed_evidence
    pair = [%i[menu supplier], %i[lab menu]]
    assert_equal({ DairyFree: pair }, change.changed_type_sources)
    assert_equal({ allergy_badge: pair }, change.changed_method_sources)
    assert_includes diff.explain, "allergy_badge の出典"
    assert change.changed_evidence.frozen?
    assert change.changed_method_sources[:allergy_badge].frozen?
    assert before.diff(w.reason).empty?
  end

  def test_different_path_with_same_sources
    before = ProvenanceDemo.new_world.reason
    change = before.what_if do |w|
      w.retract_not_type!(:milk, :Dairy)
      w[:milk].assert_type!(:Plant, source: :supplier)
    end.diff[:latte]
    assert change.changed?
    assert_equal [:DairyFree], change.changed_evidence
    assert_empty change.changed_method_sources
    assert_empty change.changed_type_sources
  end
end
