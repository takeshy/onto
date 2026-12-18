# frozen_string_literal: true

require "bundler/gem_tasks"
require "rake/testtask"

Rake::TestTask.new(:test) do |t|
  t.libs << "test"
  t.pattern = "test/**/*_test.rb"
  t.warning = true
end

desc "Run the selected W3C OWL 2 cases offline"
task :w3c do
  ruby "-Ilib", "test/w3c_test.rb", "--verbose"
end

desc "Benchmark fixed-point inference and projection"
task :benchmark do
  ruby "-Ilib", "benchmark/reason.rb"
end

desc "Compare types, property values and consistency with HermiT (requires JDK 17 and Maven)"
task :hermit do
  ruby "-Ilib", "test/hermit/verify_unknown.rb"
  ruby "-Ilib", "script/check_hermit.rb"
end

desc "Generate nested OWL expressions and compare schema and individual entailments with HermiT"
task :hermit_fuzz do
  ruby "-Ilib", "script/fuzz_hermit.rb"
end

task default: :test
