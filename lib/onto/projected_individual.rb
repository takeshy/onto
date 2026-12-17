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

    def initialize(record, snapshot)
      @id = record.id
      @record, @snapshot = record, snapshot
      @asserted_types = record.asserted_types.to_a.freeze
      @all_types = snapshot.types_map.fetch(@id).to_a.freeze
      @inferred_types = (@all_types - @asserted_types).freeze
      schema = snapshot.schema
      parents = @all_types.flat_map { |type| schema.concepts.fetch(type).parents }.uniq
      # 子の include 順で祖先を組み込んでから、各祖先の extended フックを呼ぶ。
      extension_order = (@all_types - parents).sort.reverse + parents.sort
      # 概念のメソッドが投影の組み立てや凍結を上書きしないようにする。
      extension_order.each { |type| EXTEND.bind_call(self, schema.concepts.fetch(type).mod) }
      FREEZE.bind_call(self)
    end
  end
end
