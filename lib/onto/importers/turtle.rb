# frozen_string_literal: true

require "rdf/turtle"

module Onto
  module Importers
    # 既存スキーマに対する事実だけを新しい World に読み込む。
    class Turtle
      def initialize(schema)
        @schema = schema
        @world = schema.new_world
        @nodes = {}
        @terms = {}
      end

      def read(text)
        raise ArgumentError, "Turtle の文字列を指定してください" unless text.is_a?(String)

        RDF::Turtle::Reader.new(text, validate: true, logger: false).each_statement do |statement|
          subject, predicate, object = statement.to_triple
          props = (@nodes[subject] ||= {})
          (props[predicate] ||= Set.new) << object
        end
        @nodes.keys.reject(&:node?).each { |iri| read_subject(local(iri), @nodes.delete(iri)) }
        @nodes.keys.each do |node|
          read_negative(node) if @nodes[node][RDF.type]&.include?(RDF::OWL.NegativePropertyAssertion)
        end
        raise ArgumentError, "未対応の空白ノードがあります" unless @nodes.empty?

        @world
      rescue RDF::ReaderError => e
        raise ArgumentError, "不正な Turtle です: #{e.message}"
      end

      private

      def local(iri)
        unless iri.uri? && iri.to_s.start_with?(@schema.prefix)
          raise ArgumentError, "対象外の IRI です: #{iri}"
        end

        Onto.name!(iri.to_s.delete_prefix(@schema.prefix).to_sym)
      end

      def read_subject(id, props)
        differences = props.delete(RDF::OWL.differentFrom)
        differences&.each { |other| @world.assert_different!(id, local(other)) }
        identities = props.delete(RDF::OWL.sameAs)
        identities&.each { |other| @world.assert_same!(id, local(other)) }
        return if props.empty?

        types = props.delete(RDF.type) || []
        restrictions, names = types.partition(&:node?)
        names.delete(RDF::OWL.NamedIndividual)
        record = @world.individual(id, type: names.map { |iri| local(iri) })
        props.each do |iri, objects|
          spec = @schema.property!(local(iri))
          values = objects.map { |object| decode(spec, object) }
          record.public_send("#{spec.name}=", values.size == 1 ? values.first : values)
        end
        restrictions.each do |node|
          if @nodes.dig(node, RDF::OWL.complementOf)
            type, target = fields(node, RDF.type, RDF::OWL.complementOf)
            raise ArgumentError, "非所属の表明には owl:Class が必要です" unless type == RDF::OWL.Class

            record.assert_not_type!(local(target))
          else
            close(record, node)
          end
        end
      end

      def read_negative(node)
        props = @nodes.fetch(node)
        target = props.key?(RDF::OWL.targetIndividual) ? RDF::OWL.targetIndividual : RDF::OWL.targetValue
        _, source, property, object = fields(node, RDF.type, RDF::OWL.sourceIndividual, RDF::OWL.assertionProperty, target)
        spec = @schema.property!(local(property))
        expected = spec.object? || spec.vocabulary ? RDF::OWL.targetIndividual : RDF::OWL.targetValue
        raise ArgumentError, "否定表明の対象とプロパティの型が一致しません" unless target == expected

        id = local(source)
        record = begin
          @world[id]
        rescue KeyError
          raise ArgumentError, "否定表明の主語 :#{id} が未登録です"
        end
        record.assert_not!(spec.name, decode(spec, object))
      end

      def decode(spec, object)
        if spec.vocabulary
          index = @terms[spec.vocabulary] ||= @schema.vocabulary(spec.vocabulary).terms.values.to_h do |term|
            [term.iri, term.name]
          end
          return index.fetch(object.to_s) if object.uri? && index.key?(object.to_s)
        elsif spec.object?
          return local(object)
        elsif object.literal? && object.datatype == RDF::XSD[spec.type] && object.valid?
          return object.object
        end
        raise ArgumentError, ":#{spec.name} の RDF 値が不正です: #{object}"
      end

      # 対応する構文だけを消費する。未知の制約や壊れたリストを閉鎖と解釈しない。
      def fields(node, *predicates)
        props = @nodes.delete(node) if node.node?
        unless props && props.size == predicates.size && predicates.all? { |p| props[p]&.size == 1 }
          raise ArgumentError, "未対応の閉鎖公理または否定表明です"
        end

        predicates.map { |p| props.fetch(p).first }
      end

      def close(record, node)
        type, property, filler = fields(node, RDF.type, RDF::OWL.onProperty, RDF::OWL.allValuesFrom)
        raise ArgumentError, "閉鎖公理には owl:Restriction が必要です" unless type == RDF::OWL.Restriction

        prop = local(property)
        record.close_property!(prop)
        listed = filler == RDF::OWL.Nothing ? [] : enumeration(filler)
        unless listed.to_set == Array(record.props[prop]).to_set
          raise ArgumentError, ":#{record.id} の :#{prop} の閉鎖一覧が明示値と一致しません"
        end
      end

      def enumeration(node)
        type, cell = fields(node, RDF.type, RDF::OWL.oneOf)
        raise ArgumentError, "閉鎖一覧には owl:Class が必要です" unless type == RDF::OWL.Class

        ids = []
        until cell == RDF.nil
          item, cell = fields(cell, RDF.first, RDF.rest)
          ids << local(item)
        end
        ids
      end
    end
  end
end
