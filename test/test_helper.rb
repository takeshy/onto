# frozen_string_literal: true

require "minitest/autorun"
require "onto"
require_relative "../examples/cafe"

class CafeTest < Minitest::Test
  Cafe = CafeDemo::CafeOntology

  def setup
    @world = CafeDemo.new_world
  end
end
