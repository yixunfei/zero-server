package group.zn.zero.codegen.scaffold;

import java.util.LinkedHashMap;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

/** Canonical option parsing shared by generation and catalog commands. */
final class ScaffoldArguments {
    private static final Set<String> FLAGS = Set.of("--help", "--force", "--listtemplates", "--plan", "--diff",
            "--apply", "--abort", "--rollback", "--migrate", "--listcomponents");
    private static final Set<String> OPERATIONS = Set.of(
            "--plan", "--diff", "--apply", "--abort", "--rollback", "--migrate");
    private static final Set<String> VALUES = Set.of("--projectname", "--packagename", "--outputdir",
            "--zeroversion", "--template", "--components", "--fromkeywords", "--templateroot",
            "--recommend", "--describetemplate", "--catalog", "--transport", "--protocol", "--login",
            "--governance", "--gm", "--hotupdate", "--configuration", "--observability", "--architecture");
    private static final Map<String, String> ALIASES = Map.of(
            "-h", "--help", "--list-templates", "--listtemplates",
            "--from-keywords", "--fromkeywords", "--recommendtemplate", "--recommend",
            "--recommend-template", "--recommend", "--describe-template", "--describetemplate");

    private ScaffoldArguments() { }

    static Map<String, String> parse(final String[] args) {
        Map<String, String> values = new LinkedHashMap<>();
        for (int index = 0; index < args.length; index++) {
            String input = args[index].toLowerCase(Locale.ROOT);
            String key = ALIASES.getOrDefault(input, input);
            if (!FLAGS.contains(key) && !VALUES.contains(key)) {
                throw new IllegalArgumentException("unknown argument: " + args[index]);
            }
            if (values.containsKey(key)) {
                throw new IllegalArgumentException("duplicate argument: " + args[index]);
            }
            String value = "true";
            if (VALUES.contains(key)) {
                if (index + 1 >= args.length || args[index + 1].startsWith("--") || args[index + 1].equals("-h")) {
                    throw new IllegalArgumentException("missing value for argument: " + args[index]);
                }
                value = args[++index];
            }
            values.put(key, value);
        }
        long commands = Set.of("--help", "--listtemplates", "--recommend", "--describetemplate", "--listcomponents").stream()
                .filter(values::containsKey).count();
        if (commands > 1) {
            throw new IllegalArgumentException("select only one catalog command");
        }
        long operations = OPERATIONS.stream().filter(values::containsKey).count();
        if (operations > 1) {
            throw new IllegalArgumentException("select only one scaffold operation: "
                    + OPERATIONS.stream().filter(values::containsKey).sorted().toList());
        }
        return Map.copyOf(values);
    }
}
