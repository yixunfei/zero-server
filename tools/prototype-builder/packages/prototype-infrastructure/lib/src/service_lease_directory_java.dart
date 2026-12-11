String serviceLeaseDirectoryJava({required bool replicated}) => _directory
    .replaceAll('@MEMBER_FIELD@', replicated ? ', String member' : '')
    .replaceAll('@MEMBER_VALUE@', replicated ? ', spec.receiver().equals(id) ? spec.member(settings) : ""' : '')
    .replaceAll('@MEMBER_PROOF@', replicated ? _memberProof : '')
    .replaceAll('@REPLICA_SELECTOR@', replicated ? _selectorField : '')
    .replaceAll('@REPLICA_RESOLVE@', replicated ? _replicaResolve : '')
    .replaceAll('@WATCH_SPEC_PARAMETER@', replicated ? 'final ServiceLeaseProtocol.Spec spec, ' : '')
    .replaceAll('@WATCH_READER@', replicated
        ? 'reply -> readSnapshot(active.prepared().spec(), reply)' : 'ServiceLeaseDirectory::readSnapshot')
    .replaceAll('@WATCH_MEMBERS@', replicated ? _watchMembers : '');

const _memberProof = r'''
            if (!item.member().isEmpty()) body.addProperty("member", item.member());''';

const _selectorField = r'''
    private final ServiceLeaseReplicaSelection selection = new ServiceLeaseReplicaSelection();''';

const _replicaResolve = r'''
                    if (active.prepared().spec().replicated()) {
                        return selection.select(route, active.prepared().spec(), reply);
                    }''';

const _watchMembers = r'''
        if (spec.replicated()) {
            var byMember = ServiceLeaseReplicaSelection.read(spec, body);
            var members = spec.members().stream().filter(byMember::containsKey).map(member -> {
                var endpoint = byMember.get(member);
                return new ServiceLeaseAccess.MemberEndpoint(member,
                        new ServiceLeaseAccess.Endpoint(endpoint.incarnation(), endpoint.port()));
            }).toList();
            return new ServiceLeaseAccess.Snapshot(status, cursor, null, members);
        }
''';

const _directory = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.runtime.bootstrap.CloseSequence;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.io.IOException;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.ThreadLocalRandom;
import java.util.concurrent.TimeUnit;
import java.util.function.LongSupplier;

/** Clients for selected leased routes. Each publisher owns one heartbeat and one lease. @author zn */
final class ServiceLeaseDirectory implements AutoCloseable {
    record Prepared(ServiceLeaseProtocol.Spec spec, String role, ServiceProcesses.Startup startup, ServiceDirectProof proof@MEMBER_FIELD@) { }
    private record Active(Prepared prepared, ServiceLeaseProtocol.Client client, ZeroRuntimeExecutors execution) { }
    private record Lease(String epoch, String token, long sequence) { }

    private final Map<String, Active> clients = new LinkedHashMap<>();
    private final Map<String, Publisher> publishers = new LinkedHashMap<>();@REPLICA_SELECTOR@

    static boolean uses(final String link) {
        return ServiceLeaseProtocol.SPECS.stream().anyMatch(spec -> spec.link().equals(link));
    }

    static List<Prepared> prepare(final List<ServiceSpec> active, final ServiceSettings settings,
            final Map<String, ServiceProcesses.Startup> startups) throws IOException {
        var prepared = new ArrayList<Prepared>();
        for (var role : active) for (var spec : ServiceLeaseProtocol.SPECS) {
            String id = role.id();
            if (!spec.caller().equals(id) && !spec.receiver().equals(id)) continue;
            prepared.add(new Prepared(spec, id, startups.get(id), ServiceDirectProof.load(settings, spec.clientKey(id))@MEMBER_VALUE@));
        }
        return List.copyOf(prepared);
    }

    ServiceLeaseDirectory(final List<Prepared> prepared, final Map<String, ZeroRuntimeExecutors> executions) {
        try {
            for (var item : prepared) {
                var execution = executions.get(item.role());
                var client = new ServiceLeaseProtocol.Client(item.spec(), item.role(), item.proof(), execution);
                clients.put(item.role(), new Active(item, client, execution));
            }
        } catch (RuntimeException | Error failure) {
            try { close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    void publish(final ServiceDirectRuntime runtime) {
        for (var active : clients.values()) {
            var item = active.prepared();
            if (!item.spec().receiver().equals(item.role())) continue;
            int port = runtime.port(item.role(), "tcp");
            if (port < 1) throw new IllegalStateException("lease receiver must listen before registration");
            var publisher = new Publisher(active, port);
            synchronized (this) { publishers.put(item.role(), publisher); }
            publisher.begin();
        }
    }

    CompletionStage<ServiceDirectRuntime.Route> resolve(final ServiceDirectRuntime.Route route, final LongSupplier remaining) {
        var active = clients.get(route.source());
        return active.client().exchange(ServiceLeaseProtocol.request(route.source(), "lookup"), remaining)
                .thenApply(reply -> {
                    String status = ServiceJson.string(reply, "status");
                    if ("absent".equals(status)) throw ZeroException.of(RpcErrorCode.SERVICE_NOT_FOUND);
                    if (!"ready".equals(status)) throw ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE);@REPLICA_RESOLVE@
                    ServiceLeaseProtocol.fields(reply, "status", "epoch", "version", "incarnation", "port");
                    ServiceLeaseProtocol.token(reply, "epoch");
                    ServiceJson.longValue(reply, "version", 1, Long.MAX_VALUE);
                    return route.discovered((int) ServiceJson.longValue(reply, "port", 1, 65535),
                            ServiceLeaseProtocol.token(reply, "incarnation"));
                });
    }

    ServiceLeaseAccess access(final String role) {
        var active = clients.get(role);
        if (active == null) return null;
        var spec = active.prepared().spec();
        if (spec.caller().equals(role) && spec.watchCapacity() > 0) {
            return new ServiceLeaseAccess((since, wait) -> watch(active, since, wait), null);
        }
        if (spec.receiver().equals(role) && spec.minRefreshMillis() > 0) {
            return new ServiceLeaseAccess(null, () -> refresh(role));
        }
        return null;
    }

    private ServiceLeaseAccess.Watch watch(final Active active, final ServiceLeaseAccess.Cursor since, final int wait) {
        if (wait < 1 || wait > active.prepared().spec().maximumWatchMillis()) {
            throw new IllegalArgumentException("directory wait exceeds configured budget");
        }
        var body = ServiceLeaseProtocol.request(active.prepared().role(), "watch");
        body.addProperty("epoch", since == null ? "" : since.epoch());
        body.addProperty("version", since == null ? "0" : Long.toString(since.version()));
        body.addProperty("waitMillis", Integer.toString(wait));
        var exchange = active.client().begin(body, () -> Long.MAX_VALUE);
        return new ServiceLeaseAccess.Watch(exchange.completion().thenApply(@WATCH_READER@),
                exchange.cancel());
    }

    private static ServiceLeaseAccess.Snapshot readSnapshot(@WATCH_SPEC_PARAMETER@final JsonObject body) {
        var status = switch (ServiceJson.string(body, "status")) {
            case "ready" -> ServiceLeaseAccess.Status.READY;
            case "absent" -> ServiceLeaseAccess.Status.ABSENT;
            case "unchanged" -> ServiceLeaseAccess.Status.UNCHANGED;
            case "busy" -> ServiceLeaseAccess.Status.BUSY;
            case "closed" -> ServiceLeaseAccess.Status.CLOSED;
            default -> throw new IllegalArgumentException("unexpected directory watch result");
        };
        if (status == ServiceLeaseAccess.Status.BUSY || status == ServiceLeaseAccess.Status.CLOSED) {
            ServiceLeaseProtocol.fields(body, "status");
            return new ServiceLeaseAccess.Snapshot(status, null, null);
        }
        var cursor = new ServiceLeaseAccess.Cursor(ServiceLeaseProtocol.token(body, "epoch"),
                ServiceJson.longValue(body, "version", 0, Long.MAX_VALUE));
        if (status != ServiceLeaseAccess.Status.READY) {
            ServiceLeaseProtocol.fields(body, "status", "epoch", "version");
            return new ServiceLeaseAccess.Snapshot(status, cursor, null);
        }
        @WATCH_MEMBERS@ServiceLeaseProtocol.fields(body, "status", "epoch", "version", "incarnation", "port");
        var endpoint = new ServiceLeaseAccess.Endpoint(ServiceLeaseProtocol.token(body, "incarnation"),
                (int) ServiceJson.longValue(body, "port", 1, 65535));
        return new ServiceLeaseAccess.Snapshot(status, cursor, endpoint);
    }

    private CompletionStage<ServiceLeaseAccess.Refresh> refresh(final String role) {
        Publisher publisher;
        synchronized (this) { publisher = publishers.get(role); }
        return publisher == null ? CompletableFuture.completedStage(ServiceLeaseAccess.Refresh.CLOSED)
                : publisher.requestRefresh();
    }

    void withdraw() {
        List<Publisher> active;
        synchronized (this) {
            active = new ArrayList<>(publishers.values());
            publishers.clear();
        }
        var actions = active.reversed().stream().map(publisher -> CloseSequence.once(publisher::close))
                .toArray(CloseSequence.Action[]::new);
        new CloseSequence(actions).close();
    }

    @Override public void close() {
        var actions = new ArrayList<CloseSequence.Action>();
        actions.add(CloseSequence.once(this::withdraw));
        for (var active : new ArrayList<>(clients.values()).reversed()) actions.add(CloseSequence.once(active.client()::close));
        new CloseSequence(actions.toArray(CloseSequence.Action[]::new)).close();
    }

    private static final class Publisher implements AutoCloseable {
        private final Active active;
        private final int port;
        private Lease lease;
        private ScheduledFuture<?> pending;
        private CompletableFuture<ServiceLeaseAccess.Refresh> inFlight = CompletableFuture.completedFuture(null);
        private boolean stopped;
        private boolean ready;
        private int failures;
        private long scheduleGeneration;
        private long nextExplicit;
        private boolean explicitlyRefreshed;

        Publisher(final Active active, final int port) { this.active = active; this.port = port; }

        synchronized void begin() {
            lease = register().toCompletableFuture().join();
            ready = true;
            schedule();
        }

        private void schedule() {
            var spec = active.prepared().spec();
            int delay = Math.min(spec.leaseMillis() / 2, spec.heartbeatMillis() << failures);
            int jitter = ThreadLocalRandom.current().nextInt(delay / 10 + 1);
            long generation = ++scheduleGeneration;
            pending = active.execution().scheduledExecutor("lease-heartbeat").schedule(
                    () -> tick(generation), delay - jitter, TimeUnit.MILLISECONDS);
        }

        private synchronized void tick(final long generation) {
            if (!stopped && generation == scheduleGeneration) startRefresh();
        }

        private synchronized CompletionStage<ServiceLeaseAccess.Refresh> requestRefresh() {
            if (!ready || stopped) return CompletableFuture.completedStage(ServiceLeaseAccess.Refresh.CLOSED);
            if (!inFlight.isDone()) return inFlight.minimalCompletionStage();
            long now = System.nanoTime();
            if (explicitlyRefreshed && nextExplicit - now > 0) {
                return CompletableFuture.completedStage(ServiceLeaseAccess.Refresh.THROTTLED);
            }
            explicitlyRefreshed = true;
            nextExplicit = now + TimeUnit.MILLISECONDS.toNanos(active.prepared().spec().minRefreshMillis());
            scheduleGeneration++;
            pending.cancel(false);
            return startRefresh().minimalCompletionStage();
        }

        private CompletableFuture<ServiceLeaseAccess.Refresh> startRefresh() {
            var completed = new CompletableFuture<ServiceLeaseAccess.Refresh>();
            inFlight = completed;
            try {
                refreshLease().whenComplete((value, failure) -> complete(completed, value, failure));
            } catch (RuntimeException | Error failure) { complete(completed, null, failure); }
            return completed;
        }

        private void complete(final CompletableFuture<ServiceLeaseAccess.Refresh> completed,
                final Lease value, final Throwable failure) {
            Throwable result = failure;
            synchronized (this) {
                if (failure == null) {
                    lease = value;
                    failures = 0;
                } else failures = Math.min(2, failures + 1);
                try {
                    if (!stopped) schedule();
                } catch (RuntimeException | Error scheduleFailure) {
                    if (result != null) result.addSuppressed(scheduleFailure);
                    else result = scheduleFailure;
                }
            }
            if (result == null) completed.complete(ServiceLeaseAccess.Refresh.REFRESHED);
            else completed.completeExceptionally(result);
        }

        private CompletionStage<Lease> refreshLease() {
            var current = lease;
            if (current == null) return register();
            var request = leaseRequest("renew", current);
            request.addProperty("sequence", Long.toString(Math.incrementExact(current.sequence())));
            return send(request).thenCompose(reply -> "stale".equals(ServiceJson.string(reply, "status"))
                    ? register() : CompletableFuture.completedStage(readLease(reply)));
        }

        private CompletionStage<Lease> register() {
            var item = active.prepared();
            var body = ServiceLeaseProtocol.request(item.role(), "register");
            body.addProperty("process", item.startup().processId());@MEMBER_PROOF@
            body.addProperty("incarnation", item.startup().incarnationId());
            body.addProperty("port", Integer.toString(port));
            return send(body).thenApply(Publisher::readLease);
        }

        private static Lease readLease(final JsonObject body) {
            if (!"leased".equals(ServiceJson.string(body, "status"))) {
                throw ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE);
            }
            ServiceLeaseProtocol.fields(body, "status", "epoch", "lease", "sequence");
            return new Lease(ServiceLeaseProtocol.token(body, "epoch"), ServiceLeaseProtocol.token(body, "lease"),
                    ServiceJson.longValue(body, "sequence", 0, Long.MAX_VALUE));
        }

        private CompletionStage<JsonObject> send(final JsonObject request) {
            return active.client().exchange(request, () -> Long.MAX_VALUE);
        }

        private JsonObject leaseRequest(final String action, final Lease current) {
            var item = active.prepared();
            var body = ServiceLeaseProtocol.request(item.role(), action);
            body.addProperty("epoch", current.epoch());
            body.addProperty("lease", current.token());@MEMBER_PROOF@
            body.addProperty("incarnation", item.startup().incarnationId());
            return body;
        }

        @Override public void close() {
            CompletableFuture<ServiceLeaseAccess.Refresh> actual;
            synchronized (this) {
                if (stopped) return;
                stopped = true;
                if (pending != null) pending.cancel(false);
                actual = inFlight;
            }
            try {
                actual.handle((value, failure) -> null).get(
                        active.prepared().spec().timeoutMillis() * 2L + 250, TimeUnit.MILLISECONDS);
            } catch (InterruptedException interrupted) {
                Thread.currentThread().interrupt();
                throw new IllegalStateException("lease heartbeat drain interrupted", interrupted);
            } catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException failure) {
                throw new IllegalStateException("lease heartbeat did not drain", failure);
            }
            if (lease == null) return;
            var result = send(leaseRequest("withdraw", lease)).toCompletableFuture().join();
            if (!List.of("withdrawn", "stale").contains(ServiceJson.string(result, "status"))) {
                throw ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE);
            }
        }
    }
}
''';
