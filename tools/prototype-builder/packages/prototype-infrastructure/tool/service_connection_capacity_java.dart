/// Finite client fixture, not generated framework code or a performance test.
const connectionCapacityClientJava = r'''package game.capabilities;

import com.google.gson.JsonObject;
import group.zn.zero.prototype.ServiceSettings;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Base64;
import java.util.HashMap;
import java.util.List;
import java.util.Set;
import java.util.concurrent.TimeUnit;

/** Observes the selected 128-connection bound using only authenticated reads. */
public final class ConnectionCapacityClient {
    private static final int CAPACITY = 128;
    private final List<CapabilityWire> held = new ArrayList<>(CAPACITY);
    private final long started = System.nanoTime();
    private int connects;
    private int reads;
    private String stage = "configuration";

    private ConnectionCapacityClient() { }

    public static void main(final String[] args) {
        var client = new ConnectionCapacityClient();
        try {
            require(args.length == 4, "four-arguments-required");
            client.run(Integer.parseInt(args[0]), Path.of(args[1]), Path.of(args[2]), args[3]);
            System.out.println("CONNECTION_CAPACITY_OK 128");
        } catch (Throwable failure) {
            // Neither exception messages nor stack traces may expose token/config input.
            System.err.println("CAPACITY_FAILED " + client.stage + " " + failure.getClass().getSimpleName());
            System.exit(2);
        }
    }

    private void run(final int port, final Path tokens, final Path config, final String service) throws Exception {
        var settings = ServiceSettings.load(config);
        require(settings.number(service + ".runtime.network.maxConnections") == CAPACITY, "effective-capacity");
        require(settings.number(service + ".runtime.network.idleTimeoutMillis") == 60000, "idle-precondition");
        String token = token(tokens);
        System.out.println("CHECK_OK effective-settings-128");
        Throwable primary = null;
        try {
            stage = "authenticate-128";
            for (int index = 0; index < CAPACITY; index++) {
                CapabilityWire wire = connect(port, token);
                held.add(wire);
                snapshot(wire);
            }
            System.out.println("CHECK_OK authenticated-connections-128");
            stage = "reject-129";
            reject(port, token);
            System.out.println("CHECK_OK excess-peer-closed-without-payload-1");
            for (CapabilityWire wire : held) snapshot(wire);
            System.out.println("CHECK_OK original-connections-remain-128");
            stage = "release-one-await-peer-eof";
            // Half-close then observe peer EOF. This does NOT prove the server closeFuture callback completed.
            held.get(0).releaseAndAwaitPeerClose();
            held.remove(0);
            deadline();
            System.out.println("CHECK_OK released-one-peer-eof");
            for (CapabilityWire wire : held) snapshot(wire);
            System.out.println("CHECK_OK remaining-connections-live-127");
            stage = "single-replacement";
            CapabilityWire replacement = connect(port, token);
            held.add(replacement);
            snapshot(replacement);
            System.out.println("CHECK_OK single-replacement-authenticated");
            stage = "recheck-capacity";
            reject(port, token);
            System.out.println("CHECK_OK excess-peer-closed-without-payload-2");
            for (CapabilityWire wire : held) snapshot(wire);
            require(connects == 131 && reads == 512 && held.size() == CAPACITY, "finite-counts");
            deadline();
            System.out.println("CHECK_OK restored-connections-live-128");
            System.out.println("CAPACITY_COUNTS connects=131 snapshots=512 maxSimultaneous=129");
        } catch (Throwable failure) {
            primary = failure;
            throw failure;
        } finally {
            Exception cleanup = null;
            int cleanupFailures = 0;
            for (CapabilityWire wire : held) {
                try { wire.close(); }
                catch (Exception failure) {
                    cleanupFailures++;
                    if (cleanup == null) cleanup = failure; else cleanup.addSuppressed(failure);
                }
            }
            held.clear();
            System.out.println("CAPACITY_CLIENT_CLEANUP failures=" + cleanupFailures);
            if (cleanup != null) {
                if (primary != null) primary.addSuppressed(cleanup); else throw cleanup;
            }
        }
    }

    private CapabilityWire connect(final int port, final String token) throws Exception {
        deadline();
        require(++connects <= 131, "connect-attempt-budget");
        return new CapabilityWire(port, token);
    }

    private void reject(final int port, final String token) throws Exception {
        // A failed TCP connect or read timeout is a failure, not successful admission rejection.
        try (CapabilityWire probe = connect(port, token)) { probe.closedWithoutPayload(); }
        deadline();
    }

    private void snapshot(final CapabilityWire wire) throws Exception {
        deadline();
        require(++reads <= 512, "read-operation-budget");
        var request = new JsonObject(); request.addProperty("operation", "snapshot");
        var response = wire.call(request);
        require(response.keySet().equals(Set.of("ok", "result"))
            && response.get("ok").isJsonPrimitive() && response.getAsJsonPrimitive("ok").isBoolean()
            && response.get("ok").getAsBoolean(), "authenticated-snapshot");
        var result = response.getAsJsonObject("result");
        require(result.keySet().equals(Set.of("version", "payloadBase64"))
            && result.get("version").isJsonPrimitive() && result.getAsJsonPrimitive("version").isString()
            && result.get("version").getAsString().equals("0")
            && result.get("payloadBase64").isJsonPrimitive() && result.getAsJsonPrimitive("payloadBase64").isString(),
            "read-only-initial-snapshot");
        require(Base64.getDecoder().decode(result.get("payloadBase64").getAsString()).length <= 16384, "snapshot-bound");
        deadline();
    }

    private void deadline() {
        // Checks success elapsed time. Blocking writes are bounded externally by the existing 60s owned Job.
        require(System.nanoTime() - started < TimeUnit.SECONDS.toNanos(30), "success-phase-time-bound");
    }

    private static String token(final Path file) throws Exception {
        byte[] bytes;
        try (var input = Files.newInputStream(file)) { bytes = input.readNBytes(4097); }
        require(bytes.length <= 4096, "material-byte-budget");
        String text = StandardCharsets.UTF_8.newDecoder().decode(java.nio.ByteBuffer.wrap(bytes)).toString();
        var values = new HashMap<String, String>();
        for (String line : text.strip().split("\\R")) {
            String[] parts = line.split("\\t", -1);
            require(parts.length == 2 && parts[1].matches("[A-Za-z0-9_-]{43}"), "material-shape");
            require(Base64.getUrlDecoder().decode(parts[1]).length == 32
                && values.putIfAbsent(parts[0], parts[1]) == null, "material-shape");
        }
        require(values.keySet().equals(Set.of("alice", "bob", "operator", "invalid")), "material-subjects");
        return values.get("alice");
    }

    private static void require(final boolean condition, final String code) {
        if (!condition) throw new IllegalStateException(code);
    }
}
''';

/// A single method is inserted into a SHA-bound copy of the accepted test wire.
/// Its framing/authentication code remains byte-for-byte unchanged.
const connectionCapacityReleaseMethod = r'''
    /** Observe normal peer EOF before the one permitted replacement attempt. */
    public void releaseAndAwaitPeerClose() throws Exception {
        Throwable primary = null;
        try {
            require(events.isEmpty(), "unexpected-queued-events-before-release");
            socket.shutdownOutput();
            require(input.read() == -1, "peer-eof-required-after-half-close");
        } catch (Throwable failure) {
            primary = failure;
            throw failure;
        } finally {
            try { socket.close(); }
            catch (Exception cleanup) {
                System.err.println("CAPACITY_RELEASE_CLEANUP_FAILED");
                if (primary != null) primary.addSuppressed(cleanup); else throw cleanup;
            }
        }
    }
''';
