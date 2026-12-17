# frozen_string_literal: true

require_relative "test_helper"

class TermValidationTest < Minitest::Test
  Schema = Onto.define(prefix: "https://example.org/validation#") do
    concept :Product do
      property :tags, vocabulary: :Menu, multiple: true
      property :note, type: :string
      property :link
    end
    concept(:Drink) { sub_class_of :Product }
    vocabulary :Menu do
      term(:Latte) { broader :Coffee }
      term(:Coffee) { broader :Beverage }
      term :Beverage
      term :Tea
      term :Cup
      term(:Past, deprecated: true, replaced_by: :Coffee) { broader :Coffee }
      term :Obsolete, deprecated: true
    end
    vocabulary(:Other) { term :Coffee }
  end
  Menu = Schema.vocabulary(:Menu)
  Profile = Onto.profile(Schema) do
    target :Drink do
      current_terms :tags
      allowed_terms :tags, :Beverage, :Tea, include_narrower: true
    end
  end

  def setup
    @world = Schema.new_world
    @drink = @world.individual(:d, type: :Drink)
  end

  def test_each_value_is_checked_once_per_rule_in_target_scope
    @drink.tags = [:Tea, :Past, :Latte, :Cup, :Cup, :Coffee]
    @world.individual(:outside, type: :Product).tags = :Obsolete
    snapshot = @world.reason
    issues = Profile.validate(snapshot).violations
    assert_equal [[:current_terms, :Past], [:allowed_terms, :Cup]], issues.map { |v| [v.rule, v.value] }
    assert_includes issues.first.message, ":Coffee"
    assert_raises(FrozenError) { issues.last.message.clear }
    assert_equal [:d], issues.map(&:id).uniq
    @drink.tags = [:Tea, :Latte, :Beverage]
    assert Profile.validate(@world.reason).valid?
    assert_equal issues, Profile.validate(snapshot).violations
  end

  def test_no_implicit_required_or_deprecation_policy
    [nil, []].each do |empty|
      @drink.tags = empty
      assert Profile.validate(@world.reason).valid?
    end
    only_coffee = Onto.profile(Schema) { target(:Product) { allowed_terms :tags, Menu[:Coffee], :Past } }
    @drink.tags = [:Past, :Latte]
    assert_equal [:Latte], only_coffee.validate(@world.reason).violations.map(&:value)
    @drink.tags = :Obsolete
    report = Profile.validate(@world.reason)
    assert_equal [:current_terms, :allowed_terms], report.violations.map(&:rule)
    refute_includes report.violations.first.message, "後継語"
  end

  def test_shacl_keeps_schema_and_target_specific_lists_separate
    shapes = Profile.to_shacl(snapshot: @world.reason)
    assert_includes shapes, "sh:targetNode :d"
    lists = shapes.scan(/sh:in \( ([^)]*) \)/).flatten.map { |values| values.split.to_set }
    assert_equal 3, lists.size
    assert_equal Menu.terms.values.map { |term| "<#{term.iri}>" }.to_set, lists.first
    assert_equal %i[Latte Coffee Beverage Tea Cup].map { |t| "<#{Menu[t].iri}>" }.to_set, lists[1]
    assert_equal %i[Latte Coffee Beverage Past Tea].map { |t| "<#{Menu[t].iri}>" }.to_set, lists[2]
    refute_includes shapes, Schema.vocabulary(:Other)[:Coffee].iri
  end

  def test_a_vocabulary_with_no_current_terms_accepts_only_absence
    schema = Onto.define(prefix: "urn:old:") do
      vocabulary(:Legacy) { term :Old, deprecated: true }
      concept(:Item) { property :tag, vocabulary: :Legacy }
    end
    profile = Onto.profile(schema) { target(:Item) { current_terms :tag } }
    world = schema.new_world
    item = world.individual(:i, type: :Item)
    assert profile.validate(world.reason).valid?
    item.tag = :Old
    refute profile.validate(world.reason).valid?
    assert_match(/sh:in \(\s*\)/, profile.to_shacl)
  end

  def test_rule_definitions_are_checked_immediately
    [
      proc { current_terms :unknown }, proc { current_terms :note }, proc { allowed_terms :link, :Tea },
      proc { allowed_terms :tags }, proc { allowed_terms :tags, :Unknown },
      proc { allowed_terms :tags, Schema.vocabulary(:Other)[:Coffee] },
      proc { allowed_terms :tags, :Coffee, include_narrower: 1 }
    ].each do |definition|
      assert_raises(ArgumentError) { Onto.profile(Schema) { target(:Product, &definition) } }
    end
  end
end
