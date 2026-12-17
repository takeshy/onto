# frozen_string_literal: true

module Onto
  # 旧 Snapshot の明示した事実だけを新スキーマに写して再推論する。
  class SchemaPreview
    Issue = Data.define(:stage, :id, :field, :message) do
      def explain
        [id&.inspect, field&.inspect, message].compact.join("  ")
      end
    end

    attr_reader :issues, :snapshot, :diff, :conflicts

    def initialize(comparison, source)
      unless source.is_a?(Snapshot) && source.schema.equal?(comparison.before)
        raise ArgumentError, "変更前のスキーマで作成した Snapshot が必要です"
      end

      @issues = []
      @conflicts = [].freeze
      if comparison.before.prefix != comparison.after.prefix
        issue(:schema, nil, :prefix, "名前空間が異なるため、同じ ID として比較できません。")
      else
        world = comparison.after.new_world
        source.records.each_value { |record| copy_record(source.schema, record, world) }
        source.different_pairs.each { |left, right| world.assert_different!(left, right) }
        source.asserted_identity_pairs.each { |left, right| world.assert_same!(left, right) }
        @snapshot = reason(world) if @issues.empty?
        @diff = Diff.new(source, @snapshot, comparison: comparison) if @snapshot
      end
      @issues.freeze
      freeze
    end

    def success?
      issues.empty?
    end

    def explain
      success? ? diff.explain : issues.map(&:explain).join("\n")
    end

    private

    def issue(stage, id, field, message)
      @issues << Issue.new(stage, id, field, message.freeze)
    end

    def copy_record(schema, record, world)
      copy = world.individual(record.id)
      record.asserted_types.each do |type|
        copy.assert_type!(type)
      rescue ArgumentError => e
        issue(:facts, record.id, :type, e.message)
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
    end

    def reason(world)
      world.reason
    rescue InconsistencyError, ArgumentError => e
      @conflicts = e.conflicts if e.is_a?(InconsistencyError)
      issue(:reasoning, nil, nil, e.message)
      nil
    end
  end
end
