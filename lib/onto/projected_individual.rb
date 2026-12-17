# frozen_string_literal: true

module Onto
  class ProjectedIndividual
    EXTEND = Kernel.instance_method(:extend)
    FREEZE = Kernel.instance_method(:freeze)
    private_constant :EXTEND, :FREEZE

    attr_reader :id, :asserted_types, :inferred_types, :all_types

    # 実際のメソッド探索順を使い、概念が提供する公開メソッドだけを集める。
    def self.method_owners(item, schema)
      MethodResolution.new(item, schema).owners
    end

    def initialize(record, snapshot, orders = {})
      @id = record.id
      @record, @snapshot = record, snapshot
      @asserted_types = record.asserted_types.to_a.freeze
      @all_types = snapshot.types_map.fetch(@id).to_a.freeze
      @inferred_types = (@all_types - @asserted_types).freeze
      schema = snapshot.schema
      # 同じ型構成の拡張順だけを共有し、extended フックは個体ごとに呼ぶ。
      extension_order = orders[@all_types] ||= begin
        parents = @all_types.flat_map { |type| schema.concepts.fetch(type).parents }.uniq
        ((@all_types - parents).sort.reverse + parents.sort).freeze
      end
      # 概念のメソッドが投影の組み立てや凍結を上書きしないようにする。
      extension_order.each { |type| EXTEND.bind_call(self, schema.concepts.fetch(type).mod) }
      FREEZE.bind_call(self)
    end
  end
end
