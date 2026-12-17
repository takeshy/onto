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

desc "Compare types, object properties and consistency with HermiT (requires JDK 17 and Maven)"
task :hermit do
  ruby "-Ilib", "script/check_hermit.rb"
end

task default: :test
