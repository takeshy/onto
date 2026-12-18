# frozen_string_literal: true

module Onto
  # 旧 Snapshot の明示した事実だけを新スキーマに写して再推論する。
  class SchemaPreview < Preview
    attr_reader :before_contract_violations, :contract_violations

    def initialize(comparison, source, ensure_contract: nil)
      unless source.is_a?(Snapshot) && source.schema.equal?(comparison.before)
        raise ArgumentError, "変更前のスキーマで作成した Snapshot が必要です"
      end

      contracts = Validation.contracts(comparison.before, ensure_contract)
      @before_contract_violations = Validation.violations(contracts, source)
      super(source, comparison: comparison) do
        if comparison.before.prefix != comparison.after.prefix
          issue(:schema, nil, :prefix, "名前空間が異なるため、同じ ID として比較できません。")
          next
        end

        @contracts = contracts.filter_map do |contract|
          contract.for_schema(comparison.after)
        rescue ArgumentError => e
          issue(:contract_migration, nil, nil, e.message)
          nil
        end.freeze

        world = comparison.after.new_world
        source.sources.each { |id, metadata| world.source(id, **metadata) }
        source.records.each_value { |record| copy_record(source.schema, record, world) }
        source.different_pairs.each { |left, right| world.assert_different!(left, right) }
        source.asserted_identity_pairs.each { |left, right| world.assert_same!(left, right) }
        world
      end
    end

    private

    # 契約違反でも推論結果と差分はレビューできるようにする。
    def reason(world)
      result = super
      return unless result

      @contract_violations = Validation.violations(@contracts, result)
      @contract_violations.each { |v| issue(:contract, v.id, v.property, v.message) }
      result
    end

    def copy_record(schema, record, world)
      copy = world.individual(record.id)
      record.asserted_types.each do |type|
        copy.assert_type!(type)
      rescue ArgumentError => e
        issue(:facts, record.id, :type, e.message)
      end
      record.negative_types.each do |type|
        copy.assert_not_type!(type)
      rescue ArgumentError => e
        issue(:facts, record.id, :not_a, e.message)
      end
      record.props.each do |name, raw|
        old = schema.property!(name)
        new_spec = world.schema.property!(name)
        if !raw.nil? && (old.type != new_spec.type || old.vocabulary != new_spec.vocabulary)
          issue(:facts, record.id, name, "値の型または参照する語彙が変わりました。")
          next
        end
        copy.public_send("#{name}=", raw)
      rescue ArgumentError => e
        issue(:facts, record.id, name, e.message)
      end
      record.negative_assertions.each do |name, value|
        old = schema.property!(name)
        new_spec = world.schema.property!(name)
        if old.type != new_spec.type || old.vocabulary != new_spec.vocabulary
          issue(:facts, record.id, name, "否定した値の型または参照する語彙が変わりました。")
          next
        end
        copy.assert_not!(name, value)
      rescue ArgumentError => e
        issue(:facts, record.id, name, e.message)
      end
      record.closed_properties.each do |name|
        copy.close_property!(name)
      rescue ArgumentError => e
        issue(:facts, record.id, name, e.message)
      end
      record.fact_sources.each do |key, ids|
        copy.cite!(*key, ids)
      rescue ArgumentError => e
        issue(:facts, record.id, key[1], e.message)
      end
    end
  end
end
