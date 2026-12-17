# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/latte"

class RequiredValueTest < Minitest::Test
  Menu = LatteDemo::Menu

  def test_existential_requirement_cannot_supply_a_particular_id
    w = LatteDemo.new_world
    w[:special].retract_type!(:HouseLatte)
    w[:special].assert_type!(:Latte)
    snap = w.reason
    assert_equal "エスプレッソ入り", snap[:special].coffee_badge
    assert_nil snap[:special].ingredients
    assert_empty snap.inferred_properties(:special)
    assert_equal [snap[:other]], snap.subjects(:ingredients, :house_shot)
    assert_includes snap.explain(:special, :WithEspresso), ":Latte"
    refute_includes snap.explain(:special, :WithEspresso), ":house_shot"
  end

  def test_one_way_reference_reaches_inverse_queries_and_methods_without_writing_facts
    w = LatteDemo.new_world
    snap = w.reason
    assert_nil w[:special].ingredients
    assert_same snap[:house_shot], snap[:special].ingredients.first
    assert_equal [:other, :special], snap.subjects(:ingredients, :house_shot).map(&:id).sort
    assert_equal [:other, :special], snap[:house_shot].used_in.map(&:id)
    assert_kind_of Menu::WithEspresso, snap[:special]
    refute_kind_of Menu::Latte, snap[:other]
    assert_equal :required_value, snap.relation_evidence(:special, :ingredients, :house_shot).kind
    assert_includes snap.relation_evidence(:house_shot, :used_in, :special).to_text, ":HouseLatte"
    assert_equal [:required_value], snap.shortest_path(:special, :house_shot).map(&:kind)
    assert_nil snap.shortest_path(:special, :house_shot, inferred: false)
    assert_includes snap.to_turtle, ":HouseLatte rdfs:subClassOf [ a owl:Restriction ; owl:onProperty :ingredients ; owl:hasValue :house_shot ]"
    refute_includes snap.closure_to_turtle, ":special :ingredients"
    assert snap.sparql("ASK { :special :ingredients :house_shot }")
    refute snap.sparql("ASK { :special :ingredients :house_shot }", inferred: false)
    assert snap.diff(Menu.world_from_turtle(snap.facts_to_turtle).reason).empty?

    w[:special].retract_type!(:HouseLatte)
    w[:special].assert_type!(:Drink)
    after = w.reason
    assert_nil after[:special].ingredients
    refute_respond_to after[:special], :coffee_badge
    assert_equal "エスプレッソ入り", snap[:special].coffee_badge
    assert_equal [[:house_shot], nil], snap.diff(after)[:special].changed_inferred_properties[:ingredients]
    assert_raises(FrozenError) { snap.inferred_properties(:special)[:ingredients].clear }
  end

  def test_property_loops_feed_domain_range_transitivity_and_universal_restrictions
    schema = Onto.define(prefix: "https://example.org/route#") do
      concept :Root do
        property :part, multiple: true, transitive: true, domain: :Whole, range: :Part
        property :code, type: :string
        equivalent_to has_value(:part, :middle)
        sub_class_of all_values_from(:part, is_a: :Checked)
      end
      concept(:Whole) { sub_class_of has_value(:code, "known") }
      concept(:Part) { sub_class_of has_value(:part, :leaf) }
      concept :Checked
      concept :Marked do
        equivalent_to has_value(:code, "known")
        sub_class_of has_value(:part, :end)
      end
    end
    w = schema.new_world
    w.individual(:leaf)
    w.individual(:middle)
    w.individual(:root, type: :Root)
    snap = w.reason
    assert_equal %i[end leaf middle], snap[:root].part.map { |v| v.respond_to?(:id) ? v.id : v }.sort
    assert_kind_of schema::Checked, snap[:leaf]
    assert_kind_of schema::Marked, snap[:root]
    assert_kind_of schema::Part, snap[:middle]
    assert_equal "known", snap[:root].code
    refute snap.individuals.key?(:end)
    assert_equal :transitive, snap.relation_evidence(:root, :part, :leaf).kind
    assert_includes snap.explain(:leaf, :Checked), "推移関係"
    assert_includes snap.explain(:root, :Marked), "domain"
    assert_includes snap.value_evidence(:root, :part, :end).to_text, ":Marked"
    refute_includes snap.closure_to_turtle, ":root :part"
  end

  def test_literals_and_terms_preserve_their_types_and_do_not_guess_a_narrower_term
    schema = Onto.define(prefix: "https://example.org/terms#") do
      vocabulary :Terms do
        term :Beverage
        term(:Latte) { broader :Beverage }
      end
      concept :Item do
        property :price, type: :integer
        property :paid, type: :boolean, multiple: false
        property :tag, vocabulary: :Terms
        property :category, vocabulary: :Terms
        property :label, type: :string
      end
      concept :Free do
        sub_class_of :Item
        equivalent_to has_value(:paid, false)
        equivalent_to has_value(:price, 0)
        sub_class_of has_value(:tag, :Beverage, include_narrower: true)
        sub_class_of has_value(:category, :Latte)
        sub_class_of has_value(:label, "sample")
      end
    end
    w = schema.new_world
    item = w.individual(:i, type: :Free)
    snap = w.reason
    assert_equal false, snap[:i].paid
    assert_equal 0, snap[:i].price
    assert_equal "sample", snap[:i].label
    assert snap[:i].label.frozen?
    assert_equal :Latte, snap[:i].category
    assert_nil snap[:i].tag
    assert_equal [:i], snap.subjects(:paid, false).map(&:id)
    assert_equal :required_value, snap.value_evidence(:i, :paid, false).kind
    assert_nil snap.value_evidence(:i, :paid, true)
    iri = schema.vocabulary(:Terms)[:Latte].iri
    assert snap.sparql(%Q(ASK { :i :paid false ; :price 0 ; :category <#{iri}> ; :label "sample" }))
    refute snap.sparql("ASK { :i :paid false }", inferred: false)
    assert_empty item.props
    item.paid = true
    assert_raises(ArgumentError) { w.reason }
    item.paid = false
    item.price = 0
    item.category = :Latte
    assert_equal({ label: ["sample"] }, w.reason.inferred_properties(:i))
  end

  def test_duplicate_values_keep_their_explicit_order_and_conflicts_wait_for_distinctness
    w = LatteDemo.new_world
    item = w[:special]
    item.ingredients = [:other_shot, :other_shot]
    item.close_property!(:ingredients)
    w.individual(:other_shot)
    snap = w.reason
    assert_equal [:other_shot, :other_shot, :house_shot], snap[:special].ingredients.map(&:id)
    assert_includes snap.closure_to_turtle, "owl:oneOf ( :other_shot :other_shot )"
    w.assert_different!(:other_shot, :house_shot)
    assert_raises(Onto::InconsistencyError) { w.reason }
    item.ingredients = [:house_shot]
    assert_empty w.reason.inferred_properties(:special)
    item.ingredients = []
    assert_raises(Onto::InconsistencyError) { w.reason }
  end

  def test_required_alias_does_not_invalidate_an_already_closed_universal
    schema = Onto.define(prefix: "urn:closure:") do
      concept :Item
      concept :Box do
        property :parts, multiple: true
        property :flag, type: :boolean
      end
      concept :Selected do
        equivalent_to has_value(:flag, true)
        sub_class_of has_value(:parts, :other)
      end
      concept :OnlyItems do
        sub_class_of :Box
        equivalent_to all_values_from(:parts, is_a: :Item)
      end
    end
    [true, false].each do |explicit|
      w = schema.new_world
      box = w.individual(:box, type: :Box)
      if explicit
        box.assert_type!(:Selected)
      else
        box.flag = true
      end
      box.parts = [:item]
      box.close_property!(:parts)
      w.individual(:item, type: :Item)
      w.individual(:other)
      snap = w.reason
      assert_kind_of schema::OnlyItems, snap[:box]
      assert_kind_of schema::Item, snap[:other]
      assert_includes snap.explain(:other, :Item), "has_value"
      w.assert_different!(:other, :item)
      assert_raises(Onto::InconsistencyError) { w.reason }
    end
  end
end
