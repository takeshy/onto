# frozen_string_literal: true

require "tmpdir"
require_relative "test_helper"
require_relative "../examples/catalog"

class TermReplacementTest < Minitest::Test
  Schema = Onto.define(prefix: "https://example.org/upgrade#") do
    concept :Product do
      property :tags, vocabulary: :Tags, multiple: true
      property :status, vocabulary: :Status
      property :note, type: :string
      property :links
    end
    concept :NewProduct do
      sub_class_of :Product
      disjoint_with :Legacy
      equivalent_to has_value(:tags, :New)
    end
    concept :Legacy
    vocabulary :Tags do
      term :Old, deprecated: true, replaced_by: :Middle
      term :Middle, deprecated: true, replaced_by: :New
      term :Earlier, deprecated: true, replaced_by: :Middle
      term :New
      term :Pending, deprecated: true, replaced_by: :Unknown
      term :Unknown, deprecated: true
    end
    vocabulary :Status do
      term :Old
    end
  end
  Tags = Schema.vocabulary(:Tags)
  Profile = Onto.profile(Schema) { target(:Product) { current_terms :tags } }

  def test_direct_and_final_replacements_do_not_imply_classification
    assert_same Tags[:Middle], Tags[:Old].replaced_by
    assert_same Tags[:New], Tags[:Old].replacement
    assert_same Tags[:New], Tags[:Earlier].replacement
    assert_nil Tags[:Pending].replacement
    assert_nil Tags[:Unknown].replacement
    assert_nil Tags[:New].replacement
    assert_raises(FrozenError) { Tags.replacements.clear }
    assert_includes Schema.to_turtle, "@prefix dcterms:"
    assert_includes Schema.to_turtle, "<#{Tags[:Old].iri}> dcterms:isReplacedBy <#{Tags[:Middle].iri}>"
    refute_includes Schema.to_turtle, "<#{Tags[:Old].iri}> dcterms:isReplacedBy <#{Tags[:New].iri}>"
  end

  def test_preview_preserves_every_other_fact_and_does_not_alias_records
    world = Schema.new_world
    item = world.individual(:tea, type: :Product)
    item.tags = [:Old, :New, :Earlier, :Old, :Pending, :Unknown]
    item.status = :Old
    item.note = "Old"
    item.links = [:Old, :unregistered]
    item.close_property!(:links)
    world.individual(:Old).status = nil
    world.assert_different!(:Old, :unregistered)
    before = world.reason
    copy = world.with_term_replacements
    after = copy.reason
    assert_equal [:tea], before.diff(after).changed_ids
    assert_equal [:tags], before.diff(after)[:tea].changed_properties.keys
    assert_equal [:New, :New, :New, :New, :Pending, :Unknown], copy[:tea].tags
    assert_equal :Old, copy[:tea].status
    assert_equal "Old", copy[:tea].note
    assert_equal [:Old, :unregistered], copy[:tea].links
    assert copy[:tea].closed?(:links)
    assert copy[:Old].props.key?(:status)
    assert after.different?(:Old, :unregistered)
    assert after.diff(copy.with_term_replacements.reason).empty?
    assert_equal [:Pending, :Unknown], Profile.validate(after).violations.map(&:value)
    copy[:tea].open_property!(:links)
    copy[:Old].assert_type!(:Product)
    copy.retract_different!(:Old, :unregistered)
    copy.individual(:extra)
    assert item.closed?(:links)
    assert_empty world[:Old].asserted_types
    assert world.reason.different?(:Old, :unregistered)
    assert_raises(KeyError) { world[:extra] }
    assert before.diff(world.reason).empty?
    assert_equal [:Old, :New, :Earlier, :Old, :Pending, :Unknown], item.tags
  end

  def test_catalog_validation_and_reinference
    world = CatalogDemo.new_world
    world[:latte].category = :OldCoffee
    before = world.reason
    profile = CatalogDemo::Profile
    issue = profile.validate(before).violations.fetch(0)
    rows = before.sparql("SELECT ?next WHERE { :latte :category ?old . ?old dcterms:isReplacedBy ?next }")
    assert_equal [CatalogDemo::Catalog.vocabulary(:MenuTerms)[:Coffee].iri], rows.map { |row| row[:next].to_s }
    assert_equal [:latte, :category, :current_terms, :OldCoffee],
                 [issue.id, issue.property, issue.rule, issue.value]
    assert_includes issue.message, ":Coffee"
    refute_respond_to before[:latte], :coffee_label
    assert_empty before.subjects(:category, :Coffee, include_narrower: true)
    after = world.with_term_replacements.reason
    assert_equal :Coffee, after[:latte].category
    assert_equal "コーヒー商品", after[:latte].coffee_label
    assert_includes before.diff(after)[:latte].added_methods, :coffee_label
    assert profile.validate(after).valid?
    refute profile.validate(before).valid?
    assert_equal :OldCoffee, before[:latte].category
    assert_equal :OldCoffee, world[:latte].category
  end

  def test_storage_and_turtle_preserve_the_old_value_until_explicit_replacement
    world = Schema.new_world
    world.individual(:i, type: :Product).tags = [:Old]
    before = world.reason
    Dir.mktmpdir do |dir|
      path = before.save(File.join(dir, "terms.json"))
      [Schema.load_world(path), Schema.world_from_turtle(before.facts_to_turtle)].each do |loaded|
        assert before.diff(loaded.reason).empty?
        assert_equal [:Old], loaded[:i].tags
        assert_equal [:New], loaded.with_term_replacements[:i].tags
      end
    end
  end

  def test_inconsistency_in_a_preview_leaves_the_source_usable
    world = Schema.new_world
    world.individual(:i, type: [:Product, :Legacy]).tags = :Old
    before = world.reason
    copy = world.with_term_replacements
    assert_raises(Onto::InconsistencyError) { copy.reason }
    assert before.diff(world.reason).empty?
    assert_equal [:Old], world[:i].tags
  end

  def test_bad_successors_and_cycles_are_schema_errors
    [
      proc { term :A, replaced_by: :B; term :B },
      proc { term :A, deprecated: true, replaced_by: :Missing },
      proc { term :A, deprecated: true, replaced_by: :A },
      proc { term :A, deprecated: true, replaced_by: :B; term :B, deprecated: true, replaced_by: :A }
    ].each do |block|
      assert_raises(ArgumentError) { Onto.define(prefix: "urn:test:") { vocabulary(:V, &block) } }
    end
  end
end
