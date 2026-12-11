String serviceLeaseRegistryTestJava({required bool replicated}) => _tests
    .replaceAll('@REPLICA_TEST@', replicated ? _replicaTest : '')
    .replaceAll('@REPLICA_FIXTURE@', replicated ? _replicaFixture : '')
    .replaceAll('@REPLICA_ARGUMENT@', replicated ? ', members.isEmpty() ? "" : "member.key", members' : '');

const _replicaFixture = r'''
        return fixture(capacity, java.util.List.of());
    }

    private Fixture fixture(final int capacity, final java.util.List<String> members) throws Exception {''';

const _replicaTest = r'''
    @Test void signedReplicaSnapshotsRejectDuplicateMemberPortAndCrossMemberRenewal() throws Exception {
        var fixture = fixture(1, java.util.List.of("alpha", "beta"));
        try (var registry = ServiceLeaseRegistry.open(fixture.spec(), fixture.settings());
                var execution = ZeroRuntimeExecutors.remoteIo("lease-replica-test");
                var caller = client(fixture, CALLER, execution);
                var publisher = client(fixture, RECEIVER, execution)) {
            var initial = lookup(caller);
            String a = ServiceLeaseProtocol.identity();
            String b = ServiceLeaseProtocol.identity();
            int first = ServiceTestDirect.port();
            int second = ServiceTestDirect.port();
            while (second == first) second = ServiceTestDirect.port();
            var watch = caller.begin(watch(initial, 900), () -> Long.MAX_VALUE);
            var aLease = registerMember(publisher, "alpha", a, first);
            var single = watch.completion().toCompletableFuture().join();
            assertEquals(1, single.getAsJsonArray("members").size());
            assertEquals("occupied", status(registerMember(publisher, "alpha", b, second)));
            assertEquals("occupied", status(registerMember(publisher, "beta", b, first)));
            var bLease = registerMember(publisher, "beta", b, second);
            assertEquals("leased", status(bLease));
            var both = lookup(caller);
            assertEquals(java.util.Set.of("alpha", "beta"), ServiceLeaseReplicaSelection.read(fixture.spec(), both).keySet());
            var renewal = renewal(aLease, a, 1);
            renewal.addProperty("member", "beta");
            assertEquals("stale", status(exchange(publisher, renewal)));
            renewal.addProperty("member", "alpha");
            assertEquals("leased", status(exchange(publisher, renewal)));
            assertEquals(both, lookup(caller));
        }
    }

    private static JsonObject registerMember(final ServiceLeaseProtocol.Client publisher, final String member,
            final String incarnation, final int port) {
        var body = ServiceLeaseProtocol.request(RECEIVER, "register");
        body.addProperty("process", PROCESS);
        body.addProperty("member", member);
        body.addProperty("incarnation", incarnation);
        body.addProperty("port", Integer.toString(port));
        return exchange(publisher, body);
    }

''';

const _tests = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.SecureRandom;
import java.util.Map;
import java.util.concurrent.CancellationException;
import java.util.concurrent.CompletionException;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Real signed requests against an independently bound directory fixture. @author zn */
class ServiceLeaseRegistryContractTest {
    @TempDir Path temporary;
    private static final String CALLER = "test.caller", RECEIVER = "test.receiver", PROCESS = "test.process";

    @Test void watchCapacityDisconnectChangesAndEpochUseActualHttp() throws Exception {
        var fixture = fixture(1);
        try (var execution = ZeroRuntimeExecutors.remoteIo("lease-watch-test");
                var caller = client(fixture, CALLER, execution);
                var observer = client(fixture, CALLER, execution);
                var publisher = client(fixture, RECEIVER, execution)) {
            final JsonObject previous;
            try (var registry = ServiceLeaseRegistry.open(fixture.spec(), fixture.settings())) {
                var initial = exchange(caller, watch(null, 900));
                assertEquals("absent", status(initial));
                assertEquals(initial, lookup(observer));
                var held = caller.begin(watch(initial, 900), () -> Long.MAX_VALUE);
                Thread.sleep(100);
                assertEquals("busy", status(exchange(observer, watch(initial, 1))));
                assertEquals(initial, lookup(observer));
                held.cancel().run();
                var cancelled = assertThrows(CompletionException.class, () -> held.completion().toCompletableFuture().join());
                assertTrue(cancelled.getCause() instanceof CancellationException);
                var available = awaitCapacity(observer, initial);
                assertEquals("unchanged", status(available));
                assertEquals(initial.get("version"), available.get("version"));

                var change = caller.begin(watch(initial, 900), () -> Long.MAX_VALUE);
                String incarnation = ServiceLeaseProtocol.identity();
                int port = ServiceTestDirect.port();
                var lease = register(publisher, incarnation, port);
                previous = change.completion().toCompletableFuture().join();
                assertEquals("ready", status(previous));
                assertEquals(incarnation, ServiceJson.string(previous, "incarnation"));
                assertEquals(port, previous.get("port").getAsInt());
                assertEquals("leased", status(exchange(publisher, renewal(lease, incarnation, 1))));
                assertEquals("unchanged", status(exchange(observer, watch(previous, 50))));
                var future = watch(previous, 50);
                future.addProperty("version", "999");
                assertThrows(CompletionException.class, () -> exchange(observer, future));
                var denied = watch(previous, 50);
                denied.addProperty("role", RECEIVER);
                assertThrows(CompletionException.class, () -> exchange(publisher, denied));
                var closing = caller.begin(watch(previous, 900), () -> Long.MAX_VALUE);
                Thread.sleep(100);
                assertEquals("busy", status(exchange(observer, watch(previous, 1))));
                registry.close();
                assertEquals("closed", status(closing.completion().toCompletableFuture().join()));
            }
            try (var restarted = ServiceLeaseRegistry.open(fixture.spec(), fixture.settings())) {
                var fresh = exchange(observer, watch(previous, 900));
                assertEquals("absent", status(fresh));
                assertNotEquals(previous.get("epoch"), fresh.get("epoch"));
                assertEquals("0", ServiceJson.string(fresh, "version"));
            }
        }
    }

    @Test void duplicateRenewalDoesNotExtendLeaseAndExpiryChangesSnapshot() throws Exception {
        var fixture = fixture();
        try (var registry = ServiceLeaseRegistry.open(fixture.spec(), fixture.settings());
                var execution = ZeroRuntimeExecutors.remoteIo("lease-registry-test");
                var caller = client(fixture, CALLER, execution);
                var publisher = client(fixture, RECEIVER, execution)) {
            String incarnation = ServiceLeaseProtocol.identity();
            int port = ServiceTestDirect.port();
            assertEquals("absent", status(lookup(caller)));
            var registered = register(publisher, incarnation, port);
            assertEquals(registered, register(publisher, incarnation, port));
            var snapshot = lookup(caller);
            assertEquals("ready", status(snapshot));
            assertEquals(incarnation, ServiceJson.string(snapshot, "incarnation"));
            assertEquals(port, snapshot.get("port").getAsInt());
            var renew = renewal(registered, incarnation, 1);
            var renewed = exchange(publisher, renew);
            assertEquals(1, renewed.get("sequence").getAsInt());
            long expiresBy = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(fixture.spec().leaseMillis() + 120);
            Thread.sleep(1400);
            assertEquals(renewed, exchange(publisher, renew));
            TimeUnit.NANOSECONDS.sleep(Math.max(0, expiresBy - System.nanoTime()));
            var expired = lookup(caller);
            assertEquals("absent", status(expired));
            assertEquals(snapshot.get("version").getAsLong() + 1, expired.get("version").getAsLong());
            assertEquals("stale", status(exchange(publisher, renew)));
        }
    }

    @Test void roleScopeAndRegistryEpochRejectStaleOperations() throws Exception {
        var fixture = fixture();
        var duplicate = fixture.settings().text(fixture.spec().serverKey(CALLER));
        var shared = ServiceSettings.checked(Map.of(
                fixture.spec().serverKey(CALLER), duplicate, fixture.spec().serverKey(RECEIVER), duplicate));
        assertThrows(IllegalArgumentException.class, () -> ServiceLeaseRegistry.open(fixture.spec(), shared));
        var execution = ZeroRuntimeExecutors.remoteIo("lease-registry-epoch-test");
        try (execution; var caller = client(fixture, CALLER, execution);
                var publisher = client(fixture, RECEIVER, execution)) {
            String old = ServiceLeaseProtocol.identity();
            int port = ServiceTestDirect.port();
            final JsonObject original;
            try (var first = ServiceLeaseRegistry.open(fixture.spec(), fixture.settings())) {
                var unauthorized = ServiceLeaseProtocol.request(CALLER, "register");
                assertThrows(CompletionException.class, () -> exchange(caller, unauthorized));
                original = register(publisher, old, port);
                assertEquals("occupied", status(register(publisher, ServiceLeaseProtocol.identity(), port)));
            }
            try (var second = ServiceLeaseRegistry.open(fixture.spec(), fixture.settings())) {
                assertEquals("stale", status(exchange(publisher, renewal(original, old, 1))));
                var next = register(publisher, old, port);
                assertNotEquals(original.get("epoch"), next.get("epoch"));
                var withdraw = renewal(next, old, 1);
                withdraw.addProperty("action", "withdraw");
                withdraw.remove("sequence");
                assertEquals("withdrawn", status(exchange(publisher, withdraw)));
                assertEquals("absent", status(lookup(caller)));
            }
        }
    }

@REPLICA_TEST@    private Fixture fixture() throws Exception {
        return fixture(0);
    }

    private Fixture fixture(final int capacity) throws Exception {@REPLICA_FIXTURE@
        int port;
        try (var socket = new ServerSocket(0, 1, InetAddress.getByName("127.0.0.1"))) { port = socket.getLocalPort(); }
        var spec = new ServiceLeaseProtocol.Spec("test.directory", "test.link", CALLER, RECEIVER, PROCESS,
                port, 3600, 1200, 1100, capacity, 0@REPLICA_ARGUMENT@);
        return new Fixture(spec, ServiceSettings.checked(Map.of(
                spec.serverKey(CALLER), key("caller"),
                spec.serverKey(RECEIVER), key("receiver"))));
    }

    private record Fixture(ServiceLeaseProtocol.Spec spec, ServiceSettings settings) { }

    private String key(final String name) throws Exception {
        var bytes = new byte[32];
        new SecureRandom().nextBytes(bytes);
        return Files.write(temporary.resolve(name + ".key"), bytes).toString();
    }

    private static ServiceLeaseProtocol.Client client(final Fixture fixture, final String role,
            final ZeroRuntimeExecutors execution) throws Exception {
        return new ServiceLeaseProtocol.Client(fixture.spec(), role,
                ServiceDirectProof.load(fixture.settings(), fixture.spec().serverKey(role)), execution);
    }

    private static JsonObject exchange(final ServiceLeaseProtocol.Client client, final JsonObject body) {
        return client.exchange(body, () -> TimeUnit.SECONDS.toNanos(2)).toCompletableFuture().join();
    }

    private static String status(final JsonObject body) { return ServiceJson.string(body, "status"); }
    private static JsonObject lookup(final ServiceLeaseProtocol.Client caller) {
        return exchange(caller, ServiceLeaseProtocol.request(CALLER, "lookup"));
    }

    private static JsonObject awaitCapacity(final ServiceLeaseProtocol.Client observer, final JsonObject cursor)
            throws InterruptedException {
        for (int attempt = 0; attempt < 10; attempt++) {
            var reply = exchange(observer, watch(cursor, 1));
            if (!"busy".equals(status(reply))) return reply;
            Thread.sleep(10);
        }
        throw new AssertionError("cancelled connection retained its wait slot");
    }

    private static JsonObject watch(final JsonObject cursor, final int waitMillis) {
        var body = ServiceLeaseProtocol.request(CALLER, "watch");
        body.addProperty("epoch", cursor == null ? "" : ServiceJson.string(cursor, "epoch"));
        body.addProperty("version", cursor == null ? "0" : ServiceJson.string(cursor, "version"));
        body.addProperty("waitMillis", Integer.toString(waitMillis));
        return body;
    }

    private static JsonObject register(final ServiceLeaseProtocol.Client publisher, final String incarnation, final int port) {
        var body = ServiceLeaseProtocol.request(RECEIVER, "register");
        body.addProperty("process", PROCESS);
        body.addProperty("incarnation", incarnation);
        body.addProperty("port", Integer.toString(port));
        return exchange(publisher, body);
    }

    private static JsonObject renewal(final JsonObject lease, final String incarnation, final long sequence) {
        var body = ServiceLeaseProtocol.request(RECEIVER, "renew");
        body.addProperty("incarnation", incarnation);
        body.add("epoch", lease.get("epoch"));
        body.add("lease", lease.get("lease"));
        body.addProperty("sequence", Long.toString(sequence));
        return body;
    }
}
''';
