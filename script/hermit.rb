# frozen_string_literal: true

require "tmpdir"

module HermitComparison
  module_function

  def run_hermit(dir)
    mvn = Gem.win_platform? ? "mvn.cmd" : "mvn"
    pom = File.expand_path("../test/hermit/pom.xml", __dir__)
    system({ "ONTO_HERMIT_DIR" => dir }, mvn, "-B", "-ntp", "-q", "-f", pom, "compile", "exec:java", exception: true)
  end

  # 未確定の所属を、推論済みの型を加えずに OWL として照合する。
  def verify_unknown(snapshot, obj, concept)
    id = obj.respond_to?(:id) ? obj.id : obj
    raise ArgumentError, "照合対象は :unknown の判定です" unless snapshot.classify(id, concept) == :unknown

    Dir.mktmpdir("onto-verify-") do |dir|
      file = File.join(dir, "check.ttl")
      prefix = snapshot.schema.prefix
      File.write(file, snapshot.to_turtle)
      File.write("#{file}.query", "#{prefix}#{id}\n#{prefix}#{concept}\n")
      run_hermit(dir)
      # 実行失敗や空の応答を「両方可能」と解釈しない。
      { "BOTH_POSSIBLE" => :both_possible, "ENTAILED" => :entailed, "REFUTED" => :refuted,
        "INCONSISTENT" => :inconsistent }.fetch(File.read("#{file}.result").strip)
    end
  end
end
