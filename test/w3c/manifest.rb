# frozen_string_literal: true

module W3C
  SOURCE = "https://www.w3.org/2009/11/owl-test/approved/semantics-direct.rdf"
  SHA256 = "f3590e0f99d9110b3bd33cc257c81ae03b68f7d1a0b63bc1c1b4f34ed54e5574"
  FIXTURE = File.expand_path("cases.json", __dir__)
  IDS = %w[
    chain2trans1
    Contradicting\ datatype\ Restrictions
    datatype-restriction-min-max-inconsistency
    DisjointClasses-001
    DisjointClasses-002
    DisjointClasses-003
    New-Feature-DisjointUnion-001
    New-Feature-Keys-001
    New-Feature-Keys-002
    New-Feature-Keys-003
    New-Feature-Keys-004
    New-Feature-Keys-005
    New-Feature-ObjectPropertyChain-001
    New-Feature-ObjectPropertyChain-BJP-003
    New-Feature-ObjectPropertyChain-BJP-004
    New-Feature-ObjectQCR-001
    New-Feature-ObjectQCR-002
    owl2-rl-rules-ifp-differentFrom
    rdfbased-sem-bool-complement-inst
    rdfbased-sem-bool-intersection-inst-comp
    rdfbased-sem-bool-intersection-inst-expr
    rdfbased-sem-bool-intersection-term
    rdfbased-sem-bool-union-inst-comp
    rdfbased-sem-bool-union-term
    rdfbased-sem-chain-def
    rdfbased-sem-char-functional-inst
    rdfbased-sem-char-symmetric-inst
    rdfbased-sem-char-transitive-inst
    rdfbased-sem-eqdis-different-sameas
    rdfbased-sem-eqdis-disclass-inst
    rdfbased-sem-eqdis-sameas-rflxv
    rdfbased-sem-eqdis-sameas-sym
    rdfbased-sem-eqdis-sameas-trans
    rdfbased-sem-inv-inst
    rdfbased-sem-key-def
    rdfbased-sem-ndis-alldifferent-fw
    rdfbased-sem-ndis-alldifferent-fw-distinctmembers
    rdfbased-sem-ndis-alldisjointclasses-fw
    rdfbased-sem-rdfs-domain-cond
    rdfbased-sem-rdfs-range-cond
    rdfbased-sem-rdfs-subclass-cond
    rdfbased-sem-rdfs-subclass-trans
    rdfbased-sem-rdfs-subprop-cond
    rdfbased-sem-rdfs-subprop-trans
    rdfbased-sem-rdfsext-domain-subprop
    rdfbased-sem-rdfsext-domain-superclass
    rdfbased-sem-rdfsext-range-subprop
    rdfbased-sem-rdfsext-range-superclass
    rdfbased-sem-restrict-allvalues-inst-obj
    rdfbased-sem-restrict-hasvalue-inst-obj
    rdfbased-sem-restrict-hasvalue-inst-subj
    rdfbased-sem-restrict-maxcard-inst-obj-one
    rdfbased-sem-restrict-maxcard-inst-obj-zero
    rdfbased-sem-restrict-maxqcr-inst-obj-one
    rdfbased-sem-restrict-maxqcr-inst-obj-zero
    rdfbased-sem-restrict-somevalues-inst-subj
    WebOnt-allValuesFrom-001
    WebOnt-allValuesFrom-002
    WebOnt-cardinality-001
    WebOnt-cardinality-002
    WebOnt-cardinality-003
    WebOnt-cardinality-004
    WebOnt-description-logic-024
    WebOnt-description-logic-025
    WebOnt-differentFrom-001
    WebOnt-disjointWith-001
    WebOnt-InverseFunctionalProperty-001
    WebOnt-maxCardinality-001
  ].freeze
end
