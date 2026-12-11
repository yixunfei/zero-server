package group.zn.zero.wizard;

import com.google.gson.GsonBuilder;

import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Scanner;

import static group.zn.zero.wizard.WizardModels.WizardRequest;

/** CLI entry point supporting interactive, JSON plan and local REST service modes. */
public final class WizardCli {
    private WizardCli() {
    }

    /** Runs the wizard command. */
    public static void main(final String[] args) throws Exception {
        Arguments options = Arguments.parse(args);
        Path root = Path.of(options.root()).toAbsolutePath().normalize();
        if (options.server()) {
            try (WizardService service = new WizardService(root)) {
                service.start(options.port());
                if (options.parentPid() > 0) {
                    monitorParentProcess(options.parentPid(), service);
                }
                System.out.println("zero-wizard-server=ready|address=http://127.0.0.1:" + options.port());
                Thread.currentThread().join();
            }
            return;
        }
        WizardRequest request;
        if (options.json().isBlank()) {
            request = interactive();
        } else {
            try {
                request = new GsonBuilder().create().fromJson(options.json(), WizardRequest.class);
            } catch (RuntimeException exception) {
                System.err.println("INVALID_JSON|request body is not a valid WizardRequest");
                System.exit(2);
                return;
            }
            List<String> errors = WizardRequestValidator.validate(request, root);
            if (!errors.isEmpty()) {
                System.err.println("INVALID_REQUEST|" + String.join("; ", errors));
                System.exit(2);
                return;
            }
        }
        WizardEngine engine = new WizardEngine(root);
        var plan = engine.plan(request);
        if (options.jsonOutput()) {
            System.out.println(new GsonBuilder().disableHtmlEscaping().setPrettyPrinting().create().toJson(plan));
        } else {
            printPlan(plan);
        }
        if (options.generate()) {
            if (!plan.generationAllowed()) { System.err.println("WIZARD-PLAN-BLOCKED|" + String.join(";", plan.gaps())); System.exit(3); }
            try (var tasks = new WizardTasks(root)) {
                var snapshot = tasks.start(plan);
                System.out.println("task=" + snapshot.id());
                var completed = tasks.await(snapshot.id());
                System.out.println("state=" + completed.state() + "|message=" + completed.message());
                if ("FAILED".equals(completed.state())) System.exit(1);
            }
        }
    }

    /** Stops a desktop-owned service when its Flutter parent process exits. */
    private static void monitorParentProcess(final long parentPid, final WizardService service) {
        Thread.startVirtualThread(() -> {
            while (ProcessHandle.of(parentPid).map(ProcessHandle::isAlive).orElse(false)) {
                try {
                    Thread.sleep(500L);
                } catch (InterruptedException exception) {
                    Thread.currentThread().interrupt();
                    return;
                }
            }
            service.close();
            System.exit(0);
        });
    }

    private static WizardRequest interactive() {
        Scanner scanner = new Scanner(System.in);
        System.out.println("zeroServer interactive wizard v1");
        String project = ask(scanner, "Project name", "my-zero-game");
        String packageName = ask(scanner, "Java package", "group.example." + project.replaceAll("[^A-Za-z0-9]", "").toLowerCase());
        String template = choose(scanner, "Business template", List.of("local", "room", "scene-sync", "frame-sync", "runtime"), "local");
        String transport = choose(scanner, "Transport", List.of("none", "tcp", "udp", "websocket", "kcp"), "none");
        String protocol = choose(scanner, "Application protocol", List.of("binary-dsl", "json", "protobuf"), "binary-dsl");
        String login = choose(scanner, "Login flow", List.of("local-demo", "token", "oauth", "anonymous"), "local-demo");
        String storage = choose(scanner, "Data store", List.of("none", "postgresql", "mongo", "redis"), "none");
        String cache = choose(scanner, "Cache", List.of("none", "local", "redis"), "none");
        String architecture = choose(scanner, "Architecture", List.of("single", "center-logic", "cluster", "kubernetes"), "single");
        String communicationGovernance = choose(scanner, "Communication governance", List.of("none", "basic", "rpc", "cluster"), "none");
        String configuration = choose(scanner, "Configuration", List.of("file", "env", "remote"), "file");
        String observability = choose(scanner, "Observability", List.of("basic", "production", "trace"), "basic");
        String gm = choose(scanner, "GM/admin", List.of("none", "rest", "rpc"), "none");
        String hotUpdate = choose(scanner, "Hot update", List.of("none", "config", "config-watch", "config-cluster", "activity", "code"), "none");
        return new WizardRequest(project, packageName, template, transport, protocol, login, storage, cache,
                architecture, communicationGovernance, configuration, observability, gm, hotUpdate,
                List.of(), "local", "target/" + project, true);
    }

    private static String ask(final Scanner scanner, final String label, final String fallback) {
        System.out.print(label + " [" + fallback + "]: "); String value = scanner.nextLine().trim(); return value.isBlank() ? fallback : value;
    }

    private static String choose(final Scanner scanner, final String label, final List<String> options, final String fallback) {
        System.out.println(label + " " + options); String value = ask(scanner, "choice", fallback); return options.contains(value) ? value : fallback;
    }

    private static void printPlan(final WizardModels.WizardPlan plan) {
        System.out.println("zero-wizard-plan=" + plan.status().name().toLowerCase());
        System.out.println("template=" + plan.template());
        System.out.println("modules=" + String.join(",", plan.modules()));
        System.out.println("dependencies=" + String.join(",", plan.dependencies()));
        System.out.println("externalServices=" + String.join(",", plan.externalServices()));
        plan.moduleDetails().forEach(module -> System.out.println("module=" + module.id()
                + "|selection=" + module.selection() + "|status=" + module.status().name().toLowerCase()));
        System.out.println("generationAllowed=" + plan.generationAllowed());
        plan.gaps().forEach(gap -> System.out.println("gap=" + gap));
        plan.warnings().forEach(warning -> System.out.println("warning=" + warning));
        System.out.println("command=" + plan.command());
    }

    private record Arguments(String root, int port, long parentPid, boolean server, boolean generate, boolean jsonOutput, String json) {
        private static Arguments parse(final String[] args) {
            String root = ".", json = ""; int port = 8765; long parentPid = 0;
            boolean server = false, generate = false, jsonOutput = false;
            for (int i = 0; i < args.length; i++) {
                switch (args[i]) {
                    case "--root" -> root = args[++i];
                    case "--port" -> port = Integer.parseInt(args[++i]);
                    case "--parent-pid" -> parentPid = Long.parseLong(args[++i]);
                    case "--server" -> server = true;
                    case "--generate" -> generate = true;
                    case "--json" -> json = args[++i];
                    case "--json-output" -> jsonOutput = true;
                    case "--help", "-h" -> { help(); System.exit(0); }
                    default -> throw new IllegalArgumentException("unknown argument: " + args[i]);
                }
            }
            return new Arguments(root, port, parentPid, server, generate, jsonOutput, json);
        }
        private static void help() {
            System.out.println("java -jar zero-wizard.jar [--server --port 8765] [--parent-pid <pid>] [--json '{...}'] [--generate] [--json-output]");
        }
    }
}
