# frozen_string_literal: true

require_relative "test_helper"
require "rdf/turtle"

class ProfileConstraintsTest < Minitest::Test
  Catalog = Onto.define(prefix: "https://example.org/menu#") do
    concept(:Item) do
      property :title, type: :string
      property :active, type: :boolean
      property :prices, type: :integer, multiple: true
      property :note, type: :string
    end
  end
  Profile = Onto.profile(Catalog) do
    target :Item do
      min_count :prices, 2
      max_count :prices, 3
      max_value :prices, 500
      min_length :title, 2
      max_length :title, 4
      pattern :title, /\A[a-z]株\z/i
      required_if :note, active: false
    end
  end

  def test_distinct_counts_inclusive_bounds_unicode_and_false
    w = Catalog.new_world
    i = w.individual(:x, type: :Item)
    i.active = false
    i.title = "株"
    i.prices = [501, 501]
    assert_equal %i[min_count max_value min_length pattern required_if], Profile.validate(w.reason).violations.map(&:rule)
    i.title = "B株"
    i.prices = [400, 500, 500]
    i.note = "休止"
    assert Profile.validate(w.reason).valid?
    i.prices = [1, 2, 3, 4]
    i.title = "ABCDE"
    assert_equal %i[max_count max_length pattern], Profile.validate(w.reason).violations.map(&:rule)
  end

  def test_shapes_are_parseable_and_match_ruby_parameters
    text = Profile.to_shacl
    assert RDF::Turtle::Reader.new(text, validate: true).each_statement.to_a.size > 10
    ['sh:pattern "^[a-z]株$"', 'sh:flags "i"', "sh:maxInclusive 500", "sh:minCount 2",
     "sh:maxCount 3", "sh:minLength 2", "sh:maxLength 4", "sh:or", "sh:not", "sh:hasValue false"].each do |item|
      assert_includes text, item
    end
  end

  def test_invalid_rules
    [proc { max_value :title, 4 }, proc { max_length :title, -1 }, proc { pattern :title, "[" },
     proc { required_if :title, active: 0 }, proc { min_count :title, -1 }].each do |rule|
      assert_raises(ArgumentError) { Onto.profile(Catalog) { target(:Item, &rule) } }
    end
  end
end
