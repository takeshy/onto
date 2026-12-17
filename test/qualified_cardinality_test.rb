# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/sets"

class QualifiedCardinalityTest < Minitest::Test
  Menu = SetsDemo::Menu

  def test_open_lower_bound_closed_upper_bound_and_retraction
    w = SetsDemo.new_world
    open = w.reason
    assert_kind_of Menu::EnoughDrinks, open[:set]
    refute_kind_of Menu::SmallSet, open[:set]
    refute_respond_to open[:set], :coupon
    assert_includes open.explain_not(:set, :DrinkPair), "閉鎖"
    refute_includes open.to_mermaid(:set, :DrinkPair), '"inferred"'

    w[:set].close_property!(:items)
    before = w.reason
    assert_equal "ドリンク2杯割引", before[:set].coupon
    proof = before.evidence(:set, :DrinkPair).premises.last
    assert_equal :exact_cardinality, proof.kind
    assert_equal({ count: 2, is_a: :Drink }, proof.object)
    assert proof.object.frozen?
    witnesses = proof.premises.first.premises.select { |p| p.kind == :qualified_value }
    assert_equal [:latte, :tea], witnesses.map(&:object)
    assert_includes before.explain_method(:set, :coupon), ":Dessert と :Drink は排他的"
    assert_includes proof.to_mermaid, ":Latte"
    assert_includes before.to_mermaid(:set, :DrinkPair), '"inferred"'

    w[:cake].retract_type!(:Dessert)
    unknown = w.reason
    assert_kind_of Menu::EnoughDrinks, unknown[:set]
    refute_respond_to unknown[:set], :coupon
    assert_includes unknown.explain_not(:set, :DrinkPair), ":cake が :Drink"
    assert_includes unknown.to_mermaid(:set, :SmallSet), "未確定"
    refute_includes unknown.explain_not(:set, :DrinkPair), "反例"
    assert_includes before.diff(unknown)[:set].removed_methods, :coupon
    assert_equal "ドリンク2杯割引", before[:set].coupon
  end

  def test_unregistered_aliases_and_absence_of_distinctness
    w = SetsDemo.new_world
    w[:set].items = [:latte, :tea, :unregistered, :latte]
    w[:set].close_property!(:items)
    refute_kind_of Menu::SmallSet, w.reason[:set]
    w.assert_same!(:unregistered, :tea)
    snap = w.reason
    assert_kind_of Menu::DrinkPair, snap[:set]
    assert_includes snap.explain(:set, :SmallSet), "同一個体"
    w.retract_different!(:latte, :tea)
    refute_kind_of Menu::EnoughDrinks, w.reason[:set]
    w.assert_same!(:latte, :tea)
    assert_includes w.reason.explain_not(:set, :EnoughDrinks), "最大 1 個"
  end

  def test_qualified_one_merges_only_proven_members
    w = SetsDemo.new_world
    w.retract_different!(:latte, :tea)
    w[:set].assert_type!(:SingleDrinkSet)
    w.individual(:extra)
    w[:set].items = [:latte, :cake, :extra, :tea]
    snap = w.reason
    assert_equal Set[[:latte, :tea]], snap.identity_pairs
    assert_includes snap.identity_evidence(:latte, :tea).to_text, ":Drink"
    refute snap.disjoint_from?(:extra, :Drink)
    w.assert_different!(:latte, :extra)
    after = w.reason
    assert after.disjoint_from?(:extra, :Drink)
    assert_includes after.explain_not(:extra, :Drink), "1 個以下"
    assert_includes after.explain_not(:extra, :Drink), "別個体"
    w[:extra].assert_type!(:Drink)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_limit_requires_distinct_witnesses_and_scope_is_local
    w = SetsDemo.new_world
    w[:set].assert_type!(:SmallSet)
    w[:cake].retract_type!(:Dessert)
    w.assert_different!(:latte, :cake)
    refute w.reason.disjoint_from?(:cake, :Drink)
    w.assert_different!(:tea, :cake)
    assert w.reason.disjoint_from?(:cake, :Drink)
    w[:set].retract_type!(:SmallSet)
    w[:cake].assert_type!(:Drink)
    assert_includes w.reason.explain_not(:set, :SmallSet), "反例"
    w[:set].assert_type!(:SmallSet)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_closed_minimum_forces_type_and_difference_but_does_not_edit_the_world
    w = SetsDemo.new_world
    w[:set].assert_type!(:DrinkPair)
    w[:tea].retract_type!(:Drink)
    w[:latte].retract_type!(:Latte)
    w.retract_different!(:latte, :tea)
    refute_kind_of Menu::Drink, w.reason[:tea]
    w[:set].close_property!(:items)
    snap = w.reason
    assert_kind_of Menu::Drink, snap[:tea]
    assert_kind_of Menu::Drink, snap[:latte]
    refute_kind_of Menu::Drink, snap[:cake]
    assert snap.different?(:latte, :tea)
    assert_empty snap.different_pairs
    assert_includes snap.explain(:latte, :Drink), "必要数"
    assert_includes snap.difference_evidence(:tea, :latte).to_text, "候補数"
    refute_includes snap.facts_to_turtle, "owl:differentFrom"
    refute_includes snap.facts_to_turtle, ":tea a :Drink"
    w[:cake].retract_type!(:Dessert)
    refute_kind_of Menu::Drink, w.reason[:tea]
    w[:cake].assert_type!(:Dessert)
    w.assert_same!(:latte, :tea)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_saturated_pair_can_prove_a_shared_type_without_choosing_an_id
    w = SetsDemo.new_world
    w[:set].assert_type!(:DrinkPair)
    w[:tea].assert_type!(:Latte)
    w.individual(:third, type: :Drink)
    w[:set].items = [:tea, :latte, :third, :cake]
    snap = w.reason
    assert_empty snap.identity_pairs
    assert_kind_of Menu::Latte, snap[:third]
    assert_equal :common_type, snap.evidence(:third, :Latte).kind
    assert_includes snap.explain(:third, :Latte), "候補すべて"
    w[:tea].retract_type!(:Latte)
    refute_kind_of Menu::Latte, w.reason[:third]
    w.assert_different!(:tea, :third)
    forced = w.reason
    assert forced.same_as?(:latte, :third)
    refute forced.same_as?(:latte, :cake)
    assert_includes forced.identity_evidence(:third, :latte).to_text, "2 個以下"
    assert_kind_of Menu::Latte, forced[:third]
    w.assert_different!(:third, :latte)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_forced_identity_propagates_through_a_second_candidate_in_either_order
    ids = %i[a b c d]
    [ids, ids.reverse].each do |order|
      w = Menu.new_world
      w.individual(:box, type: :DrinkPair).items = order
      order.each { |id| w.individual(id, type: :Drink) }
      w.assert_different!(:a, :c)
      w.assert_different!(:a, :d)
      w.assert_different!(:b, :d)
      assert_equal Set[[:a, :b], [:c, :d]], w.reason.identity_pairs
    end
  end

  def test_late_exclusion_on_a_closed_super_property_rechecks_the_subproperty
    schema = Onto.define(prefix: "urn:late:") do
      concept(:Small) { equivalent_to max_cardinality(:primary, 0, is_a: :Drink) }
      concept :Item do
        property :primary, sub_property_of: :items
        property :items
        property :sweet, type: :boolean
      end
      concept :Dessert do
        equivalent_to has_value(:sweet, true)
        disjoint_with :Drink
      end
      concept :Drink
    end
    w = schema.new_world
    w.individual(:box).items = [:x]
    w[:box].close_property!(:items)
    w.individual(:x).sweet = true
    assert_kind_of schema::Small, w.reason[:box]
    w[:x].sweet = false
    refute_kind_of schema::Small, w.reason[:box]
  end

  def test_anonymous_guarantees_and_property_and_class_hierarchies
    schema = Onto.define(prefix: "urn:scope:") do
      concept :Cart do
        property :main, sub_property_of: :items
        property :items
      end
      concept(:Meal) { sub_class_of exact_cardinality(:main, 2, is_a: :Latte) }
      concept(:Pair) { equivalent_to min_cardinality(:items, 2, is_a: :Drink) }
      concept(:Two) { equivalent_to min_cardinality(:items, 2) }
      concept(:AnyDrink) { equivalent_to some_values_from(:items, is_a: :Drink) }
      concept(:OnlyTwo) { equivalent_to max_cardinality(:items, 2) }
      concept(:Limited) { sub_class_of max_cardinality(:items, 2, is_a: :Drink) }
      concept(:TwoLattes) { equivalent_to max_cardinality(:main, 2, is_a: :Latte) }
      concept(:OneLatte) { equivalent_to min_cardinality(:main, 1, is_a: :Latte) }
      concept(:KnownDrink) { sub_class_of some_values_from(:main, is_a: :Drink) }
      concept(:Latte) { sub_class_of :Drink }
      concept :Drink
    end
    w = schema.new_world
    w.individual(:a, type: :Meal)
    w.individual(:b, type: :Limited)
    w.individual(:c, type: :KnownDrink)
    w.individual(:d, type: :Two)
    snap = w.reason
    assert_kind_of schema::Pair, snap[:a]
    assert_kind_of schema::Two, snap[:a]
    assert_kind_of schema::AnyDrink, snap[:a]
    refute_kind_of schema::OnlyTwo, snap[:a]
    assert_kind_of schema::TwoLattes, snap[:b]
    refute_kind_of schema::OnlyTwo, snap[:b]
    refute_kind_of schema::OneLatte, snap[:c]
    refute_kind_of schema::Pair, snap[:d]
    assert_nil snap.property_value(:a, :items)
    w[:a].items = [:item]
    w[:a].close_property!(:items)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_zero_excludes_known_values_and_rejects_a_required_existence
    schema = Onto.define(prefix: "urn:none:") do
      concept(:Box) { property :items }
      concept(:EmptyOfTea) { equivalent_to exact_cardinality(:items, 0, is_a: :Tea) }
      concept(:NoTea) { sub_class_of all_values_from(:items, not_a: :Tea) }
      concept(:NeedsTea) { sub_class_of some_values_from(:items, is_a: :Tea) }
      concept(:NeedsTwo) { sub_class_of min_cardinality(:items, 2, is_a: :Tea) }
      concept(:Other) { equivalent_to has_value(:items, :x) }
      concept :Tea
    end
    w = schema.new_world
    w.individual(:a, type: :NoTea)
    w.individual(:b, type: :EmptyOfTea).items = :x
    w.individual(:x)
    snap = w.reason
    assert_kind_of schema::EmptyOfTea, snap[:a]
    assert snap.disjoint_from?(:x, :Tea)
    assert_kind_of schema::Other, snap[:b]
    w[:b].assert_type!(:NeedsTea)
    assert_raises(Onto::InconsistencyError) { w.reason }
    w[:b].retract_type!(:NeedsTea)
    w[:a].assert_type!(:NeedsTwo)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_turtle_schema_diff_and_validation
    ttl = Menu.to_turtle
    %w[minQualifiedCardinality maxQualifiedCardinality qualifiedCardinality].each do |predicate|
      assert_includes ttl, %(owl:#{predicate} "2"^^xsd:nonNegativeInteger ; owl:onClass :Drink)
    end
    assert SetsDemo.new_world.reason.to_rdf_graph.count.positive?
    build = lambda do |method, options, type = :object|
      Onto.define(prefix: "urn:valid:") do
        concept :Order do
          property :items, type: type
          equivalent_to public_send(method, :items, 2, **options)
        end
        concept :Tea
        concept :Coffee
      end
    end
    [:min_cardinality, :max_cardinality, :exact_cardinality].each do |method|
      old = build.call(method, { is_a: :Tea })
      diff = old.diff(build.call(method, { is_a: :Coffee }))
      assert_equal [:reasoning], diff.changes.map(&:impact)
      refute old.diff(build.call(method, {})).empty?
      [nil, false, "Tea", :Unknown].each do |bad|
        assert_raises(ArgumentError) { build.call(method, { is_a: bad }) }
      end
      assert_raises(ArgumentError) { build.call(method, { not_a: :Tea }) }
      assert_raises(ArgumentError) { build.call(method, { is_a: :Tea }, :integer) }
    end
  end
end
