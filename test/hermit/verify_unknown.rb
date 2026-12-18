# frozen_string_literal: true

require "minitest/autorun"
require "onto"
require_relative "../../script/hermit"

# JDK と Maven を使うため rake hermit でのみ実行する。
class VerifyUnknownTest < Minitest::Test
  def test_both_possibilities_and_missing_proofs
    shop = Onto.define(prefix: "https://example.org/shop#") do
      concept :Member
      concept :Eligible
      concept(:Excluded) { disjoint_with :Eligible }
      concept :Ineligible do
        sub_class_of union_of(:Member, complement_of(:Eligible))
        sub_class_of union_of(complement_of(:Member), complement_of(:Eligible))
      end
      concept :Customer do
        sub_class_of union_of(:Member, :Eligible)
        sub_class_of union_of(complement_of(:Member), :Eligible)
      end
    end
    world = shop.new_world
    world.individual(:aya, type: :Customer)
    snapshot = world.reason

    assert_raises(ArgumentError) { HermitComparison.verify_unknown(snapshot, :aya, :Customer) }
    assert_equal :both_possible, HermitComparison.verify_unknown(snapshot, snapshot[:aya], :Member)
    assert_equal :entailed, HermitComparison.verify_unknown(snapshot, :aya, :Eligible)
    assert_equal :refuted, HermitComparison.verify_unknown(snapshot, :aya, :Excluded)
    assert_equal :unknown, snapshot.classify(:aya, :Eligible)

    world[:aya].assert_type!(:Ineligible)
    assert_equal :inconsistent, HermitComparison.verify_unknown(world.reason, :aya, :Eligible)
  end
end
