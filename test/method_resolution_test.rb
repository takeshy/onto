# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/offers"

class MethodResolutionTest < Minitest::Test
  def schema(&block)
    Onto.define(prefix: "urn:methods:", &block)
  end

  def test_inferred_providers_use_ruby_order_and_explain_both_memberships
    w = OffersDemo.new_world
    w[:order].coupon = "SPRING"
    s = w.reason
    assert_equal "春のクーポン", s[:order].offer
    types = %i[CouponOffer MemberOffer]
    assert_equal types, s.method_providers(:order, :offer)
    assert_equal({ offer: types }, s.method_conflicts(s[:order]))
    assert_equal({ order: { offer: types } }, s.method_conflicts)
    proof = s.method_evidence(s[:order], :offer)
    assert_equal [:method, :order, :offer, :CouponOffer], [proof.kind, proof.subject, proof.predicate, proof.object]
    assert_equal [:inferred, :method_conflict], proof.premises.map(&:kind)
    assert_equal types, proof.premises.last.object
    assert_equal [:MemberOffer], proof.premises.last.premises.map(&:object)
    assert_equal proof.to_text, s.explain_method(:order, :offer)
    assert_match(/CouponOffer.*SPRING.*競合.*MemberOffer.*:member/m, proof.to_text)
    assert_includes proof.to_mermaid, "競合"
    assert_equal :MemberOffer, proof.to_h.dig(:premises, 1, :premises, 0, :object)
    assert_raises(FrozenError) { proof.premises.last.object.clear }
    assert_raises(FrozenError) { s.method_conflicts.clear }
    assert_raises(FrozenError) { s.method_conflicts(:order).clear }
    assert_raises(FrozenError) { s.method_providers(:order, :offer).reverse! }
  end

  def test_strict_mode_is_opt_in_and_collects_all_conflicts
    w = OffersDemo.new_world
    clean = w.reason(strict_methods: true)
    assert_same clean, clean.check_method_conflicts!
    assert_empty clean.method_conflicts
    assert_empty clean.method_conflicts(:order)
    w[:order].coupon = "SPRING"
    w.individual(:copy)
    w.assert_same!(:copy, :order)
    error = assert_raises(Onto::MethodConflictError) { w.reason(strict_methods: true) }
    refute_kind_of Onto::InconsistencyError, error
    assert_equal [:copy, :order], error.conflicts.keys.sort
    assert_equal w.reason.method_conflicts, error.conflicts
    assert_match(/:copy.*:offer.*:CouponOffer.*:MemberOffer/, error.message)
    assert_raises(FrozenError) { error.conflicts[:copy][:offer].clear }
    assert_raises(ArgumentError) { w.reason(strict_methods: :yes) }
    w.assert_not!(:order, :coupon, "SPRING")
    assert_raises(Onto::InconsistencyError) { w.reason(strict_methods: true) }
  end

  def test_multiple_inheritance_uses_include_order_and_explicit_overrides
    s = schema do
      concept :Override do
        sub_class_of :Both
        def label = [:child, super]
      end
      concept :Both do
        sub_class_of :Alpha
        sub_class_of :Zeta
      end
      concept(:Alpha) { def label = :alpha }
      concept(:Zeta) { def label = :zeta }
    end
    w = s.new_world
    w.individual(:both, type: :Both)
    w.individual(:child, type: :Override)
    snap = w.reason
    assert_equal :zeta, snap[:both].label
    assert_equal %i[Zeta Alpha], snap.method_conflicts(:both)[:label]
    assert_equal [:child, :zeta], snap[:child].label
    assert_equal %i[Override Zeta Alpha], snap.method_providers(:child, :label)
    assert_empty snap.method_conflicts(:child)
    refute_includes snap.explain_method(:child, :label), "競合"
  end

  def test_shared_ancestor_is_counted_once_and_a_parent_is_not_an_independent_competitor
    s = schema do
      concept(:Base) { def label = :base }
      concept(:Left) { sub_class_of :Base }
      concept(:Right) { sub_class_of :Base }
      concept :Special do
        sub_class_of :Base
        def label = :special
      end
      concept(:Other) { def label = :other }
    end
    w = s.new_world
    w.individual(:diamond, type: [:Left, :Right])
    w.individual(:other, type: [:Special, :Other])
    snap = w.reason
    assert_equal [:Base], snap.method_providers(:diamond, :label)
    assert_empty snap.method_conflicts(:diamond)
    assert_equal %i[Other Special Base], snap.method_providers(:other, :label)
    assert_equal %i[Other Special], snap.method_conflicts(:other)[:label]
  end

  def test_shared_property_readers_are_safe_but_a_custom_method_can_shadow_them
    s = schema do
      concept(:A) { property :code, type: :string }
      concept(:B) { property :code, type: :string }
      concept(:Custom) { def code = "custom" }
    end
    w = s.new_world
    w.individual(:x, type: %i[B A]).code = "raw"
    first = w.reason(strict_methods: true)
    assert_equal "raw", first[:x].code
    assert_equal %i[A B], first.method_providers(:x, :code)
    assert_empty first.method_conflicts
    w[:x].assert_type!(:Custom)
    second = w.reason
    assert_equal %i[A B Custom], second.method_conflicts(:x)[:code]
    assert_equal "raw", second[:x].code
  end

  def test_introspection_never_calls_business_methods_or_private_helpers
    helper = Module.new { def badge = raise("unexpected call") }
    s = schema do
      concept :Alpha do
        include helper
        def public_method(*) = raise("unexpected public_method")
        def singleton_class = raise("unexpected singleton_class")
        private
        def secret = true
      end
      concept :Beta do
        def badge = raise("unexpected call")
        private
        def secret = false
      end
    end
    w = s.new_world
    w.individual(:x, type: [:Beta, :Alpha])
    snap = w.reason
    assert_equal({ badge: [:Alpha, :Beta] }, snap.method_conflicts(:x))
    assert_equal :Alpha, snap.method_evidence(:x, :badge).object
    assert_empty snap.method_providers(:x, :secret)
    assert_empty snap.method_providers(:x, :object_id)
    assert_raises(ArgumentError) { snap.method_evidence(:x, :secret) }
    assert_raises(KeyError) { snap.method_conflicts(:missing) }
  end

  def test_an_inherited_helper_is_attributed_to_the_concept_that_included_it
    helper = Module.new { def badge = :helper }
    s = schema do
      concept(:Base) { include helper }
      concept(:Child) { sub_class_of :Base }
      concept(:Zeta) { def badge = :zeta }
    end
    w = s.new_world
    w.individual(:x, type: [:Child, :Zeta])
    snap = w.reason
    assert_equal :helper, snap[:x].badge
    assert_equal [:Base, :Zeta], snap.method_providers(:x, :badge)
    assert_equal :Base, snap.method_evidence(:x, :badge).object
    assert_equal [:Base, :Zeta], snap.method_conflicts(:x)[:badge]
  end

  def test_a_prepended_method_is_not_mistaken_for_an_automatic_reader
    helper = Module.new { def badge = :helper }
    s = schema do
      concept(:Base) { prepend helper; property :badge }
      concept(:Zeta) { property :badge }
    end
    w = s.new_world
    w.individual(:x, type: [:Base, :Zeta])
    snap = w.reason
    assert_equal :helper, snap[:x].badge
    assert_equal [:Base, :Zeta], snap.method_conflicts(:x)[:badge]
  end

  def test_schema_preview_detects_a_new_competitor_even_when_owner_and_types_are_unchanged
    build = lambda do |extra|
      schema do
        concept(:A) { def label = :a }
        concept(:B) { define_method(:label) { :b } if extra }
      end
    end
    old, fresh = build.call(false), build.call(true)
    w = old.new_world
    w.individual(:item, type: [:A, :B])
    result = old.diff(fresh).preview(w.reason)
    assert result.success?
    assert_equal [:item], result.diff.changed_ids
    change = result.diff[:item]
    assert_empty change.changed_method_owners
    assert_empty change.added_methods
    assert_empty change.added_types
    assert_equal({ label: [nil, [:A, :B]] }, change.changed_method_conflicts)
    assert_includes result.explain, "label の競合"
    assert_equal :a, result.after[:item].label
  end
end
