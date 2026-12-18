# frozen_string_literal: true

module Onto
  module Exporters
    # 履歴を一つの無条件な事実集合にしない。期間は OWL-Time、
    # 事実の有効性・置換・閉鎖は Onto の語彙で表す。
    class TimelineTurtle
      def self.render(timeline) = new(timeline).render

      def initialize(timeline)
        @timeline = timeline
        @schema = timeline.schema
        @source_nodes = timeline.sources.keys.each_with_index.to_h { |id, index| [id, "_:source#{index}"] }
      end

      def render
        lines = [
          "@prefix time: <http://www.w3.org/2006/time#> .",
          "@prefix rdf: <http://www.w3.org/1999/02/22-rdf-syntax-ns#> .",
          "@prefix onto: <urn:onto:timeline:> .",
          @schema.to_turtle, ""
        ]
        @timeline.sources.each do |id, source|
          parts = ["a onto:Source", "onto:id #{JSON.generate(id)}", "rdfs:label #{JSON.generate(source[:name])}"]
          parts << "onto:url #{JSON.generate(source[:url])}" if source[:url]
          lines << "#{@source_nodes.fetch(id)} #{parts.join(' ; ')} ."
        end
        base = @timeline.base_world
        base.frozen_facts.records.each_value do |record|
          record.fact_sources.each do |(kind, field, value), ids|
            parts = ["a onto:Citation", "onto:kind #{JSON.generate(kind)}", "rdf:subject :#{record.id}"]
            parts.concat(description(kind, field, value))
            ids.each { |id| parts << "onto:source #{@source_nodes.fetch(id)}" }
            lines << "[] #{parts.join(' ; ')} ."
          end
        end
        # 価格などの基準値は期間付きの値と同時に成立するとは限らない。
        @timeline.facts.select { |f| f.kind == :value }.map { |f| [f.id, f.field] }.uniq.each do |id, field|
          record = base[id]
          value = record.props[field]
          if !value.nil? || record.closed?(field)
            parts = ["a onto:Default", "rdf:subject :#{id}", "rdf:predicate :#{field}"]
            parts.concat(values(field, value)) unless value.nil?
            parts << "onto:closed true" if record.closed?(field)
            lines << "[] #{parts.join(' ; ')} ."
          end
          record.open_property!(field) if record.closed?(field)
          record.set!(field, nil)
        end
        lines << base.closure_to_turtle
        @timeline.facts.each { |fact| lines << statement(fact) }
        lines.join("\n")
      end

      private

      def statement(fact)
        type = { type: "Membership", not_a: "NonMembership", negative: "NegativeValue", value: "Assignment" }
        parts = ["a onto:#{type.fetch(fact.kind)}", "rdf:subject :#{fact.id}"]
        parts.concat(description(fact.kind, fact.field, fact.value))
        parts << "onto:closed true" if fact.closed
        parts << "a rdf:Statement" if fact.kind == :type || (fact.kind == :value && !fact.value.is_a?(Array))
        fact.sources.each { |source| parts << "onto:source #{@source_nodes.fetch(source)}" }
        interval = ["a time:Interval, onto:HalfOpenInterval"]
        interval << "time:hasBeginning #{instant(fact.valid_from)}" if fact.valid_from
        interval << "time:hasEnd #{instant(fact.valid_until)}" if fact.valid_until
        parts << "time:hasTime [ #{interval.join(' ; ')} ]"
        "[] #{parts.join(" ;\n   ")} ."
      end

      def description(kind, field, value)
        return ["rdf:predicate rdf:type", "rdf:object :#{field}"] if %i[type not_a].include?(kind)
        return ["rdf:predicate :#{field}", "onto:closed true"] if kind == :closed

        ["rdf:predicate :#{field}", *values(field, value)]
      end

      def values(field, value)
        spec = @schema.property!(field)
        terms = Array(value).map { |item| Turtle.property_value(@schema, spec, item) }
        value.is_a?(Array) ? ["onto:values ( #{terms.join(' ')} )"] : ["rdf:object #{terms.first}"]
      end

      def instant(point)
        prop, datatype = point.is_a?(Time) ? %w[inXSDDateTimeStamp dateTimeStamp] : %w[inXSDDate date]
        %([ a time:Instant ; time:#{prop} "#{Timeline.iso(point)}"^^xsd:#{datatype} ])
      end
    end
  end
end
