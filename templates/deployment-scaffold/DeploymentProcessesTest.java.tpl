package __PACKAGE__;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.assertThrows;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.Timeout;
import org.junit.jupiter.api.io.TempDir;

/** 真正独立 JVM 的进程角色契约；仅使用 loopback，不连接 Kafka/Nacos。 @author zn */
@Timeout(45)
class DeploymentProcessesTest {
    /** 每次验证独占目录，防止旧 readiness 文件产生假成功。 */
    @TempDir Path directory;

    @Test void rolesCommunicateAndDrainAcrossSeparateJvms() throws Exception {
        Path topologyFile = Path.of("config/topology.properties").toAbsolutePath();
        var topology = DeploymentTopology.load(topologyFile);
        String secret = UUID.randomUUID().toString() + UUID.randomUUID();
        var processes = new ArrayList<Process>();
        try {
            Process center = start(topologyFile, "center", secret); processes.add(center);
            long end = System.nanoTime() + TimeUnit.SECONDS.toNanos(10);
            while (!Files.exists(directory.resolve("center.port"))) {
                assertTrue(center.isAlive(), () -> log("center"));
                assertTrue(System.nanoTime() < end, "center startup timeout");
                Thread.sleep(20);
            }
            for (String id : topology.roles().keySet().stream().sorted().toList()) {
                if (topology.requireRole(id) == DeploymentTopology.Role.LOGIC) processes.add(start(topologyFile, id, secret));
            }
            for (Process process : processes) {
                assertTrue(process.waitFor(25, TimeUnit.SECONDS), "role process timeout");
                assertEquals(0, process.exitValue(), () -> logs(topology));
            }
            var pids = new HashSet<Long>(); pids.add(center.pid());
            for (String id : topology.roles().keySet()) {
                assertTrue(Files.exists(directory.resolve(id + ".closed")), id);
                if (topology.requireRole(id) == DeploymentTopology.Role.LOGIC) {
                    String[] result = Files.readString(directory.resolve(id + ".result")).split(":");
                    assertEquals(center.pid(), Long.parseLong(result[1]));
                    assertTrue(pids.add(Long.parseLong(result[0])), "roles must run in separate JVMs");
                }
            }
            assertEquals(topology.roles().size(), pids.size());
        } finally {
            for (Process process : processes) {
                if (process.isAlive()) { process.destroyForcibly(); assertTrue(process.waitFor(5, TimeUnit.SECONDS)); }
            }
        }
    }

    @Test void missingAdapterAndInvalidTopologyFailBeforeStarting() {
        assertThrows(IllegalArgumentException.class, () -> DeploymentRoleMain.main(new String[0]));
        assertThrows(IllegalArgumentException.class, () -> new DeploymentTopology(
                Map.of("logic", DeploymentTopology.Role.LOGIC), Duration.ofSeconds(1)));
        assertThrows(IllegalArgumentException.class, () -> DeploymentTopology.load(Path.of("config/topology.properties")).requireRole("unknown"));
    }

    private Process start(final Path topology, final String role, final String secret) throws Exception {
        String java = Path.of(System.getProperty("java.home"), "bin", System.getProperty("os.name").startsWith("Windows") ? "java.exe" : "java").toString();
        String classpath = System.getProperty("surefire.test.class.path", System.getProperty("java.class.path"));
        var builder = new ProcessBuilder(java, "-cp", classpath, DeploymentRoleMain.class.getName(),
                topology.toString(), role, LocalProcessAdapter.class.getName());
        builder.environment().put("ZERO_ROLE_VERIFY_DIR", directory.toString());
        builder.environment().put("ZERO_ROLE_VERIFY_SECRET", secret);
        builder.redirectErrorStream(true).redirectOutput(directory.resolve(role + ".log").toFile());
        return builder.start();
    }

    private String log(final String role) {
        try { return Files.readString(directory.resolve(role + ".log")); }
        catch (java.io.IOException failure) { return "cannot read role log: " + failure; }
    }

    private String logs(final DeploymentTopology topology) {
        return topology.roles().keySet().stream().sorted().map(this::log).collect(java.util.stream.Collectors.joining("\n"));
    }
}
