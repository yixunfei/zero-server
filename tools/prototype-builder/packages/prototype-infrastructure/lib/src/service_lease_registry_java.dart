String serviceLeaseRegistryJava({required bool replicated}) => _registry
    .replaceAll('@REPLICA_FIELD@', replicated ? '\n    private final ServiceLeaseReplicaSlots replicas;' : '')
    .replaceAll('@REPLICA_CREATE@', replicated
        ? '\n        replicas = spec.replicated() ? new ServiceLeaseReplicaSlots(spec, epoch, this::change) : null;' : '')
    .replaceAll('@REPLICA_REGISTER@', replicated ? 'replicas == null ? register(body, now) : replicas.register(body, now)' : 'register(body, now)')
    .replaceAll('@REPLICA_RENEW@', replicated ? 'replicas == null ? renew(body, now) : replicas.renew(body, now)' : 'renew(body, now)')
    .replaceAll('@REPLICA_WITHDRAW@', replicated ? 'replicas == null ? withdraw(body, now) : replicas.withdraw(body, now)' : 'withdraw(body, now)')
    .replaceAll('@REPLICA_SNAPSHOT@', replicated ? _replicaSnapshot : '')
    .replaceAll('@REPLICA_EXPIRE@', replicated ? 'if (replicas != null) replicas.expire(now); else ' : '');

const _replicaSnapshot = r'''
        if (replicas != null) {
            var result = replicas.snapshot();
            cursor(result);
            return result;
        }''';

const _registry = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.discovery.InMemoryServiceDiscovery;
import group.zn.zero.discovery.ServiceInstance;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.http.HttpRequest;
import group.zn.zero.net.http.HttpRequestHandler;
import group.zn.zero.net.http.HttpResponse;
import group.zn.zero.net.netty.NettyHttpServer;
import group.zn.zero.rpc.RpcWorkScope;
import group.zn.zero.runtime.bootstrap.CloseSequence;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import group.zn.zero.security.SecurityMetadataVerifier;
import java.io.IOException;
import java.nio.file.Path;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.TimeUnit;

/** Explicit loopback control plane for one selected typed relationship. @author zn */
public final class ServiceLeaseRegistry implements AutoCloseable {
    private static final String HOST = "127.0.0.1";
    private final ServiceLeaseProtocol.Spec spec;
    private final Map<String, ServiceDirectProof> keys;
    private final String epoch = ServiceLeaseProtocol.identity();
    private final InMemoryServiceDiscovery directory;@REPLICA_FIELD@
    private final ZeroRuntimeExecutors execution;
    private final RpcWorkScope work;
    private final ServiceLeaseWatches watches;
    private final NettyHttpServer server;
    private final CloseSequence closing;
    private ScheduledFuture<?> expiry;
    private Slot slot;
    private String retired = "";
    private long retiredUntil;
    private long version;
    private boolean stopping;

    private record Slot(String incarnation, int port, String id, long expires, long sequence) { }

    private ServiceLeaseRegistry(final ServiceLeaseProtocol.Spec spec, final Map<String, ServiceDirectProof> keys) {
        this.spec = spec;
        this.keys = keys;
        directory = new InMemoryServiceDiscovery(spec.node());@REPLICA_CREATE@
        execution = ZeroRuntimeExecutors.remoteIo("lease-" + spec.node(), Duration.ofSeconds(3));
        work = new RpcWorkScope(execution.remoteIoExecutor(), 8);
        watches = new ServiceLeaseWatches(spec.watchCapacity());
        var options = ServerOptions.http(HOST, spec.port()).withIoThreads(1, 1)
                .withMaxFrameLength(ServiceLeaseProtocol.BODY_BYTES)
                .withHttpRequestTimeout(Duration.ofMillis(spec.timeoutMillis()));
        HttpRequestHandler.WithDisconnect handler = this::handle;
        server = new NettyHttpServer(options, handler, execution.remoteIoExecutor(), SecurityMetadataVerifier.failClosed(),
                null, Duration.ofSeconds(1), 16 + spec.watchCapacity(), 3000);
        closing = new CloseSequence(CloseSequence.once(this::drain), CloseSequence.once(work::stop), CloseSequence.once(server::stop),
                CloseSequence.once(directory::stop), CloseSequence.once(execution::close));
    }

    static ServiceLeaseRegistry open(final String node, final ServiceSettings settings) throws IOException {
        var spec = ServiceLeaseProtocol.SPECS.stream().filter(value -> value.node().equals(node)).findFirst()
                .orElseThrow(() -> new IllegalArgumentException("unknown lease directory"));
        return open(spec, settings);
    }

    static ServiceLeaseRegistry open(final ServiceLeaseProtocol.Spec spec, final ServiceSettings settings) throws IOException {
        var caller = ServiceDirectProof.load(settings, spec.serverKey(spec.caller()));
        var receiver = ServiceDirectProof.load(settings, spec.serverKey(spec.receiver()));
        if (caller.sameKey(receiver)) throw new IllegalArgumentException("directory roles require distinct signing keys");
        var keys = Map.of(spec.caller(), caller, spec.receiver(), receiver);
        var registry = new ServiceLeaseRegistry(spec, keys);
        try {
            registry.directory.start();
            registry.server.start();
            registry.expiry = registry.execution.scheduledExecutor("lease-expiry").scheduleWithFixedDelay(
                    registry::expireIfRunning, 100, 100, TimeUnit.MILLISECONDS);
            return registry;
        } catch (RuntimeException | Error failure) {
            try { registry.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    private CompletionStage<HttpResponse> handle(final HttpRequest request, final CompletionStage<Void> disconnected) {
        if (!"POST".equals(request.method()) || !ServiceLeaseProtocol.PATH.equals(request.uri())) return reject(404);
        String type = ServiceDirectProof.header(request.headers(), "content-type");
        byte[] payload = request.body();
        if (!"application/json".equals(type) || payload.length > ServiceLeaseProtocol.BODY_BYTES) return reject(400);
        String assertion = ServiceDirectProof.header(request.headers(), ServiceDirectProof.HEADER);
        if (assertion == null) return reject(401);
        try {
            var body = ServiceDirectProof.decode(payload);
            String role = ServiceJson.string(body, "role");
            String action = ServiceJson.string(body, "action");
            if (!spec.permits(role, action)) return reject(403);
            var route = spec.route(role, action);
            var proof = keys.get(role);
            var snapshot = ServiceDirectProof.snapshot(assertion);
            var message = ServiceDirectProof.message(snapshot, "", payload);
            long left = message.deadline().toEpochMilli() - System.currentTimeMillis();
            if (left <= 0 || left > spec.timeoutMillis()) return reject(408);
            return work.submit(() -> proof.verify(route, false, message, snapshot).thenApply(identity -> {
                if (identity == null || !role.equals(identity.subject())) return reject(403);
                if (!message.deadline().isAfter(Instant.now())) return reject(408);
                try {
                    if ("watch".equals(action)) {
                        return watch(body, message.deadline(), disconnected).thenApplyAsync(
                                result -> singleExchange(proof.response(route, role, message, result)), execution.remoteIoExecutor());
                    }
                    return CompletableFuture.completedStage(singleExchange(proof.response(route, role, message, apply(action, body))));
                } catch (IllegalArgumentException invalid) { return reject(400); }
            })).thenCompose(response -> response);
        } catch (IllegalArgumentException invalid) { return reject(400); }
    }

    private synchronized JsonObject apply(final String action, final JsonObject body) {
        if (stopping) return ServiceLeaseProtocol.result("closed");
        long now = System.nanoTime();
        expire(now);
        return switch (action) {
            case "lookup" -> {
                ServiceLeaseProtocol.fields(body, "role", "action");
                yield snapshot();
            }
            case "register" -> @REPLICA_REGISTER@;
            case "renew" -> @REPLICA_RENEW@;
            case "withdraw" -> @REPLICA_WITHDRAW@;
            default -> throw new IllegalArgumentException("unsupported lease operation");
        };
    }

    private synchronized CompletionStage<JsonObject> watch(final JsonObject body, final Instant deadline,
            final CompletionStage<Void> disconnected) {
        ServiceLeaseProtocol.fields(body, "role", "action", "epoch", "version", "waitMillis");
        String previous = ServiceJson.string(body, "epoch");
        long since = ServiceJson.longValue(body, "version", 0, Long.MAX_VALUE);
        if (previous.isEmpty() && since != 0) throw new IllegalArgumentException("initial watch requires version zero");
        if (!previous.isEmpty()) ServiceLeaseProtocol.token(body, "epoch");
        int duration = (int) ServiceJson.longValue(body, "waitMillis", 1, spec.maximumWatchMillis());
        if (stopping) return CompletableFuture.completedStage(ServiceLeaseProtocol.result("closed"));
        expire(System.nanoTime());
        if (!epoch.equals(previous) || since < version) return CompletableFuture.completedStage(snapshot());
        if (since > version) throw new IllegalArgumentException("future directory version");
        var unchanged = ServiceLeaseProtocol.result("unchanged");
        cursor(unchanged);
        long remaining = deadline.toEpochMilli() - System.currentTimeMillis() - 50;
        if (remaining <= 0) return CompletableFuture.completedStage(unchanged);
        return watches.await(execution.scheduledExecutor("lease-watch"), (int) Math.min(duration, remaining),
                unchanged, disconnected);
    }

    private JsonObject snapshot() {@REPLICA_SNAPSHOT@
        var endpoints = directory.lookup(spec.receiver());
        var result = ServiceLeaseProtocol.result(endpoints.isEmpty() ? "absent" : "ready");
        cursor(result);
        if (!endpoints.isEmpty()) {
            var endpoint = endpoints.getFirst();
            result.addProperty("incarnation", endpoint.instanceId());
            result.addProperty("port", Integer.toString(endpoint.port()));
        }
        return result;
    }

    private void cursor(final JsonObject result) {
        result.addProperty("epoch", epoch);
        result.addProperty("version", Long.toString(version));
    }

    private JsonObject register(final JsonObject body, final long now) {
        ServiceLeaseProtocol.fields(body, "role", "action", "process", "incarnation", "port");
        if (!spec.process().equals(ServiceJson.string(body, "process"))) throw new IllegalArgumentException("invalid process");
        String incarnation = ServiceLeaseProtocol.token(body, "incarnation");
        int port = (int) ServiceJson.longValue(body, "port", 1, 65535);
        if (port == spec.port()) throw new IllegalArgumentException("directory port is not a receiver");
        if (slot != null) {
            return slot.incarnation().equals(incarnation) && slot.port() == port
                    ? lease() : ServiceLeaseProtocol.result("occupied");
        }
        if (incarnation.equals(retired) && retiredUntil - now > 0) return ServiceLeaseProtocol.result("stale");
        directory.register(new ServiceInstance(spec.receiver(), incarnation, HOST, port, true, Map.of("epoch", epoch)));
        slot = new Slot(incarnation, port, ServiceLeaseProtocol.identity(), deadline(now), 0);
        change();
        return lease();
    }

    private JsonObject renew(final JsonObject body, final long now) {
        ServiceLeaseProtocol.fields(body, "role", "action", "epoch", "incarnation", "lease", "sequence");
        if (!matches(body)) return ServiceLeaseProtocol.result("stale");
        long sequence = ServiceJson.longValue(body, "sequence", 1, Long.MAX_VALUE);
        if (sequence == slot.sequence()) return lease();
        if (sequence - 1 != slot.sequence()) return ServiceLeaseProtocol.result("stale");
        slot = new Slot(slot.incarnation(), slot.port(), slot.id(), deadline(now), sequence);
        return lease();
    }

    private JsonObject withdraw(final JsonObject body, final long now) {
        ServiceLeaseProtocol.fields(body, "role", "action", "epoch", "incarnation", "lease");
        if (!matches(body)) return ServiceLeaseProtocol.result("stale");
        remove(now);
        return ServiceLeaseProtocol.result("withdrawn");
    }

    private boolean matches(final JsonObject body) {
        String currentEpoch = ServiceLeaseProtocol.token(body, "epoch");
        String incarnation = ServiceLeaseProtocol.token(body, "incarnation");
        String lease = ServiceLeaseProtocol.token(body, "lease");
        return slot != null && epoch.equals(currentEpoch) && slot.incarnation().equals(incarnation) && slot.id().equals(lease);
    }

    private JsonObject lease() {
        var result = ServiceLeaseProtocol.result("leased");
        result.addProperty("epoch", epoch);
        result.addProperty("lease", slot.id());
        result.addProperty("sequence", Long.toString(slot.sequence()));
        return result;
    }

    private long deadline(final long now) { return now + TimeUnit.MILLISECONDS.toNanos(spec.leaseMillis()); }
    private synchronized void expireIfRunning() { if (!stopping) expire(System.nanoTime()); }
    private void expire(final long now) { @REPLICA_EXPIRE@if (slot != null && slot.expires() - now <= 0) remove(now); }
    private void remove(final long now) {
        directory.unregister(spec.receiver(), slot.incarnation());
        retired = slot.incarnation();
        retiredUntil = now + TimeUnit.MILLISECONDS.toNanos(spec.timeoutMillis());
        slot = null;
        change();
    }

    private void change() {
        version++;
        if (spec.watchCapacity() > 0) watches.finishAll(snapshot());
    }

    private static CompletionStage<HttpResponse> reject(final int status) {
        return CompletableFuture.completedStage(new HttpResponse(status, Map.of("Connection", "close"), new byte[0]));
    }

    private static HttpResponse singleExchange(final HttpResponse response) {
        var headers = new LinkedHashMap<>(response.headers());
        headers.put("Connection", "close");
        return new HttpResponse(response.status(), headers, response.body());
    }

    private void drain() {
        if (spec.watchCapacity() == 0) return;
        try {
            server.drainRequests().toCompletableFuture().get(3, TimeUnit.SECONDS);
        } catch (InterruptedException interrupted) {
            Thread.currentThread().interrupt();
            throw new IllegalStateException("directory drain interrupted", interrupted);
        } catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException failure) {
            throw new IllegalStateException("directory did not drain", failure);
        }
    }

    @Override public void close() {
        synchronized (this) {
            stopping = true;
            if (expiry != null) expiry.cancel(false);
            watches.finishAll(ServiceLeaseProtocol.result("closed"));
        }
        closing.close();
    }

    public static void main(final String[] args) throws IOException {
        if (args.length != 2) throw new IllegalArgumentException("lease directory requires node ID and external settings file");
        try (var registry = open(args[0], ServiceSettings.load(Path.of(args[1])))) {
            System.out.println("LEASE_REGISTRY_READY " + registry.spec.node() + " " + registry.server.boundPort());
            System.out.flush();
            System.in.read();
        }
    }
}
''';
