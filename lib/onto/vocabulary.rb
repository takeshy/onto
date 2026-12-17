# frozen_string_literal: true

module Onto
  # 語はクラスでも World の個体でもない。語彙内で名前とコードを識別する。
  class Term
    include Annotations

    attr_reader :name, :vocabulary, :code, :annotations, :broader, :narrower, :related,
                :exact_matches, :close_matches, :links

    def initialize(vocabulary, name, code, deprecated, replaced_by: nil)
      @vocabulary, @name = vocabulary, Onto.name!(name)
      @code = Annotation.text(code) unless code.nil?
      raise ArgumentError, "deprecated は真偽値が必要です" unless [true, false].include?(deprecated)

      @deprecated = deprecated
      unless replaced_by.nil?
        raise ArgumentError, "replaced_by は非推奨語に指定してください" unless deprecated

        @successor = Onto.name!(replaced_by)
      end
      @annotations, @links = [], []
      @broader, @narrower, @related = [], [], []
      @exact_matches, @close_matches = [], []
    end

    def deprecated?
      @deprecated
    end

    # 明示された直後の語と、連鎖をたどって実際に移行できる現行語を分ける。
    def replaced_by
      @vocabulary[@successor] if @successor
    end

    def replacement
      @vocabulary.replacements[@name]
    end

    def iri
      "#{@vocabulary.iri}/#{@name}"
    end

    def ancestors
      reachable(:broader)
    end

    # ブロックには見つかった語と、最短経路上の一つ上の語を渡す。
    def descendants(&block)
      reachable(:narrower, &block)
    end

    def finalize!
      above = ancestors
      raise ArgumentError, ":#{@name} の上下関係が循環しています" if above.include?(self)
      unless @related.empty? || (@related & (above + descendants + [self])).empty?
        raise ArgumentError, ":#{@name} の関連語は自身や上下の語と重複できません"
      end

      @exact_matches = reachable(:exact_matches) - [self]
      @close_matches.concat(@exact_matches)
      [@annotations, @links, @broader, @narrower, @related, @exact_matches, @close_matches].each do |list|
        list.uniq!
        list.freeze
      end
      freeze
    end

    private

    def reachable(direction)
      queue = [self]
      seen = Set.new
      queue.each do |term|
        term.public_send(direction).each do |other|
          next unless seen.add?(other)

          yield other, term if block_given?
          queue << other
        end
      end
      seen.to_a.freeze
    end
  end

  class Vocabulary
    attr_reader :name, :terms, :iri, :replacements

    def initialize(prefix, name)
      @name = Onto.name!(name)
      @iri = "#{prefix}vocab/#{name}".freeze
      @terms, @codes = {}, {}
      @replacements = {}.freeze
    end

    def title(value = nil)
      return @title if value.nil?

      @title = Annotation.text(value)
    end

    def term(name, code: nil, deprecated: false, replaced_by: nil, &block)
      raise ArgumentError, "語の重複: #{name}" if @terms.key?(name)

      entry = Term.new(self, name, code, deprecated, replaced_by: replaced_by)
      if entry.code
        raise ArgumentError, "語彙コードの重複: #{code}" if @codes.key?(code)

        @codes[entry.code] = entry
      end
      Builder.new(entry).instance_eval(&block) if block
      @terms[name] = entry
    end

    def [](name)
      @terms.fetch(name) { raise ArgumentError, ":#{@name} に未定義の語 :#{name}" }
    end

    def by_code(code)
      @codes[code]
    end

    def lookup(text, lang: nil)
      tag = Annotation.language(lang)
      @terms.values.select { |entry| entry.matches_label?(text, tag) }.freeze
    end

    # 定義がすべて揃ってから逆向きの参照を張る。出力用の明示したリンクは別に保持する。
    def link!(schema)
      @terms.each_value do |entry|
        entry.links.each do |kind, scheme, name|
          other = schema.vocabulary(scheme)[name]
          case kind
          when :broader, :narrower
            child, parent = kind == :broader ? [entry, other] : [other, entry]
            child.broader << parent
            parent.narrower << child
          when :related
            entry.related << other
            other.related << entry
          when :exact_match, :close_match
            raise ArgumentError, "対応先には別の語彙を指定してください" if scheme == @name

            if kind == :exact_match
              entry.exact_matches << other
              other.exact_matches << entry
            end
            entry.close_matches << other
            other.close_matches << entry
          end
        end
      end
    end

    def finalize!
      @replacements = resolve_replacements
      @terms.each_value(&:finalize!)
      @terms.freeze
      @codes.freeze
      freeze
    end

    private

    def resolve_replacements
      resolved = {}
      @terms.each_value do |term|
        next unless term.deprecated?

        path = Set.new
        current = term
        while current&.deprecated? && !resolved.key?(current.name)
          raise ArgumentError, "後継語が循環しています: :#{current.name}" unless path.add?(current.name)

          current = current.replaced_by
        end
        target = current&.deprecated? ? resolved.fetch(current.name) : current
        path.each { |name| resolved[name] = target }
      end
      resolved.compact.freeze
    end

    class Builder
      def initialize(entry)
        @entry = entry
      end

      %i[pref_label alt_label definition].each do |kind|
        define_method(kind) { |text, lang: nil| @entry.annotate(kind, text, lang) }
      end

      %i[broader narrower related].each do |kind|
        define_method(kind) do |name|
          @entry.links << [kind, @entry.vocabulary.name, Onto.name!(name)].freeze
        end
      end

      %i[exact_match close_match].each do |kind|
        define_method(kind) do |scheme, name|
          @entry.links << [kind, Onto.name!(scheme), Onto.name!(name)].freeze
        end
      end
    end
    private_constant :Builder
  end
end
