# frozen_string_literal: true

module Onto
  # type を省略した場合は個体参照。リテラルには専用の型を指定する。
  class Property
    attr_reader :name, :type, :multiple, :inverse_of, :transitive, :domain, :range, :vocabulary
    attr_reader :symmetric, :super_properties, :functional, :inverse_functional

    def initialize(name, type, multiple, inverse_of: nil, transitive: false, domain: nil, range: nil,
                   vocabulary: nil, schema: nil, symmetric: false, sub_property_of: nil, functional: false,
                   inverse_functional: false)
      raise ArgumentError, "未対応の型: #{type.inspect}" unless %i[object integer string boolean].include?(type)
      raise ArgumentError, "multiple は真偽値で指定してください" unless [true, false, nil].include?(multiple)

      @name, @type, @multiple = Onto.name!(name), type, multiple
      unless vocabulary.nil?
        raise ArgumentError, "語彙とリテラル型は併用できません" unless type == :object

        @type, @vocabulary, @schema = :term, Onto.name!(vocabulary), schema
      end
      raise ArgumentError, "transitive は真偽値で指定してください" unless [true, false].include?(transitive)
      raise ArgumentError, "symmetric は真偽値で指定してください" unless [true, false].include?(symmetric)
      raise ArgumentError, "functional は真偽値で指定してください" unless [true, false].include?(functional)
      unless [true, false].include?(inverse_functional)
        raise ArgumentError, "inverse_functional は真偽値で指定してください"
      end
      unless sub_property_of.nil? || sub_property_of.is_a?(Symbol) ||
             (sub_property_of.is_a?(Array) && !sub_property_of.empty?)
        raise ArgumentError, "sub_property_of に上位プロパティを Symbol または空でない配列で指定してください"
      end

      @inverse_of = Onto.name!(inverse_of) unless inverse_of.nil?
      @transitive = transitive
      @symmetric = symmetric
      @functional = functional
      @inverse_functional = inverse_functional
      @super_properties = Array(sub_property_of).map { |prop| Onto.name!(prop) }.uniq.sort.freeze
      @domain = Onto.name!(domain) unless domain.nil?
      @range = Onto.name!(range) unless range.nil?
      raise ArgumentError, "range には個体参照が必要です" if @range && !object?
      if !object? && (@inverse_of || @transitive || @symmetric || @functional ||
                      @inverse_functional || !@super_properties.empty?)
        raise ArgumentError, ":#{name} の関係推論にはオブジェクトプロパティが必要です"
      end
      # 読み取りメソッドが個体の ID や freeze などを上書きするのを防ぐ。
      if Record.method_defined?(name) || ProjectedIndividual.method_defined?(name)
        raise ArgumentError, "プロパティ :#{name} は個体の既存メソッドと重複します"
      end
      freeze
    end

    def signature
      [@type, @multiple, @inverse_of, @transitive, @domain, @range, @vocabulary, @symmetric, @super_properties,
       @functional, @inverse_functional]
    end

    def object?
      @type == :object
    end

    def normalize(value)
      return nil if value.nil?
      if value.is_a?(Array)
        raise ArgumentError, ":#{@name} は単一値です" if @multiple == false
        return value.map { |v| normalize_one(v) }.freeze
      end

      v = normalize_one(value)
      @multiple ? [v].freeze : v
    end

    def to_turtle
      return ":#{@name} a owl:ObjectProperty ." if object? || @vocabulary

      ":#{@name} a owl:DatatypeProperty ; rdfs:range xsd:#{@type} ."
    end

    private

    def normalize_one(v)
      case @type
      when :term
        vocab = @schema.vocabulary(@vocabulary)
        return v.name if v.is_a?(Term) && v.vocabulary.equal?(vocab) && vocab[v.name].equal?(v)

        return vocab[Onto.name!(v)].name
      when :object
        v = v.id if v.is_a?(Record) || v.is_a?(ProjectedIndividual)
        return Onto.name!(v)
      when :integer then return v if v.is_a?(Integer)
      when :string  then return String.new(v).freeze if v.is_a?(String)
      when :boolean then return v if v.equal?(true) || v.equal?(false)
      end
      raise ArgumentError, ":#{@name} の値には :#{@type} が必要です"
    end
  end
end
