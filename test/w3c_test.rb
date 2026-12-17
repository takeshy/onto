# frozen_string_literal: true

require_relative "test_helper"
require "json"
require_relative "w3c/manifest"
require_relative "w3c/world_builder"

class W3CTest < Minitest::Test
  cases = JSON.parse(File.binread(W3C::FIXTURE))
  raise "Unexpected W3C case list" unless cases.keys == W3C::IDS

  W3C::IDS.each do |id|
    define_method("test_#{id}") do
      data = cases.fetch(id)
      world = W3C::WorldBuilder.new.build(data.fetch("premise"))
      expected = data.fetch("expected")
      case expected
      in "ConsistencyTest"
        snapshot = world.reason
        if id == "New-Feature-Keys-005"
          assert_equal %w[Kichwa-Tembo Peter], snapshot.property_value(:Peter, :hasName).sort
          next
        end
        assert snapshot.disjoint_from?(:witness, :Class_a)
        assert_equal :refuted, snapshot.classify(:witness, :Class_a)
        assert_empty Array(snapshot.property_value(:witness, :invR))
        # 同じスキーマで具体的な経路からも分類できることを別途確認する。
        rows = data.fetch("premise").reject { |row| row.first == "witness" }
        rows.concat([["sample", "notType", "a"], ["x", "rdf:type", "a"], ["y", "rdf:type", "a"],
                     ["x", "f", "y"], ["y", "f", "sample"]])
        probe = W3C::WorldBuilder.new.build(rows).reason
        assert probe.instance_of?(:sample, :Class_Satisfiable)
        assert_includes probe.explain(:sample, :Class_Satisfiable), ":invR"
      in "InconsistencyTest"
        error = assert_raises(Onto::InconsistencyError, id) { world.reason }
        refute_empty error.conflicts, id
        assert_equal error.message, error.conflicts.map(&:message).join("\n"), id
        error.conflicts.each do |conflict|
          assert_operator conflict.evidence.premises.size, :>=, 2, id
          assert_includes conflict.to_text, conflict.message, id
        end
      in Hash
        assert_non_entailment(world, expected.fetch("notEntailed"))
      in Array
        snapshot = world.reason
        refute_empty expected, id
        expected.each { |row| assert_entails(snapshot, *row) }
      end
    end
  end

  private

  def assert_non_entailment(world, query)
    if query in [left, "owl:sameAs", right]
      snapshot = world.reason
      refute snapshot.same_as?(left.to_sym, right.to_sym)
      refute snapshot.different?(left.to_sym, right.to_sym)
      return
    end

    if query in [property, "rdf:type", "owl:TransitiveProperty"]
      refute_includes transitivity_probe(world, property.to_sym), :probe_end
      return
    end

    query => [subject, "someValuesFrom", property, filler]
    id, prop = subject.to_sym, property.to_sym
    exists = Onto::Axioms::SomeValuesFrom.new(prop, W3C::WorldBuilder.concept_name(filler))
    snapshot = world.reason
    refute exists.satisfied?(snapshot, id)
    assert_empty exists.contradictions(snapshot, id)
    assert_empty Array(snapshot.property_value(id, prop))

    # 同じ前提で空の閉鎖も可能。辺を一つ加えれば必要な型が伝わり、存在が成立する。
    world[id].close_property!(prop)
    refute_empty exists.contradictions(world.reason, id)
    world[id].open_property!(prop)
    world.individual(:witness)
    world[id].public_send("#{prop}=", [:witness])
    assert exists.satisfied?(world.reason, id)
  end

  def transitivity_probe(world, prop)
    world.individual(:probe_start).public_send("#{prop}=", [:probe_middle])
    world.individual(:probe_middle).public_send("#{prop}=", [:probe_end])
    world.individual(:probe_end)
    targets = Array(world.reason.property_value(:probe_start, prop))
    assert_includes targets, :probe_middle
    targets
  end

  def assert_entails(snapshot, subject, predicate, object, count = nil, kind = nil, qualifier = nil)
    s, o = subject.to_sym, object.to_sym
    type = W3C::WorldBuilder.concept_name(o)
    case predicate
    when "rdf:type"
      if object == "owl:TransitiveProperty"
        assert_includes transitivity_probe(snapshot.schema.new_world, s), :probe_end
        return
      end

      assert snapshot.instance_of?(s, type), snapshot.explain_not(s, type)
      assert_equal :entailed, snapshot.classify(s, type)
    when "notType"
      # 補集合への所属には非所属の証明が必要。型が見つからないだけでは通さない。
      assert snapshot.disjoint_from?(s, type), "Missing exclusion of #{object} for #{subject}"
      assert_equal :refuted, snapshot.classify(s, type)
    when "owl:differentFrom"
      assert snapshot.different?(s, o), "Missing difference between #{subject} and #{object}"
    when "owl:sameAs"
      assert snapshot.same_as?(s, o), "Missing identity between #{subject} and #{object}"
    when "owl:minQualifiedCardinality"
      assert_equal "member", kind
      rule = Onto::Axioms::MinCardinality.new(o, count, is_a: W3C::WorldBuilder.concept_name(qualifier))
      assert rule.satisfied?(snapshot, s)
    when "owl:minCardinality", "owl:maxCardinality", "owl:cardinality"
      assert_equal "required", kind
      probe = snapshot.schema.new_world
      probe.individual(:probe, type: W3C::WorldBuilder.concept_name(s))
      constraint = { "owl:minCardinality" => Onto::Axioms::MinCardinality,
                     "owl:maxCardinality" => Onto::Axioms::MaxCardinality,
                     "owl:cardinality" => Onto::Axioms::ExactCardinality }.fetch(predicate)
      assert constraint.new(o, count).satisfied?(probe.reason, :probe)
    when "rdfs:subClassOf"
      # 和集合の枝からの含意や積集合から各項への含意も、新しい個体を使って検査する。
      probe = snapshot.schema.new_world
      probe.individual(:probe, type: W3C::WorldBuilder.concept_name(s))
      assert probe.reason.instance_of?(:probe, type), "Missing subclass entailment #{subject} -> #{object}"
    when "owl:equivalentProperty"
      assert_entails(snapshot, subject, "rdfs:subPropertyOf", object)
      assert_entails(snapshot, object, "rdfs:subPropertyOf", subject)
    when "rdfs:subPropertyOf"
      probe = snapshot.schema.new_world
      probe.individual(:source).public_send("#{s}=", [:target])
      probe.individual(:target)
      assert_includes Array(probe.reason.property_value(:source, o)), :target
    when "rdfs:domain", "rdfs:range"
      # 任意の新しい辺に対し、主語・目的語の該当側に上位型が付くか検査する。
      probe = snapshot.schema.new_world
      probe.individual(:source).public_send("#{s}=", [:target])
      probe.individual(:target)
      endpoint = predicate == "rdfs:domain" ? :source : :target
      assert probe.reason.instance_of?(endpoint, type), "Missing #{predicate} #{object} for #{subject}"
    when "p", "q", "p1", "p2", "hasAunt", "knows", "path", "hasHead"
      assert_includes Array(snapshot.property_value(s, predicate.to_sym)), o
    else
      flunk "Unsupported conclusion predicate #{predicate}"
    end
  end
end
