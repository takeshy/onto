# frozen_string_literal: true

require_relative "test_helper"

class MetadataTest < CafeTest
  def test_lookup_preserves_the_concept_module_and_membership
    assert_equal "カフェ商品オントロジー", Cafe.title
    assert_equal "1.0", Cafe.version
    assert_equal [Cafe::DairyFree], Cafe.lookup("乳製品なし")
    assert_empty Cafe.lookup("乳製品なし", lang: :en)
    category = Cafe.lookup("Dairy-free", lang: "EN").fetch(0)
    assert_same Cafe::DairyFree, category
    assert_same Cafe.concepts[:DairyFree], category.meta
    assert_equal "乳製品不使用", category.meta.label(:ja)
    assert_equal ["乳製品なし"], category.meta.alt_labels("ja")
    assert_includes category.meta.definition(:ja), "材料"
    assert_empty Cafe.lookup(category.meta.definition(:ja))
    assert_empty @world.reason.instances_of(category.meta.name)
    CafeDemo.close_ingredients(@world)
    assert_kind_of category, @world.reason[:oat_latte]
    refute_includes @world.reason.closure_to_turtle, "skos:"
  end

  def test_homonyms_return_every_matching_concept_once
    schema = Onto.define(prefix: "https://example.org/labels#") do
      concept :A do
        pref_label "Tea"
        pref_label "Tea", lang: :en
        alt_label "Chai", lang: :en
        alt_label "Chai", lang: "EN"
      end
      concept :B do
        alt_label "Tea", lang: "en-US"
      end
    end
    assert_equal [schema::A, schema::B], schema.lookup("Tea")
    assert_equal [schema::B], schema.lookup("Tea", lang: "en-us")
    assert_equal ["Chai"], schema::A.meta.alt_labels(:en)
    assert_equal "Tea", schema::A.meta.label
    assert_nil schema::B.meta.label(:en)
    assert_empty schema.lookup("tea")
  end

  def test_annotations_are_immutable_and_serialized_with_escaped_literals
    label = +"注文 \"A\"\n氷少なめ"
    schema = Onto.define(prefix: "https://example.org/labels#") do
      title label
      concept :Drink do
        pref_label label, lang: :ja
        definition "飲み物"
      end
    end
    label.clear
    meta = schema::Drink.meta
    assert_equal "飲み物", meta.definition
    assert_raises(FrozenError) { meta.label(:ja).clear }
    assert_raises(FrozenError) { meta.annotations.clear }
    assert_raises(FrozenError) { schema.title.clear }
    assert_includes schema.to_turtle, ':Drink skos:prefLabel "注文 \"A\"\n氷少なめ"@ja .'
    assert_includes schema.to_turtle, ':Drink skos:definition "飲み物" .'
    assert_includes Cafe.to_turtle, ':DairyFree skos:altLabel "乳製品なし"@ja .'
    assert_includes Cafe.to_turtle, ': owl:versionInfo "1.0" .'
    assert_includes Cafe.to_turtle, ': dcterms:title "カフェ商品オントロジー" .'
  end

  def test_conflicting_labels_and_invalid_language_tags_are_rejected
    %i[pref_label alt_label].each do |kind|
      assert_raises(ArgumentError) do
        Onto.define(prefix: "https://example.org/bad#") do
          concept :A do
            public_send(kind, "Drink", lang: :en)
            pref_label(kind == :pref_label ? "Juice" : "Drink", lang: "EN")
          end
        end
      end
    end
    assert_raises(ArgumentError) { Cafe.lookup("Drink", lang: "en_US") }
    assert_raises(ArgumentError) do
      Onto.define(prefix: "https://example.org/bad#") { concept(:A) { pref_label "  " } }
    end
  end
end
