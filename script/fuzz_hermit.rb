# frozen_string_literal: true

require "fileutils"
require_relative "check_hermit"
require_relative "hermit_cases"

module HermitFuzz
  Difference = Data.define(:query, :hermit, :onto) do
    def kind
      return :consistency if query.end_with?("consistent")

      onto == :unknown ? :missing : :unsound
    end

    def to_s = "#{kind} #{query} HermiT=#{hermit} Onto=#{onto}"
  end

  module_function

  def schema_answers(rows)
    rows.to_h { |row| ["schema #{row}", :entailed] }
  end

  def individual_answers(rows)
    answers = {}
    rows.each do |row|
      id, *parts = row.split
      next unless HermitCases::IDS.include?(id.to_sym) && HermitCases::TYPES.include?(parts.last.to_sym)
      next unless parts.size == 1 || (parts.size == 2 && parts.first == "not")

      answers["individual #{id} #{parts.last}"] = parts.size == 2 ? :refuted : :entailed
    end
    answers
  end

  def differences(expected, actual)
    (expected.keys | actual.keys).sort.filter_map do |query|
      left = expected.fetch(query, :unknown)
      right = actual.fetch(query, :unknown)
      Difference.new(query, left, right) unless left == right
    end
  end

  def compare(world, schema_rows, individual_rows)
    if schema_rows == ["INCONSISTENT"]
      return [Difference.new("schema consistent", false, :unknown)]
    end
    actual = HermitComparison.classify_schema(world.schema, probes: false)
    result = differences(schema_answers(schema_rows), schema_answers(actual))
    begin
      snapshot = world.reason
    rescue Onto::InconsistencyError
      snapshot = nil
    end
    consistent = individual_rows != ["INCONSISTENT"]
    if consistent != !!snapshot
      result << Difference.new("world consistent", consistent, !!snapshot)
    elsif consistent
      observed = {}
      HermitCases::IDS.product(HermitCases::TYPES).each do |id, type|
        observed["individual #{id} #{type}"] = snapshot.classify(id, type)
      end
      result.concat(differences(individual_answers(individual_rows), observed))
    end
    result
  end

  # TBox と ABox を別々に渡す。矛盾した ABox からスキーマ全体の空性を判定しない。
  def check(cases)
    Dir.mktmpdir("onto-fuzz-") do |dir|
      worlds = cases.map.with_index do |rows, i|
        world = HermitCases.build(rows)
        File.binwrite(File.join(dir, "schema-#{i}.ttl"), world.schema.to_turtle)
        file = File.join(dir, "world-#{i}.ttl")
        File.binwrite(file, world.to_turtle)
        File.binwrite("#{file}.exclusions", HermitCases::TYPES.join("\n"))
        world
      end
      HermitComparison.run_hermit(dir)
      worlds.map.with_index do |world, i|
        results = %w[schema world].map do |part|
          File.readlines(File.join(dir, "#{part}-#{i}.ttl.result"), chomp: true, encoding: "UTF-8")
        end
        compare(world, *results)
      end
    end
  end

  # 複数の反例をまとめて一つの JVM に渡す。問い合わせ・期待値・実測値をすべて固定する。
  def shrink(inputs, targets, &oracle)
    current = inputs.dup
    active = inputs.keys
    until active.empty?
      options = active.to_h { |id| [id, HermitCases.reductions(current.fetch(id))] }
      batch = options.values.flatten(1).uniq
      break if batch.empty?

      answers = batch.zip(oracle.call(batch)).to_h
      active = active.select do |id|
        smaller = options.fetch(id).find { |rows| answers.fetch(rows).include?(targets.fetch(id)) }
        current[id] = smaller if smaller
      end
    end
    current
  end

  def seed_list(starts, count)
    raise ArgumentError, "COUNT must be positive" unless count.positive?
    raise ArgumentError, "SEEDS must contain integers" if starts.empty?

    starts.split(",", -1).flat_map do |start|
      first = Integer(start, 10)
      (first...(first + count)).to_a
    end.uniq
  end

  def run(starts, count, shrink: false, file: nil)
    seeds = file ? ["replay"] : seed_list(starts, count)
    puts file ? "HermiT fuzz CASE=#{file}" : "HermiT fuzz SEEDS=#{starts} COUNT=#{count} cases=#{seeds.size}"
    cases = file ? [HermitCases.load_case(file)] : seeds.map { |seed| HermitCases::Generator.new(seed).generate }
    results = check(cases)
    totals = results.flatten.map(&:kind).tally
    puts "different_cases=#{results.count { |r| !r.empty? }} differences=#{totals}"
    inputs, targets = {}, {}
    results.each_with_index do |diffs, i|
      next if diffs.empty?

      target = diffs.min_by { |d| [d.kind == :missing ? 1 : 0, d.query.end_with?(" empty") ? 0 : 1] }
      seed = seeds.fetch(i)
      inputs[seed] = cases.fetch(i)
      targets[seed] = target
      label = file ? "CASE=#{file}" : "SEED=#{seed} COUNT=1"
      puts "#{label} #{target} (#{diffs.size} differences)"
      puts diffs if ENV["VERBOSE"] == "1"
    end
    if shrink && !inputs.empty?
      tmp = File.expand_path("../tmp", __dir__)
      FileUtils.mkdir_p(tmp)
      path = Dir.mktmpdir("hermit-", tmp)
      puts "Reduction directory: #{path}"
      shrink(inputs, targets, &method(:check)).each do |id, rows|
        File.write(File.join(path, "#{id}.json"), JSON.pretty_generate(rows))
        File.binwrite(File.join(path, "#{id}.ttl"), HermitCases.build(rows).to_turtle)
        puts "CASE=#{File.join(path, "#{id}.json")} reduced #{inputs.fetch(id).size} -> #{rows.size} #{rows.inspect}"
      end
    end
    results.all?(&:empty?)
  end
end

if $PROGRAM_NAME == __FILE__
  $stdout.sync = true
  exit HermitFuzz.run(ENV.fetch("SEEDS") { ENV.fetch("SEED", "0,1729") }, Integer(ENV.fetch("COUNT", 64)),
                      shrink: ENV["SHRINK"] == "1", file: ENV["CASE"])
end
