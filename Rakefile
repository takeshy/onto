# frozen_string_literal: true

require "bundler/gem_tasks"
require "rake/testtask"

Rake::TestTask.new(:test) do |t|
  t.libs << "test"
  t.pattern = "test/**/*_test.rb"
  t.warning = true
end

desc "Benchmark fixed-point inference and projection"
task :benchmark do
  ruby "-Ilib", "benchmark/reason.rb"
end

desc "Compare small cafe worlds with HermiT (requires JDK 17 and Maven)"
task :hermit do
  ruby "-Ilib", "script/check_hermit.rb"
end

task default: :test
