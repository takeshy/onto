# frozen_string_literal: true

module Onto
  class Repairs
    # 証明に含まれない代替案も残し、試す順番だけを変える。
    class Order
      def initialize(snapshot, violations)
        @fields = violations.map { |v| [v.id, v.property] }.to_set
        @subjects = violations.map(&:id).to_set
        proofs = violations.filter_map do |v|
          next unless snapshot.records.key?(v.id)

          case v.rule
          when :entails, :refutes, :unknown then snapshot.evidence(v.id, v.property)
          when :responds_to
            snapshot.method_evidence(v.id, v.property) if snapshot.method_providers(v.id, v.property).any?
          end
        end
        @supports = Edit.supports(proofs)
        @neighbors = Set.new
        snapshot.records.each do |id, record|
          record.props.each do |prop, raw|
            next unless snapshot.schema.property!(prop).object?

            Array(raw).each do |other|
              @neighbors << other if @subjects.include?(id)
              @neighbors << id if @subjects.include?(other)
            end
          end
        end
      end

      def prioritize(edits)
        buckets = Array.new(4) { [] }
        edits.each { |edit| buckets[priority(edit)] << edit }
        buckets.flatten(1)
      end

      private

      def priority(edit)
        return 0 if @supports.include?(edit) || @fields.include?([edit.id, edit.field])
        return 1 if @subjects.include?(edit.id)
        return 2 if @neighbors.include?(edit.id)

        3
      end
    end
    private_constant :Order
  end
end
