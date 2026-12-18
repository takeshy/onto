# frozen_string_literal: true

require "onto"
require "json"

# 再現・縮小用の入力は DSL を実行するコードではなく、公理と事実の配列で持つ。
module HermitCases
  TYPES = %i[A B C D E F].freeze
  PROPS = %i[links parts].freeze
  IDS = %i[x y z].freeze
  COUNTS = %i[min_cardinality max_cardinality exact_cardinality].freeze
  COMPOUNDS = %i[union_of intersection_of].freeze
  OPERATORS = [*COMPOUNDS, :complement_of, :some_values_from, :all_values_from, *COUNTS].freeze

  class Generator
    def initialize(seed)
      @random = Random.new(seed)
    end

    def pick(options) = options.sample(random: @random)

    def generate
      rows = []
      rows << [:disjoint_with, *TYPES.take(3).sample(2, random: @random)] if @random.rand(4).positive?
      rows << [:sub_class_of, :C, pick(%i[A B])] if @random.rand(3).zero?
      # 定義間の参照は先行する名前だけを選ぶ。宣言順は最後にシャッフルする。
      (3...TYPES.size).each do |i|
        @names = TYPES.take(i)
        rows << [pick(%i[sub_class_of equivalent_to]), TYPES[i], expression(@random.rand(2..3))]
        rows << [:sub_class_of, TYPES[i], expression(1)] if @random.rand(4).zero?
      end
      IDS.each_with_index do |id, i|
        rows << [:type, id, pick(i.zero? ? TYPES : TYPES.take(3))]
        PROPS.each do |prop|
          IDS.drop(i + 1).each { |to| rows << [:edge, id, prop, to] if @random.rand(2).zero? }
          rows << [:close, id, prop] if @random.rand(3).zero?
        end
      end
      rows << [:different, :y, :z] if @random.rand(2).zero?
      rows.shuffle(random: @random)
    end

    private

    def expression(depth, operand: true)
      return pick(@names) if depth.zero?

      # has_value は直接の filler にできない。論理演算の項または概念の制約に限る。
      op = pick(operand ? [*OPERATORS, :has_value] : OPERATORS)
      case op
      when :has_value then [op, pick(PROPS), pick(IDS)]
      when :complement_of then [op, expression(depth - 1)]
      when *COMPOUNDS
        left = expression(depth - 1)
        right = expression(@random.rand(0...depth))
        right = pick(@names - [left]) if left == right || (left.is_a?(Array) && left.first == Array(right).first)
        [op, left, right]
      when *COUNTS
        expr = [op, pick(PROPS), @random.rand(op == :min_cardinality ? 1..2 : 0..2)]
        expr << expression(depth - 1, operand: false) if @random.rand(4).positive?
        expr
      else
        [op, pick(PROPS), expression(depth - 1, operand: false)]
      end
    end
  end

  module_function

  def load_case(path)
    convert = lambda do |value|
      case value
      when Array then value.map { |part| convert.call(part) }
      when String then value.to_sym
      when Integer then value
      else raise ArgumentError, "Invalid case element #{value.inspect}"
      end
    end
    convert.call(JSON.parse(File.binread(path)))
  end

  # 縮小しても DSL の引数の種類を保つ。演算子を部分式で置換し、個数と修飾も減らす。
  def simpler(expr, position)
    return [] unless expr.is_a?(Array)

    op, a, b, c = expr
    compound = COMPOUNDS.include?(op) || op == :complement_of
    indices = case op
              when *COMPOUNDS then [1, 2]
              when :complement_of then [1]
              when :some_values_from, :all_values_from then [2]
              when *COUNTS then c ? [3] : []
              else []
              end
    choices = []
    if COUNTS.include?(op)
      choices << [op, a, b] if c
      b.times { |n| choices << expr.dup.tap { |e| e[2] = n } }
    end
    indices.each do |index|
      part = expr.fetch(index)
      choices << part unless (position == :equivalent_to && part.is_a?(Symbol)) ||
                             (position == :filler && Array(part).first == :has_value)
      simpler(part, compound ? :operand : :filler).each do |smaller|
        replacement = expr.dup
        replacement[index] = smaller
        next if COMPOUNDS.include?(op) && replacement[1] == replacement[2]

        choices << replacement
      end
    end
    choices.uniq
  end

  def reductions(rows)
    options = [rows.select { |r| TYPES.include?(r[1]) }]
    rows.each_with_index do |(op, name, expr), i|
      options << rows.dup.tap { |copy| copy.delete_at(i) }
      next unless %i[sub_class_of equivalent_to].include?(op)

      simpler(expr, op).each do |smaller|
        options << rows.dup.tap { |copy| copy[i] = [op, name, smaller] }
      end
    end
    options.uniq.reject { |r| r == rows }.sort_by { |r| [r.size, r.flatten.size] }
  end

  def compile(dsl, expr)
    return expr if TYPES.include?(expr)

    op, a, b, c = expr
    case op
    when *COMPOUNDS then dsl.public_send(op, compile(dsl, a), compile(dsl, b))
    when :complement_of then dsl.complement_of(compile(dsl, a))
    when :has_value then dsl.has_value(a, b)
    when :some_values_from, :all_values_from then dsl.public_send(op, a, is_a: compile(dsl, b))
    when *COUNTS then dsl.public_send(op, a, b, **(c ? { is_a: compile(dsl, c) } : {}))
    else raise ArgumentError, "Unknown expression #{expr.inspect}"
    end
  end

  def build(rows)
    names = (rows.map { |r| r[1] } & TYPES) | TYPES
    schema = Onto.define(prefix: "https://example.org/fuzz#") do
      names.each do |name|
        concept(name) do
          PROPS.each { |prop| property prop, multiple: true } if name == :A
          rows.each do |op, subject, arg|
            next unless subject == name

            case op
            when :disjoint_with then disjoint_with arg
            when :sub_class_of, :equivalent_to then public_send(op, HermitCases.compile(self, arg))
            end
          end
        end
      end
    end
    world = schema.new_world
    IDS.each { |id| world.individual(id) }
    edges = rows.select { |r| r.first == :edge }
    edges.group_by { |_, id, prop, _| [id, prop] }.each do |(id, prop), values|
      world[id].set!(prop, values.map(&:last))
    end
    rows.each do |op, id, value|
      case op
      when :type then world[id].assert_type!(value)
      when :close then world[id].close_property!(value)
      when :different then world.assert_different!(id, value)
      end
    end
    world
  end
end
