import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Set;
import java.util.TreeSet;
import org.semanticweb.HermiT.ReasonerFactory;
import org.semanticweb.owlapi.apibinding.OWLManager;
import org.semanticweb.owlapi.io.FileDocumentSource;
import org.semanticweb.owlapi.formats.TurtleDocumentFormat;
import org.semanticweb.owlapi.model.IRI;
import org.semanticweb.owlapi.model.OWLClassExpression;
import org.semanticweb.owlapi.model.OWLDataFactory;
import org.semanticweb.owlapi.model.OWLOntologyLoaderConfiguration;
import org.semanticweb.owlapi.reasoner.OWLReasoner;
import org.semanticweb.owlapi.vocab.OWL2Datatype;

// One process, one independent ontology and reasoner per test case.
public final class HermitCheck {
    public static void main(String[] args) throws Exception {
        Path dir = Path.of(System.getenv("ONTO_HERMIT_DIR"));
        try (var paths = Files.list(dir)) {
            for (Path file : paths.filter(p -> p.toString().endsWith(".ttl")).sorted().toList()) {
                check(file);
            }
        }
    }

    private static void checkValues(Path file, OWLDataFactory factory, OWLReasoner reasoner,
                                    Set<String> rows) throws Exception {
        var queries = file.resolveSibling(file.getFileName() + ".values");
        if (!Files.exists(queries)) return;
        for (String line : Files.readAllLines(queries)) {
            String[] fields = line.split("\t", -1);
            String prefix = fields[0], subject = fields[1], name = fields[2], type = fields[3], value = fields[4];
            var singleton = factory.getOWLObjectOneOf(factory.getOWLNamedIndividual(IRI.create(prefix + subject)));
            var property = IRI.create(prefix + name);
            OWLClassExpression condition;
            if (type.equals("object")) {
                condition = factory.getOWLObjectHasValue(factory.getOWLObjectProperty(property),
                        factory.getOWLNamedIndividual(IRI.create(prefix + value)));
            } else {
                var datatype = switch (type) {
                    case "integer" -> OWL2Datatype.XSD_INTEGER;
                    case "boolean" -> OWL2Datatype.XSD_BOOLEAN;
                    case "string" -> OWL2Datatype.XSD_STRING;
                    default -> throw new IllegalArgumentException(type);
                };
                condition = factory.getOWLDataHasValue(factory.getOWLDataProperty(property),
                        factory.getOWLLiteral(value, datatype));
            }
            // Both hypotheses can be consistent under the open-world assumption.
            boolean possible = reasoner.isSatisfiable(factory.getOWLObjectIntersectionOf(singleton, condition));
            boolean optional = reasoner.isSatisfiable(factory.getOWLObjectIntersectionOf(
                    singleton, factory.getOWLObjectComplementOf(condition)));
            if (!possible && !optional) throw new IllegalStateException(line);
            String state = !possible ? "refuted" : !optional ? "entailed" : "unknown";
            rows.add("value " + subject + " " + name + " " + value + " " + state);
        }
    }

    private static void check(Path file) throws Exception {
        var manager = OWLManager.createOWLOntologyManager();
        var source = new FileDocumentSource(file.toFile(), new TurtleDocumentFormat());
        var ontology = manager.loadOntologyFromOntologyDocument(source, new OWLOntologyLoaderConfiguration());
        var reasoner = new ReasonerFactory().createReasoner(ontology);
        try {
            var rows = new TreeSet<String>();
            var queryFile = file.resolveSibling(file.getFileName() + ".query");
            if (!reasoner.isConsistent()) {
                rows.add("INCONSISTENT");
            } else if (Files.exists(queryFile)) {
                var query = Files.readAllLines(queryFile);
                if (query.size() != 2) throw new IllegalArgumentException("Expected individual and class IRIs");
                var factory = manager.getOWLDataFactory();
                var individual = factory.getOWLNamedIndividual(IRI.create(query.get(0)));
                var type = factory.getOWLClass(IRI.create(query.get(1)));
                if (!ontology.containsEntityInSignature(individual) || !ontology.containsEntityInSignature(type)) {
                    throw new IllegalArgumentException("Query absent from ontology");
                }
                var singleton = factory.getOWLObjectOneOf(individual);
                boolean member = reasoner.isSatisfiable(factory.getOWLObjectIntersectionOf(singleton, type));
                boolean nonmember = reasoner.isSatisfiable(factory.getOWLObjectIntersectionOf(
                        singleton, factory.getOWLObjectComplementOf(type)));
                if (!member && !nonmember) throw new IllegalStateException("Neither hypothesis possible");
                rows.add(!member ? "REFUTED" : !nonmember ? "ENTAILED" : "BOTH_POSSIBLE");
            } else if (file.getFileName().toString().startsWith("schema-")) {
                var factory = manager.getOWLDataFactory();
                var classes = ontology.getClassesInSignature();
                for (var child : classes) {
                    if (child.isBuiltIn()) continue;
                    String name = child.getIRI().getShortForm();
                    if (!reasoner.isSatisfiable(child)) rows.add(name + " empty");
                    for (var parent : classes) {
                        if (parent.isBuiltIn() || parent.equals(child)) continue;
                        String other = parent.getIRI().getShortForm();
                        if (name.compareTo(other) < 0 && !reasoner.isSatisfiable(
                                factory.getOWLObjectIntersectionOf(child, parent))) {
                            rows.add(name + " disjoint " + other);
                        }
                        if (!reasoner.isSatisfiable(factory.getOWLObjectIntersectionOf(
                                child, factory.getOWLObjectComplementOf(parent)))) {
                            rows.add(name + " sub " + parent.getIRI().getShortForm());
                        }
                    }
                }
            } else {
                var properties = ontology.getObjectPropertiesInSignature();
                var factory = manager.getOWLDataFactory();
                checkValues(file, factory, reasoner, rows);
                var individuals = ontology.getIndividualsInSignature();
                var exclusions = file.resolveSibling(file.getFileName() + ".exclusions");
                Set<String> checks = Files.exists(exclusions) ? Set.copyOf(Files.readAllLines(exclusions)) : Set.of();
                for (var individual : individuals) {
                    var singleton = factory.getOWLObjectOneOf(individual);
                    // Test whether {left} can contain an element outside {right}.
                    for (var alias : individuals) {
                        String left = individual.getIRI().getShortForm();
                        String right = alias.getIRI().getShortForm();
                        if (left.compareTo(right) < 0 && !reasoner.isSatisfiable(factory.getOWLObjectIntersectionOf(
                                singleton, factory.getOWLObjectComplementOf(factory.getOWLObjectOneOf(alias))))) {
                            rows.add(left + " sameAs " + right);
                        }
                    }
                    // A type is entailed iff the individual cannot belong to its complement.
                    for (var type : ontology.getClassesInSignature()) {
                        if (!type.isOWLThing() && !reasoner.isSatisfiable(factory.getOWLObjectIntersectionOf(
                                singleton, factory.getOWLObjectComplementOf(type)))) {
                            rows.add(individual.getIRI().getShortForm() + " " + type.getIRI().getShortForm());
                        }
                        // Non-membership needs its own test. Failure to prove membership is not sufficient.
                        if (checks.contains(type.getIRI().getShortForm())
                                && !reasoner.isSatisfiable(factory.getOWLObjectIntersectionOf(singleton, type))) {
                            rows.add(individual.getIRI().getShortForm() + " not " + type.getIRI().getShortForm());
                        }
                    }
                    for (var property : properties) {
                        // A missing edge alone does not entail a negative assertion.
                        if (file.getFileName().toString().startsWith("shifts-")) {
                            for (var target : individuals) {
                                var edge = factory.getOWLObjectHasValue(property, target);
                                if (!reasoner.isSatisfiable(factory.getOWLObjectIntersectionOf(singleton, edge))) {
                                    rows.add(individual.getIRI().getShortForm() + " not " + property.getIRI().getShortForm()
                                            + " " + target.getIRI().getShortForm());
                                }
                            }
                        }
                        // Enumeration may return only a representative of a sameAs class.
                        // Check each named edge by entailment for the subset/alias cases.
                        if (file.getFileName().toString().startsWith("subsets-")
                                || file.getFileName().toString().startsWith("offer-")) {
                            for (var target : individuals) {
                                var edge = factory.getOWLObjectHasValue(property, target);
                                if (!reasoner.isSatisfiable(factory.getOWLObjectIntersectionOf(
                                        singleton, factory.getOWLObjectComplementOf(edge)))) {
                                    rows.add(individual.getIRI().getShortForm() + " " + property.getIRI().getShortForm()
                                            + " " + target.getIRI().getShortForm());
                                }
                            }
                            continue;
                        }
                        for (var target : reasoner.getObjectPropertyValues(individual, property).getFlattened()) {
                            rows.add(individual.getIRI().getShortForm() + " " + property.getIRI().getShortForm()
                                    + " " + target.getIRI().getShortForm());
                        }
                    }
                }
            }
            Files.write(file.resolveSibling(file.getFileName() + ".result"), rows);
        } finally {
            reasoner.dispose();
        }
    }
}
