# frozen_string_literal: true

module Onto
  class ProjectedIndividual
    EXTEND = Kernel.instance_method(:extend)
    FREEZE = Kernel.instance_method(:freeze)
    private_constant :EXTEND, :FREEZE

    attr_reader :id, :asserted_types, :inferred_types, :all_types

    def initialize(record, snapshot)
      @id = record.id
      @record, @snapshot = record, snapshot
      @asserted_types = record.asserted_types.to_a.freeze
      @all_types = snapshot.types_map.fetch(@id).to_a.freeze
      @inferred_types = (@all_types - @asserted_types).freeze
      # 概念のメソッドが投影の組み立てや凍結を上書きしないようにする。
      @all_types.each { |t| EXTEND.bind_call(self, snapshot.schema.concepts.fetch(t).mod) }
      FREEZE.bind_call(self)
    end
  end
end
