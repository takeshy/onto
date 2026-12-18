# frozen_string_literal: true

require_relative "test_helper"

class EvidenceTest < CafeTest
  def test_method_explanation_follows_the_derivation_back_to_the_raw_material
    CafeDemo.close_ingredients(@world)
    snapshot = @world.reason
    proof = snapshot.evidence(snapshot[:oat_latte], :DairyFree)
    assert_equal :inferred, proof.kind
    assert_equal %i[asserted all_values_from_not], proof.premises.map(&:kind)
    assert_equal :closed, proof.to_h.dig(:premises, 1, :premises, 0, :kind)
    assert_equal proof.to_text, snapshot.explain(:oat_latte, :DairyFree)
    text = snapshot.explain_method(:oat_latte, :allergy_badge)
    assert_match(/allergy_badge.*DairyFree.*NonDairyIngredient.*made_from.*oats.*Plant/m, text)
    assert_includes proof.to_mermaid, ":PlantBased と :Dairy"
    assert_includes proof.to_mermaid, ":oats"
    assert_raises(FrozenError) { proof.premises.clear }
    assert_raises(ArgumentError) { snapshot.explain_method(:oat_latte, :object_id) }

    @world[:oat_latte].ingredients = [:cow_milk]
    changed = @world.reason
    assert_raises(ArgumentError) { changed.explain_method(:oat_latte, :allergy_badge) }
    assert_includes changed.explain(:oat_latte, :DairyFree), "反例"
    assert_equal text, snapshot.explain_method(:oat_latte, :allergy_badge)
  end

  def test_assertion_inheritance_and_unproven_membership
    snapshot = @world.reason
    assert_equal :asserted, snapshot.evidence(:espresso, :CoffeeBean).kind
    assert_equal :inherited, snapshot.evidence(:espresso, :Ingredient).kind
    assert_includes snapshot.explain(:espresso, :Ingredient), "CoffeeBean"
    pending = snapshot.evidence(:oat_latte, :DairyFree)
    assert_equal :unproven, pending.kind
    assert_includes pending.label, "Onto の推論規則ではどちらも証明できませんでした"
    assert_equal pending.label, snapshot.explain_not(:oat_latte, :DairyFree).lines.first.chomp
    assert_includes pending.to_text, "未閉鎖"
    assert_includes pending.to_mermaid, "排他性が未確定"
  end

  def test_witness_and_both_kinds_of_difference
    snapshot = @world.reason
    assert_match(/espresso.*CoffeeBean/m, snapshot.explain(:oat_latte, :ContainsCoffee))
    assert_includes snapshot.explain(:oat_latte, :Blend), "別個体です（明示）"
    @world[:oat_latte].ingredients = [:espresso, :cow_milk]
    assert_match(/型の排他性.*PlantBased.*Dairy/m, @world.reason.explain(:oat_latte, :Blend))
  end

  def test_a_later_self_reference_cannot_replace_the_original_witness
    schema = Onto.define(prefix: "https://example.org/proof#") do
      concept :Reachable do
        property :links
        equivalent_to some_values_from(:links, is_a: :Reachable)
      end
    end
    world = schema.new_world
    world.individual(:item, type: []) { |item| item.links = [:item, :seed] }
    world.individual(:seed, type: :Reachable)
    proof = world.reason.evidence(:item, :Reachable)
    assert_equal :seed, proof.to_h.dig(:premises, 0, :premises, 0, :object)
    assert_includes proof.to_text, ":seed"
    assert_equal 3, proof.to_mermaid.scan("-->").size
  end

  def test_shared_premises_are_expanded_only_once
    schema = Onto.define(prefix: "https://example.org/shared#") do
      concept :Pair do
        property :left
        property :right
        equivalent_to some_values_from(:left, is_a: :Item)
        equivalent_to some_values_from(:right, is_a: :Item)
      end
      concept :Item
    end
    world = schema.new_world
    world.individual(:item, type: :Item)
    world.individual(:pair, type: []) { |pair| pair.left = pair.right = :item }
    proof = world.reason.evidence(:pair, :Pair)
    left, right = proof.to_h[:premises]
    assert_same left.dig(:premises, 0, :premises, 0), right.dig(:premises, 0, :premises, 0)
    assert_includes proof.to_text, "前掲"
    assert_equal 1, proof.to_mermaid.scan("明示されています").length
  end
end
