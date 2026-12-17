# frozen_string_literal: true

require "tmpdir"
require_relative "test_helper"
require_relative "../examples/shop"

class CompactDiffTest < CafeTest
  def with_file
    Dir.mktmpdir { |dir| yield File.join(dir, "差分.json") }
  end

  def test_one_edit_scales_with_changed_facts
    w = Cafe.new_world
    1000.times { |i| w.individual(:"drink_#{i}", type: :Drink).price = 500 }
    copy = w.dup
    copy[:drink_0].price = 650
    with_file do |path|
      diff = w.fact_diff(copy)
      size = File.size(diff.save(path))
      assert_equal path, diff.save(path, compact: true)
      assert_operator File.size(path), :<, size / 100
      raw = File.binread(path)
      refute_includes raw, "drink_999"
      assert_equal [[%w[value drink_0 price], [500], [650]]], JSON.parse(raw)["changes"]
      loaded = Cafe.load_fact_diff(path, base: w)
      assert_equal 500, w[:drink_0].price
      assert loaded.apply_to(w).committed?
      assert w.same_facts?(copy)
      assert loaded.reverse.apply_to(w).committed?
      assert_equal 500, w[:drink_0].price
    end
  end

  def test_joins_sources_order_nil_false_and_declarations
    a = ShopDemo.world
    a.individual(:old)
    a.assert_same!(:aya, :alias)
    b = ShopDemo.world
    b.source(:db, name: "台帳")
    b.individual(:extra, type: %i[Member Customer])
    r = b[:order]
    r.set!(:items, %i[coffee coffee], source: :db)
    r.close_property!(:items, source: :db)
    r.set!(:takeout, false, source: :db)
    r.pickup = nil
    r.assert_not!(:code, "別", source: :db)
    b.assert_not_type!(:coffee, :Member, source: :db)
    b.assert_different!(:aya, :coffee)
    with_file do |path|
      [[a, b], [b, a], [b, b]].each do |from, to|
        from.fact_diff(to).save(path, compact: true)
        loaded = ShopDemo::Shop.load_fact_diff(path, base: from)
        target = from.dup
        assert loaded.apply_to(target).committed?
        assert target.same_facts?(to)
        assert loaded.reverse.apply_to(target).committed?
        assert target.same_facts?(from)
      end
    end
  end

  def test_reordering_and_inconsistent_input
    a = Cafe.new_world
    a.individual(:x, type: %i[Plant Dairy])
    a.individual(:y, type: %i[Ingredient Plant])
    b = Cafe.new_world
    b.individual(:y, type: %i[Plant Ingredient])
    b.individual(:x, type: :Dairy)
    with_file do |path|
      a.fact_diff(b).save(path, compact: true)
      loaded = Cafe.load_fact_diff(path, base: a)
      assert loaded.apply_to(a).committed?
      assert a.same_facts?(b)
      refute loaded.reverse.apply_to(a).committed?
    end
  end

  def test_wrong_base_duplicate_unknown_and_corrupt_changes
    a = ShopDemo.world
    b = a.dup
    b[:coffee].price = 600
    other = a.dup
    other[:order].pickup = "13:00"
    with_file do |path|
      assert_raises(ArgumentError) { a.fact_diff(b).save(path, compact: 1) }
      a.fact_diff(b).save(path, compact: true)
      loader = -> { ShopDemo::Shop.load_fact_diff(path, base: a) }
      assert_raises(ArgumentError) { ShopDemo::Shop.load_fact_diff(path) }
      assert_raises(ArgumentError) { ShopDemo::Shop.load_fact_diff(path, base: other) }
      assert_raises(ArgumentError) { Cafe.load_fact_diff(path, base: Cafe.new_world) }
      doc = JSON.parse(File.binread(path))
      [doc.merge("after" => "bad"), doc.merge("version" => "bad"),
       doc.merge("changes" => doc["changes"] * 2),
       doc.merge("changes" => [[%w[value coffee price], [501], [600]]]),
       doc.merge("changes" => [[%w[value coffee price], [500], [601]]]),
       doc.merge("changes" => [[%w[bad x], [], [1]]]),
       doc.merge("changes" => [[%w[record coffee], [0], [2]]])].each do |bad|
        File.binwrite(path, JSON.generate(bad))
        assert_raises(ArgumentError) { loader.call }
      end
      assert a.same_facts?(ShopDemo.world)
    end
  end
end
