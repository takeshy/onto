# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/catalog"

class VocabularyTest < Minitest::Test
  Catalog = CatalogDemo::Catalog
  Menu = Catalog.vocabulary(:MenuTerms)
  Vendor = Catalog.vocabulary(:Vendor)

  def test_labels_codes_and_language_are_scoped_to_a_scheme
    coffee = Menu[:Coffee]
    assert_equal [coffee], Menu.lookup("珈琲", lang: "JA")
    assert_empty Menu.lookup("珈琲", lang: :en)
    assert_empty Catalog.lookup("珈琲")
    assert_equal "Coffee", coffee.label(:en)
    assert_equal "コーヒー豆を抽出した飲料", coffee.definition(:ja)
    assert_equal ["珈琲"], coffee.alt_labels(:ja)
    assert_same coffee, Menu.by_code("C00")
    assert_nil Vendor.by_code("C00")
    assert Menu[:OldCoffee].deprecated?
    refute coffee.deprecated?
    assert_raises(FrozenError) { coffee.label(:ja).clear }
    assert_raises(FrozenError) { Menu.terms.clear }
  end

  def test_thesaurus_links_and_mappings
    assert_equal [Menu[:Coffee]], Menu[:Latte].broader
    assert_equal [Menu[:Latte]], Menu[:Coffee].narrower
    assert_equal %i[Coffee Beverage], Menu[:Latte].ancestors.map(&:name)
    assert_equal %i[Coffee Latte], Menu[:Beverage].descendants.map(&:name)
    assert_equal [Menu[:Coffee]], Menu[:Roasting].related
    assert_equal [Menu[:Coffee]], Vendor[:Coffee].exact_matches
    assert_equal [Vendor[:MilkCoffee]], Menu[:Latte].close_matches
    assert_empty Menu[:Latte].exact_matches
    assert_raises(FrozenError) { Menu[:Coffee].related.clear }
    assert_raises(FrozenError) { Menu[:Coffee].links.first.clear }
  end

  def test_exact_mapping_is_transitive_and_close_mapping_is_not
    schema = Onto.define(prefix: "urn:t:") do
      vocabulary(:A) { term(:X) { exact_match :B, :Y } }
      vocabulary(:B) { term(:Y) { exact_match :C, :Z } }
      vocabulary(:C) { term(:Z) { close_match :D, :W } }
      vocabulary(:D) { term :W }
    end
    x = schema.vocabulary(:A)[:X]
    z = schema.vocabulary(:C)[:Z]
    assert_includes x.exact_matches, z
    assert_includes z.close_matches, x
    refute_includes x.close_matches, schema.vocabulary(:D)[:W]
    refute_includes schema.to_turtle, "<#{x.iri}> skos:exactMatch <#{z.iri}>"
  end

  def test_vocabulary_is_separate_from_records_and_classes
    world = CatalogDemo.new_world
    world.individual(:Latte, type: :Drink)
    before = world.reason
    assert_equal :Latte, before[:latte].category
    refute_kind_of Catalog::Drink, before[:latte]
    assert_kind_of Catalog::Product, before[:latte]
    assert_equal [:latte], before.subjects(:category, Menu[:Latte]).map(&:id)
    assert_raises(ArgumentError) { world[:latte].category = :Unknown }
    assert_raises(ArgumentError) { world[:latte].category = Vendor[:Coffee] }
    assert_raises(ArgumentError) { world[:latte].close_property!(:category) }
    world[:latte].category = Menu[:Coffee]
    assert_equal [:Latte, :Coffee], before.diff(world.reason)[:latte].changed_properties[:category]
    assert_equal :Latte, before[:latte].category
    assert_raises(ArgumentError) { before.shortest_path(:latte, :Latte, via: :category) }
  end

  def test_metadata_and_shacl
    snapshot = CatalogDemo.new_world.reason
    assert CatalogDemo::Profile.validate(snapshot).valid?
    turtle = snapshot.to_turtle
    assert_includes turtle, "<#{Menu.iri}> a skos:ConceptScheme"
    assert_includes turtle, "<#{Menu[:Coffee].iri}> skos:altLabel \"珈琲\"@ja"
    assert_includes turtle, "skos:notation \"C00\""
    assert_includes turtle, "skos:inScheme <#{Menu.iri}>"
    assert_includes turtle, "skos:broader <#{Menu[:Beverage].iri}>"
    assert_includes turtle, "skos:related <#{Menu[:Roasting].iri}>"
    assert_includes turtle, "skos:closeMatch <#{Menu[:Latte].iri}>"
    assert_includes turtle, "skos:exactMatch <#{Vendor[:Coffee].iri}>"
    assert_includes turtle, "owl:deprecated true"
    assert_includes turtle, ":latte :category <#{Menu[:Latte].iri}>"
    shacl = CatalogDemo::Profile.to_shacl(snapshot: snapshot)
    assert_includes shacl, "sh:targetSubjectsOf :category"
    assert_includes shacl, "sh:in ( <#{Menu[:Latte].iri}>"
    refute_includes shacl, Vendor[:Coffee].iri
    assert_includes shacl, "sh:targetNode :latte"
  end

  def test_invalid_schemes
    [
      proc { term(:A) { broader :X } },
      proc { term(:A) { related :A } },
      proc { term(:A) { broader :B }; term(:B) { broader :A } },
      proc { term(:A) { broader :B; related :C }; term(:C) { narrower :B }; term :B },
      proc { term(:A) { exact_match :Missing, :B } },
      proc { term(:A) { close_match :V, :B }; term :B },
      proc { term :A, code: "1"; term :B, code: "1" },
      proc { term :A; term :A },
      proc { term(:A) { pref_label "Coffee"; alt_label "Coffee" } }
    ].each do |definition|
      assert_raises(ArgumentError) { Onto.define(prefix: "urn:t:") { vocabulary(:V, &definition) } }
    end
  end

  def test_invalid_property_combinations
    [{ vocabulary: :Unknown }, { vocabulary: :V, type: :string }, { vocabulary: :V, range: :A },
     { vocabulary: :V, inverse_of: :link }, { vocabulary: :V, transitive: true }].each do |options|
      assert_raises(ArgumentError) do
        Onto.define(prefix: "urn:t:") do
          vocabulary(:V) { term :X }
          concept(:A) { property :link, **options }
        end
      end
    end
  end
end
