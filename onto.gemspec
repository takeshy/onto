# frozen_string_literal: true

require_relative "lib/onto/version"

Gem::Specification.new do |spec|
  spec.name = "onto"
  spec.version = Onto::VERSION
  spec.authors = ["Onto contributors"]
  spec.homepage = "https://github.com/takeshy/onto"
  spec.license = "Apache-2.0"
  spec.summary = "Infer Ruby object capabilities from ontology rules"
  spec.description = "Define concepts with Ruby modules, infer types in immutable snapshots, " \
                     "explain missing conditions and export OWL Turtle and Mermaid."
  spec.required_ruby_version = ">= 3.2"
  spec.files = Dir.chdir(__dir__) { Dir["lib/**/*.rb", "examples/**/*.rb", "README.md", "API.md", "LICENSE"].sort }
  spec.require_paths = ["lib"]
  spec.add_dependency "json", ">= 2.6", "< 4"
end
