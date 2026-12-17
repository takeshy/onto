# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/review"

class ClassificationTest < Minitest::Test
  Cafe = ReviewDemo::Cafe

  def test_three_states_and_the_method_on_the_referring_order
    w = ReviewDemo.new_world
    initial = w.reason
    assert_equal :unknown, initial.classify(:latte, :DairyFree)
    assert_equal :unknown, initial.classify(:order, :NeedsReview)
    assert_equal :unproven, initial.classification(:latte, :DairyFree).evidence.kind
    assert_includes initial.explain_not(:latte, :DairyFree), "未閉鎖"
    refute_respond_to initial[:order], :review_notice

    w[:latte].ingredients = [:milk]
    before = w.reason
    result = before.classification(before[:latte], :DairyFree)
    assert result.frozen?
    assert result.evidence.frozen?
    assert_equal :refuted, result.status
    assert_equal :refuted, result.evidence.kind
    assert_equal :not_a, result.evidence.predicate
    assert_equal before.evidence(:latte, :DairyFree), result.evidence
    assert_same before.exclusion_evidence(:latte, :DairyFree), result.evidence.premises.first
    assert_equal :requirement_excluded, result.evidence.premises.first.kind
    assert before.disjoint_from?(:latte, :DairyFree)
    assert_equal :entailed, before.classify(:order, :NeedsReview)
    assert_equal "注文内容を要確認", before[:order].review_notice
    assert_includes before.explain_method(:order, :review_notice), ":milk"
    assert_equal result.evidence.to_text, before.explain_not(:latte, :DairyFree)
    assert_includes result.evidence.to_mermaid, ":milk"
    assert_includes before.to_mermaid(:latte, :DairyFree), "i_milk"
    refute_includes before.to_mermaid(:latte, :DairyFree), '"inferred"'
    assert_includes before.to_mermaid(:order, :NeedsReview), '"inferred"'
    assert before.sparql("ASK { :order a :NeedsReview }")
    refute before.sparql("ASK { :order a :NeedsReview }", inferred: false)
    assert_equal w.to_turtle, before.to_turtle
    assert before.diff(Cafe.world_from_turtle(before.facts_to_turtle).reason).empty?

    w[:latte].ingredients = [:oats]
    w[:latte].close_property!(:ingredients)
    open_order = w.reason
    assert_equal :entailed, open_order.classify(:latte, :DairyFree)
    assert_equal :unknown, open_order.classify(:order, :NeedsReview)
    w[:order].close_property!(:items)
    after = w.reason
    assert_equal :refuted, after.classify(:order, :NeedsReview)
    assert_equal :inferred, after.classification(:latte, :DairyFree).evidence.kind
    assert_respond_to after[:latte], :dairy_free_badge
    refute_respond_to after[:order], :review_notice
    assert_equal [:review_notice], before.diff(after)[:order].removed_methods
    assert_equal :refuted, before.classify(:latte, :DairyFree)
    assert_respond_to before[:order], :review_notice
    assert_equal :unknown, initial.classify(:latte, :DairyFree)
  end

  def test_disjoint_ancestor_has_a_proof_even_without_an_equivalent_definition
    w = CafeDemo.new_world
    snap = w.reason
    assert_equal :entailed, snap.classify(:espresso, :Ingredient)
    assert_equal :inherited, snap.classification(:espresso, :Ingredient).evidence.kind
    assert_equal :asserted, snap.classification(:espresso, :CoffeeBean).evidence.kind
    [:oats, :espresso].each do |id|
      result = snap.classification(id, :Dairy)
      assert_equal :refuted, result.status
      assert_equal :disjoint, result.evidence.premises.first.kind
      assert_includes result.evidence.to_text, "排他的"
      assert_includes snap.to_mermaid(id, :Dairy), "排他的"
      refute_includes snap.explain_not(id, :Dairy), "equivalent_to"
    end
    assert_equal :unknown, snap.classify(:oat_milk, :Dairy)
    assert_raises(KeyError) { snap.classify(:missing, :Drink) }
    assert_raises(KeyError) { snap.classification(:oats, :Missing) }
  end

  def test_unregistered_values_are_not_negative_and_an_assertion_can_still_be_inconsistent
    w = ReviewDemo.new_world
    w[:latte].ingredients = [:pending]
    w[:latte].close_property!(:ingredients)
    assert_equal :unknown, w.reason.classify(:latte, :DairyFree)
    w.individual(:pending)
    assert_equal :unknown, w.reason.classify(:latte, :DairyFree)
    w[:latte].open_property!(:ingredients)
    w[:latte].assert_type!(:DairyFree)
    assert_equal :refuted, w.reason.classify(:pending, :Dairy)
    w[:pending].assert_type!(:Dairy)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_necessary_conditions_refute_subclasses_and_feed_a_complement_in_either_order
    schema = Onto.define(prefix: "urn:negative:") do
      concept(:Review) { equivalent_to some_values_from(:items, is_a: complement_of(:Special)) }
      concept(:Special) { sub_class_of :Plain }
      concept(:Plain) { sub_class_of all_values_from(:parts, not_a: :Milk) }
      concept(:Milk) { equivalent_to has_value(:code, 1) }
      concept :Record do
        property :items
        property :parts
        property :code, type: :integer
      end
    end
    [[:order, :item, :milk], [:milk, :item, :order]].each do |ids|
      w = schema.new_world
      ids.each { |id| w.individual(id) }
      w[:order].items = :item
      w[:item].parts = :milk
      w[:milk].code = 1
      snap = w.reason
      assert_equal :refuted, snap.classify(:item, :Plain)
      assert_equal :refuted, snap.classify(:item, :Special)
      assert_equal :entailed, snap.classify(:order, :Review)
      assert_includes snap.explain(:order, :Review), ":code"
      w[:item].parts = nil
      w[:item].close_property!(:parts)
      assert_equal :unknown, w.reason.classify(:item, :Plain)
      assert_equal :unknown, w.reason.classify(:order, :Review)
    end
  end

  def test_counts_and_existentials_require_positive_evidence_of_impossibility
    schema = Onto.define(prefix: "urn:counts:") do
      concept(:Box) { property :items, multiple: true }
      concept(:HasA) { equivalent_to some_values_from(:items, is_a: :A) }
      concept(:Pair) { equivalent_to exact_cardinality(:items, 2, is_a: :A) }
      concept(:Two) { equivalent_to min_cardinality(:items, 2) }
      concept(:Single) { equivalent_to max_cardinality(:items, 1) }
      concept(:Other) { disjoint_with :A }
      concept :A
    end
    w = schema.new_world
    box = w.individual(:box, type: :Box)
    box.items = [:x, :y]
    w.individual(:x, type: :Other)
    w.individual(:y, type: :Other)
    open = w.reason
    [:HasA, :Pair, :Two, :Single].each { |type| assert_equal :unknown, open.classify(:box, type) }
    w.assert_different!(:x, :y)
    assert_equal :refuted, w.reason.classify(:box, :Single)
    box.close_property!(:items)
    closed = w.reason
    assert_equal :refuted, closed.classify(:box, :HasA)
    assert_equal :refuted, closed.classify(:box, :Pair)
    assert_equal :entailed, closed.classify(:box, :Two)
    assert_includes closed.explain(:box, :Pair), ":Other"
    box.items = []
    assert_equal :refuted, w.reason.classify(:box, :Two)
    assert_equal :entailed, w.reason.classify(:box, :Single)
  end

  def test_closed_value_needs_difference_even_when_the_expected_id_is_not_listed
    schema = Onto.define(prefix: "urn:value:") do
      concept(:Required) { equivalent_to has_value(:contents, :wanted) }
      concept(:Item) { property :contents, multiple: true }
      concept(:Other) { disjoint_with :Wanted }
      concept :Wanted do
        property :code, type: :integer
        equivalent_to has_value(:code, 1)
      end
    end
    w = schema.new_world
    box = w.individual(:box, type: :Item)
    box.contents = [:other]
    box.close_property!(:contents)
    w.individual(:other, type: :Other)
    w.individual(:wanted)
    assert_equal :unknown, w.reason.classify(:box, :Required)
    w[:wanted].code = 1
    closed = w.reason
    assert_equal :refuted, closed.classify(:box, :Required)
    assert_includes closed.explain(:box, :Required), ":code"
    box.open_property!(:contents)
    assert_equal :unknown, w.reason.classify(:box, :Required)
  end

  def test_datatype_ranges_and_has_value_distinguish_unknown_from_forbidden_values
    schema = Onto.define(prefix: "urn:price:") do
      concept(:Item) { property :price, type: :integer }
      concept(:Cheap) { equivalent_to data_some_values_from(:price, lt: 500) }
      concept(:Cap) { equivalent_to data_all_values_from(:price, lt: 500) }
      concept(:High) { equivalent_to has_value(:price, 600) }
      concept(:Expensive) { equivalent_to data_some_values_from(:price, gte: 500) }
      concept(:Floor) { sub_class_of data_all_values_from(:price, gte: 500) }
    end
    w = schema.new_world
    item = w.individual(:item, type: :Item)
    item.price = 600
    snap = w.reason
    assert_equal :unknown, snap.classify(:item, :Cheap)
    assert_equal :refuted, snap.classify(:item, :Cap)
    assert_equal :entailed, snap.classify(:item, :High)
    item.price = nil
    item.assert_type!(:Cap)
    capped = w.reason
    assert_equal :refuted, capped.classify(:item, :High)
    assert_equal :refuted, capped.classify(:item, :Expensive)
    assert_equal :unknown, capped.classify(:item, :Cheap)
    assert_includes capped.explain(:item, :Expensive), ":Cap"
    item.retract_type!(:Cap)
    item.assert_type!(:Expensive)
    assert_equal :refuted, w.reason.classify(:item, :Cap)
    item.assert_type!(:Floor)
    assert_equal :refuted, w.reason.classify(:item, :Cheap)
  end

  def test_has_value_respects_a_universal_on_the_super_property_even_when_open
    schema = Onto.define(prefix: "urn:required:") do
      concept :Free do
        property :ingredients, multiple: true
        property :main, sub_property_of: :ingredients
        sub_class_of all_values_from(:ingredients, not_a: :Dairy)
      end
      concept(:Special) { equivalent_to has_value(:main, :milk) }
      concept :Dairy do
        property :flag, type: :boolean
        equivalent_to has_value(:flag, true)
      end
    end
    w = schema.new_world
    w.individual(:drink, type: :Free)
    w.individual(:milk)
    assert_equal :unknown, w.reason.classify(:drink, :Special)
    w[:milk].flag = true
    snap = w.reason
    assert_equal :refuted, snap.classify(:drink, :Special)
    assert_includes snap.explain(:drink, :Special), ":Free"
    assert_includes snap.explain(:drink, :Special), ":flag"
    w[:drink].assert_type!(:Special)
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_negative_chains_converge_in_both_orders_and_cycles_need_a_seed
    schema = Onto.define(prefix: "urn:chain:") do
      concept :Route do
        property :link
        equivalent_to some_values_from(:link, is_a: :Route)
      end
      concept(:DeadEnd) { equivalent_to complement_of(:Route) }
    end
    ids = Array.new(24) { |i| :"node#{i}" }
    [ids, ids.reverse].each do |order|
      w = schema.new_world
      order.each { |id| w.individual(id).close_property!(:link) }
      ids.each_cons(2) { |a, b| w[a].link = b }
      snap = w.reason
      assert_equal :refuted, snap.classify(ids.first, :Route)
      assert_equal ids.size, snap.instances_of(:DeadEnd).size
      assert_includes snap.explain(ids.first, :DeadEnd), ":node23"
      w[ids.last].link = ids.first
      cycle = w.reason
      assert_equal :unknown, cycle.classify(ids.first, :Route)
      assert_equal :unknown, cycle.classify(ids.first, :DeadEnd)
      assert_empty cycle.instances_of(:DeadEnd)
    end
  end

  def test_exclusions_follow_aliases_and_can_resolve_a_union
    schema = Onto.define(prefix: "urn:selection:") do
      concept :Selection do
        property :parts
        sub_class_of union_of(:PlantOnly, :Alternative)
      end
      concept(:PlantOnly) { equivalent_to all_values_from(:parts, is_a: :Plant) }
      concept :Alternative
      concept(:Plant) { disjoint_with :Milk }
      concept :Milk
    end
    w = schema.new_world
    w.individual(:a, type: :Selection)
    w.individual(:b).parts = :milk
    w.individual(:milk, type: :Milk)
    w.assert_same!(:a, :b)
    snap = w.reason
    [:a, :b].each do |id|
      assert_equal :refuted, snap.classify(id, :PlantOnly)
      assert_equal :entailed, snap.classify(id, :Alternative)
    end
    assert_includes snap.explain(:a, :Alternative), ":milk"
    w.retract_same!(:a, :b)
    assert_equal :unknown, w.reason.classify(:a, :PlantOnly)
    assert_equal :unknown, w.reason.classify(:a, :Alternative)
    assert_equal :refuted, w.reason.classify(:b, :PlantOnly)
  end
end
