# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/review"
require "json"

class ConflictTest < Minitest::Test
  def test_open_counterexample_has_both_sides_and_survives_edits
    world = ReviewDemo.new_world
    world[:latte].assert_type!(:DairyFree)
    before = world.reason
    world[:latte].ingredients = [:milk]
    error = assert_raises(Onto::InconsistencyError) { world.reason }
    assert_equal error.conflicts.map(&:message).join("\n"), error.message
    assert error.conflicts.frozen?
    item = error.conflicts.find { |c| c.subject == :latte }
    assert_instance_of Onto::Conflict, item
    assert_equal :requirement, item.kind
    assert_equal ":latte (:DairyFree) の :ingredients の値 :milk が禁止された :Dairy に属します。", item.message
    assert_equal [:conflict, :latte, :requirement, item.message], item.evidence.deconstruct.take(4)
    rule, failure = item.evidence.premises
    assert_equal :equivalent_to, rule.predicate
    assert_equal [:all_values_from_not, :ingredients, :Dairy], rule.object
    assert_equal :DairyFree, rule.premises.first.object
    assert_equal :impossible_all, failure.kind
    assert_equal [:value, :asserted], failure.premises.map(&:kind)
    assert_equal [:milk, :Dairy], failure.premises.map(&:object)
    other = error.conflicts.find { |c| c.subject == :milk }
    assert_equal :exclusion, other.kind
    assert_equal [:asserted, :excluded], other.evidence.premises.map(&:kind)
    assert item.frozen?
    assert_raises(FrozenError) { item.message.clear }
    assert_raises(FrozenError) { rule.object.pop }
    assert_raises(FrozenError) { failure.premises.clear }
    text = item.to_text
    assert_equal item.evidence.to_mermaid, item.to_mermaid
    assert_includes item.to_mermaid, ":milk"
    assert_includes text, ":DairyFree"
    assert_equal "Dairy", JSON.parse(JSON.generate(item.to_h)).dig("evidence", "premises", 1, "premises", 1, "object")

    world[:latte].ingredients = [:oats]
    assert_equal before[:latte].dairy_free_badge, world.reason[:latte].dairy_free_badge
    assert_equal text, item.to_text
    assert_equal [:oats], before[:latte].ingredients.map(&:id)
  end

  def test_multiple_counterexamples_preserve_the_edge_for_each_message
    world = ReviewDemo.new_world
    world[:latte].assert_type!(:DairyFree)
    world.individual(:cream, type: :Dairy)
    world[:latte].ingredients = [:cream, :milk, :unknown]
    errors = conflicts(world, :requirement)
    assert_equal [:cream, :milk], errors.map { |c| c.evidence.premises.last.premises.first.object }
    errors.zip([:cream, :milk]).each do |item, value|
      assert_includes item.message, value.inspect
      assert_equal value, item.evidence.premises.last.premises.last.subject
      refute_includes item.to_text, "unknown"
    end
  end

  def test_disjoint_types_trace_inferred_membership_and_ancestors
    world = build do
      concept(:A) { disjoint_with :B }
      concept :B do
        property :name_tag, type: :string
        equivalent_to has_value(:name_tag, "x")
      end
      concept(:C) { sub_class_of :A }
    end
    world.individual(:i, type: :C).name_tag = "x"
    item = conflicts(world, :disjoint).first
    assert_equal [:disjoint, :inherited, :inferred], item.evidence.premises.map(&:kind)
    assert_includes item.to_text, ":name_tag"
    assert_includes item.to_text, ":C"
  end

  def test_functional_and_explicit_identity_include_the_difference
    world = build { concept(:A) { property :owner, multiple: true, functional: true } }
    world.individual(:account).owner = [:a, :b]
    world.assert_different!(:a, :c)
    world.assert_same!(:b, :c)
    item = conflicts(world, :identity).first
    assert_equal :a, item.subject
    assert_equal [:same_as, :different], item.evidence.premises.map(&:kind)
    %w[functional :account :owner :b :c 明示].each { |label| assert_includes item.to_text, label }
    world.retract_different!(:a, :c)
    assert world.reason.same_as?(:a, :c)
  end

  def test_difference_required_by_a_minimum_is_not_an_asserted_fact
    world = build do
      concept :Group do
        property :members, functional: true
        sub_class_of min_cardinality(:members, 2)
      end
    end
    group = world.individual(:g, type: :Group)
    group.members = [:a, :b]
    group.close_property!(:members)
    item = conflicts(world, :identity).first
    assert_equal [:same_as, :count_difference], item.evidence.premises.map(&:kind)
    assert_includes item.to_text, ":Group"
    assert_includes item.to_text, "閉鎖"
  end

  def test_closed_super_property_requires_all_differences
    world = build do
      concept :Menu do
        property :items
        property :special, sub_property_of: :items
      end
    end
    menu = world.individual(:menu)
    menu.items = [:a, :b]
    menu.close_property!(:items)
    menu.special = :c
    world.assert_different!(:a, :c)
    assert_equal [:a, :b, :c], world.reason.property_value(:menu, :items)
    world.assert_different!(:b, :c)
    item = conflicts(world, :closure).first
    facts = item.evidence.premises
    assert_equal [:closed, :sub_property, :value, :different, :value, :different], facts.map(&:kind)
    assert_equal [:a, :b], facts.select { |f| f.kind == :value }.map(&:object)
    assert_includes item.to_text, ":special"
    menu.items = []
    assert_equal [:closed, :sub_property], conflicts(world, :closure).first.evidence.premises.map(&:kind)
  end

  def test_nested_exact_count_traces_back_to_the_order
    world = build do
      concept :Order do
        property :sets
        property :cups
        sub_class_of all_values_from(:sets, is_a: exact_cardinality(:cups, 2))
      end
    end
    world.individual(:order, type: :Order).sets = :set
    record = world.individual(:set)
    record.cups = [:x]
    record.close_property!(:cups)
    items = conflicts(world, :requirement)
    outer = items.find { |c| c.subject == :order }
    inner = items.find { |c| c.subject == :set }
    assert_equal :sub_class_of, outer.evidence.premises.first.predicate
    assert_equal :impossible_count, outer.evidence.premises.last.premises.last.kind
    rule, proof = inner.evidence.premises
    assert_equal [:nested, [:exact_cardinality, :cups, 2]], [rule.predicate, rule.object]
    assert_equal :nested_count, rule.premises.first.kind
    assert_equal :upper_bound, proof.kind
    %w[:order :sets :set :cups :x 閉鎖].each { |label| assert_includes inner.to_mermaid, label }
  end

  def test_maximum_requires_evidence_of_distinctness
    world = build do
      concept :Small do
        property :items
        sub_class_of max_cardinality(:items, 2)
      end
    end
    world.individual(:order, type: :Small).items = [:a, :b, :c]
    [:a, :b, :c].combination(2) { |a, b| world.assert_different!(a, b) }
    proof = conflicts(world, :requirement).first.evidence.premises.last
    assert_equal :min_cardinality, proof.kind
    assert_equal 3, proof.object
    assert_equal 3, proof.premises.count { |fact| fact.kind == :different }
  end

  def test_closed_existential_lists_rejected_candidates_and_alias
    world = build do
      concept(:Coffee) { disjoint_with :Tea }
      concept :Tea
      concept :Order do
        property :items
        sub_class_of some_values_from(:items, is_a: :Coffee)
      end
    end
    world.individual(:o, type: :Order)
    other = world.individual(:alias)
    other.items = [:tea]
    other.close_property!(:items)
    world.assert_same!(:o, :alias)
    world.individual(:tea, type: :Tea)
    proof = conflicts(world, :requirement).find { |c| c.subject == :o }.evidence.premises.last
    assert_equal :impossible_some, proof.kind
    assert_equal [:closed, :same_as, :value, :disjoint], proof.premises.first.premises.map(&:kind)
    assert_includes proof.to_text, ":Tea"
  end

  def test_incompatible_requirements_without_any_known_edge
    world = build do
      concept :Dairy
      concept :Latte do
        property :ingredients
        sub_class_of some_values_from(:ingredients, is_a: :Dairy)
      end
      concept(:Free) { equivalent_to all_values_from(:ingredients, not_a: :Dairy) }
    end
    world.individual(:latte, type: [:Latte, :Free])
    pair = conflicts(world, :requirement).first.evidence.premises
    assert_equal [:sub_class_of, :equivalent_to], pair.map(&:predicate)
    assert_equal [:some_values_from, :all_values_from_not], pair.map { |node| node.object.first }
    assert_equal [:Latte, :Free], pair.map { |node| node.premises.first.object }
  end

  def test_nested_existence_preserves_both_listed_aliases_in_the_message
    world = build do
      concept :Coffee
      concept :Order do
        property :drinks
        property :ingredients
        sub_class_of some_values_from(:drinks, is_a: some_values_from(:ingredients, is_a: :Coffee))
      end
    end
    order = world.individual(:o, type: :Order)
    order.drinks = [:a, :b]
    order.close_property!(:drinks)
    world.individual(:a).close_property!(:ingredients)
    world.assert_same!(:a, :b)
    item = conflicts(world, :requirement).first
    assert_equal 2, item.message.scan("空の値集合").size
    assert_includes item.to_text, ":b"
    assert_includes item.to_text, "同一性"
  end

  def test_range_and_required_value_are_traceable_and_escaped
    world = build do
      concept :Short do
        property :title_text, type: :string, multiple: true
        sub_class_of data_all_values_from(:title_text, max_length: 1)
      end
      concept(:Title) { sub_class_of has_value(:title_text, "<#|>") }
    end
    world.individual(:i, type: [:Short, :Title]).title_text = ["xy"]
    items = conflicts(world, :requirement)
    assert_equal [:outside_range, :outside_range, :forbidden_value], items.map { |c| c.evidence.premises.last.kind }
    assert_equal [:value, :required_value], items.take(2).map { |c| c.evidence.premises.last.premises.first.kind }
    assert_includes items[1].to_text, ":Title"
    assert_includes items[1].to_mermaid, "#60;#35;#124;#62;"
    refute_includes items[1].to_mermaid, "<#|>"
    assert items[2].evidence.premises.first.object.last.frozen?
  end

  def test_class_expressions_show_every_excluded_branch_and_complement
    world = build do
      concept :A
      concept :B
      concept :C do
        disjoint_with :A
        disjoint_with :B
      end
      concept(:Choice) { sub_class_of union_of(:A, :B) }
      concept(:Other) { sub_class_of complement_of(:C) }
    end
    world.individual(:i, type: [:Choice, :C, :Other])
    items = conflicts(world, :requirement)
    proof = items.first.evidence.premises.last
    assert_equal :not_union, proof.kind
    assert_equal [:A, :B], proof.premises.map(&:object)
    assert_equal :C, items.last.evidence.premises.last.object
  end

  def test_legacy_exception_and_extension_messages
    assert_equal "error", Onto::InconsistencyError.new("error").message
    assert_empty Onto::InconsistencyError.new.conflicts
    extension = Object.new
    def extension.satisfied?(*args) = false
    def extension.contradictions(*args) = ["bad input"]
    world = build { concept(:A) { equivalent_to extension } }
    world.individual(:i, type: :A)
    item = conflicts(world, :requirement).first
    assert_equal ":i (:A) の bad input", item.message
    assert_equal [:asserted, :reason], item.evidence.premises.map(&:kind)
  end

  private

  def build(&block)
    Onto.define(prefix: "https://example.org/conflict#", &block).new_world
  end

  def conflicts(world, kind)
    error = assert_raises(Onto::InconsistencyError) { world.reason }
    error.conflicts.select { |conflict| conflict.kind == kind }
  end
end
