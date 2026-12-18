# frozen_string_literal: true

require_relative "test_helper"
require_relative "../examples/timeline"
require "rdf/turtle"

class TimelineStorageTest < Minitest::Test
  TIME_NS = "http://www.w3.org/2006/time#"
  ONTO_NS = "urn:onto:timeline:"

  def setup
    @timeline = TimelineDemo.build
    @schema = @timeline.schema
    @date = TimelineDemo::ChangeDate
  end

  def test_round_trip_with_negative_facts_closed_lists_sources_and_boolean
    t = @timeline
    t.assert_not_type(:aya, :Member, valid_from: @date)
    t.assert_not(:order, :items, :other, valid_until: @date)
    t.set(:order, :takeout, false, valid_from: @date)
    list = [:coffee, :coffee]
    code = +"B34"
    t.set(:order, :items, list, closed: true, valid_from: @date, source: [:prices, :members])
    t.set(:order, :code, code, valid_from: @date)
    list.clear
    code.clear
    Dir.mktmpdir do |dir|
      copy = @schema.load_timeline(t.save(File.join(dir, "history.json")))
      assert_equal t.facts, copy.facts
      assert_equal t.sources, copy.sources
      assert t.base_world.same_facts?(copy.base_world)
      assert_equal t.to_turtle, copy.to_turtle
      assert_empty t.reason(at: @date - 1).diff(copy.reason(at: @date - 1)).changed_ids
      assert_equal :refuted, copy.reason(at: @date).classify(:aya, :Member)
      record = copy.world_at(at: @date)[:order]
      assert_equal false, record.takeout
      assert_equal "B34", record.code
      assert record.code.frozen?
      assert_equal [:coffee, :coffee], record.items
      assert record.items.frozen?
      assert record.closed?(:items)
      assert_equal %i[members prices], record.fact_sources[[:closed, :items, nil]]
      assert_equal 10, copy.reason(at: @date - 1)[:order].points
    end
  end

  def test_timestamp_round_trip_and_owl_time_precision
    t = ShopDemo.world.timeline
    start = Time.iso8601("2026-01-01T09:00:00.123456789+09:00")
    t.set(:coffee, :price, 600, valid_from: start)
    Dir.mktmpdir do |dir|
      copy = @schema.load_timeline(t.save(File.join(dir, "history.json")))
      assert_equal t.facts, copy.facts
      assert_equal 500, copy.reason(at: start - Rational(1, 10**9))[:coffee].price
      assert_equal 600, copy.reason(at: start)[:coffee].price
      stamp = graph(copy.to_turtle).query([nil, RDF::URI(TIME_NS + "inXSDDateTimeStamp"), nil]).first.object
      assert_equal "2026-01-01T00:00:00.123456789Z", stamp.to_s
      assert_equal "http://www.w3.org/2001/XMLSchema#dateTimeStamp", stamp.datatype.to_s
    end
  end

  def test_invalid_data_is_rejected_before_projection
    Dir.mktmpdir do |dir|
      path = @timeline.save(File.join(dir, "history.json"))
      raw = File.binread(path)
      [
        ->(d) { d["base"]["prefix"] = "urn:other:" },
        ->(d) { d["facts"][0]["valid_until"] = "2027-02-29" },
        ->(d) { d["facts"][0]["valid_from"] = "2026-01-01T24:00:00Z" },
        ->(d) { d["facts"][0]["sources"] = ["missing"] },
        ->(d) { d["facts"][0]["kind"] = "other" },
        ->(d) { d["facts"][0]["closed"] = true },
        ->(d) { d["facts"] << d["facts"].last.merge("value" => 400) }
      ].each do |tamper|
        data = JSON.parse(raw)
        tamper.call(data)
        File.binwrite(path, JSON.generate(data))
        assert_raises(ArgumentError) { @schema.load_timeline(path) }
      end
    end
  end

  def test_history_records_intervals_not_unconditional_triples
    world = @timeline.base_world
    world[:coffee].cite!(:value, :price, 500, :prices)
    t = world.timeline
    t.assert_type(:aya, :Member, valid_until: @date, source: :members)
    t.set(:coffee, :price, 650, valid_from: @date, source: :prices)
    t.assert_not_type(:aya, :Member, valid_from: @date)
    t.set(:order, :items, [], valid_from: @date, closed: true)
    t.assert_not(:order, :items, :coffee, valid_from: @date)
    g = graph(t.to_turtle)
    refute g.has_statement?(RDF::Statement.new(term("aya"), RDF.type, term("Member")))
    assert_empty g.query([term("coffee"), term("price"), nil]).to_a
    assert_empty g.query([term("order"), term("items"), nil]).to_a
    assert_equal 5, g.query([nil, RDF::URI(TIME_NS + "hasTime"), nil]).count
    assert_equal 5, g.query([nil, RDF.type, RDF::URI(TIME_NS + "Interval")]).count
    assert_equal 1, g.query([nil, RDF::URI(TIME_NS + "hasEnd"), nil]).count
    assert_equal 4, g.query([nil, RDF::URI(TIME_NS + "hasBeginning"), nil]).count
    assert_equal 3, g.query([nil, RDF::URI(ONTO_NS + "source"), nil]).count
    assert_equal 1, g.query([nil, RDF::URI(ONTO_NS + "values"), RDF.nil]).count
    assert_equal 2, g.query([nil, RDF.type, RDF::URI(ONTO_NS + "Default")]).count
    assert_equal 1, g.query([nil, RDF.type, RDF::URI(ONTO_NS + "NegativeValue")]).count
    assert_equal 1, g.query([nil, RDF.type, RDF::URI(ONTO_NS + "NonMembership")]).count
    assert_equal 500, t.base_world[:coffee].price
  end

  def test_single_date_exports_only_assertions_even_when_reasoning_fails
    before = @date - 1
    text = @timeline.to_turtle(at: before)
    assert_includes text, ":aya a :Member ."
    assert_includes text, ":coffee :price 500 ."
    refute_includes text, ":order a :Reward ."
    refute_includes text, "time:Interval"
    assert_equal @timeline.reason(at: before).facts_to_turtle, @timeline.facts_to_turtle(at: before)
    assert_equal 10, @schema.world_from_turtle(@timeline.facts_to_turtle(at: before)).reason[:order].points
    assert_includes @timeline.to_turtle(at: @date), ":coffee :price 650 ."
    @timeline.assert_not_type(:aya, :Member, valid_until: @date)
    assert_raises(Onto::InconsistencyError) { @timeline.reason(at: before) }
    assert_includes @timeline.facts_to_turtle(at: before), "owl:complementOf :Member"
    assert_includes @timeline.to_turtle(at: before), ":aya a :Member ."
  end

  private

  def term(name) = RDF::URI(@schema.prefix + name)
  def graph(text) = RDF::Graph.new << RDF::Turtle::Reader.new(text, validate: true, logger: false)
end
