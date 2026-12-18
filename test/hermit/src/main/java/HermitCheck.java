import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Set;
import java.util.TreeSet;
import org.semanticweb.HermiT.ReasonerFactory;
import org.semanticweb.owlapi.apibinding.OWLManager;
import org.semanticweb.owlapi.io.FileDocumentSource;
import org.semanticweb.owlapi.formats.TurtleDocumentFormat;
import org.semanticweb.owlapi.model.OWLOntologyLoaderConfiguration;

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

    private static void check(Path file) throws Exception {
        var manager = OWLManager.createOWLOntologyManager();
        var source = new FileDocumentSource(file.toFile(), new TurtleDocumentFormat());
        var ontology = manager.loadOntologyFromOntologyDocument(source, new OWLOntologyLoaderConfiguration());
        var reasoner = new ReasonerFactory().createReasoner(ontology);
        try {
            var rows = new TreeSet<String>();
            if (!reasoner.isConsistent()) {
                rows.add("INCONSISTENT");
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
