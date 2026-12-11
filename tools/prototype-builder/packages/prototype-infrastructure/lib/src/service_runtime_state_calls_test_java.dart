import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'service_runtime_discovery_test_java.dart';

/// 仅既有非状态专项测试的业务工厂fixture；真实状态调用专项直接测试原组合对象。
const serviceTestBindingsJava = r'''package group.zn.zero.prototype;

import java.util.Set;
import java.util.function.Function;

/** 普通网络/生命周期测试仍执行原断言；为所选域显式注册测试Mutation，不在生产入口隐藏默认写入。 @author zn */
final class ServiceTestBindings {
    private ServiceTestBindings() { }
    private static Function<String, Function<ServiceResources, ServiceBusiness>> bind(
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories) {
        return id -> resources -> {
            for (var domain : resources.spec().stateDomains()) if (ServiceCallRuntime.links().stream()
                    .anyMatch(link -> domain.equals(link.stateDomainRef()) && id.equals(link.target()))) {
                resources.state(domain).bind(Set.of("fixture"), (intent, current) -> {
                    throw new AssertionError("ordinary component test must not invoke the state-call fixture");
                });
            }
            return factories.apply(id).apply(resources);
        };
    }
    static ServiceApplication open(final ServiceSettings settings) throws java.io.IOException {
        return open(settings, ignored -> DefaultServiceBusiness::new);
    }
    static ServiceApplication open(final ServiceSettings settings,
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories) throws java.io.IOException {
        return new ServiceApplication(settings, bind(factories));
    }
    static ServiceApplication open(final ServiceSettings settings,
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories,
            final Function<String, ServiceRules> rules) throws java.io.IOException {
        return new ServiceApplication(settings, bind(factories), rules);
    }
    static ServiceApplication forProcess(final String process, final ServiceSettings settings) throws java.io.IOException {
        return forProcess(process, settings, ignored -> DefaultServiceBusiness::new);
    }
    static ServiceApplication forProcess(final String process, final ServiceSettings settings,
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories) throws java.io.IOException {
        return ServiceApplication.forProcess(process, settings, bind(factories));
    }
    static ServiceApplication forProcess(final String process, final ServiceSettings settings,
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories,
            final Function<String, ServiceRules> rules) throws java.io.IOException {
        return ServiceApplication.forProcess(process, settings, bind(factories), rules);
    }
    static ServiceApplication forLocal(final ServiceSettings settings) throws java.io.IOException {
        return ServiceApplication.forLocal(settings);
    }
    static ServiceApplication forLocal(final ServiceSettings settings,
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories) throws java.io.IOException {
        return ServiceApplication.forLocal(settings, factories);
    }
    static ServiceApplication forLocal(final ServiceSettings settings,
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories,
            final Function<String, ServiceRules> rules) throws java.io.IOException {
        return ServiceApplication.forLocal(settings, factories, rules);
    }
}
''';

/// 每次测试的writer/read-only材料指向相同隔离表族；只授予新表的SELECT。
const serviceLinkedStateConfigurationJava = r'''
    void configureLinked(final Map<String, String> values) throws Exception {
        configure(values, ServiceApplication.SERVICES);
        var selected = ServiceSettings.checked(values);
        var writers = ServiceStateRuntime.prepare(ServiceApplication.SERVICES, selected);
        var queryKeys = new java.util.LinkedHashSet<String>();
        for (var link : ServiceCallRuntime.links()) {
            if (!link.remote() || link.stateDomainRef() == null) continue;
            String key = link.source() + ".stateQuery." + link.target() + ".credentialsFile";
            if (!queryKeys.add(key)) continue;
            var reader = ServiceStateRuntime.driver(selected.text(key));
            if (!reader.username().matches("[A-Za-z][A-Za-z0-9_]{0,62}")) throw new IllegalArgumentException("test reader requires a simple quoted role name");
            var writer = writers.get(link.target());
            if (writer == null || reader.username().equals(writer.driver().username())) throw new IllegalArgumentException("test query requires a separate SELECT-only identity");
            if (owned.size() >= 128) throw new IllegalStateException("state test material budget exceeded");
            Path file = Files.createTempFile(Path.of(selected.text(key)).toRealPath().getParent(), "zero-query-test-", ".properties");
            owned.add(file);
            var material = new Properties(); material.setProperty("jdbcUrl", reader.jdbcUrl());
            material.setProperty("username", reader.username()); material.setProperty("password", reader.password());
            material.setProperty("tablePrefix", writer.prefix());
            try (var output = Files.newOutputStream(file)) { material.store(output, "isolated SELECT-only state-call test material"); }
            values.put(key, file.toString());
            try (var pool = group.zn.zero.data.postgresql.PostgresqlPool.createBounded(writer.driver(), 1,
                    java.time.Duration.ofMillis(writer.timeoutMillis()))) {
                new group.zn.zero.ownership.postgresql.PostgresqlOwnershipDatabase(pool, writer.prefix(), writer.storageLimits());
                try (var connection = pool.getConnection(); var statement = connection.createStatement()) {
                    statement.execute("grant select on " + writer.prefix() + "_ownership_lease, " + writer.prefix() + "_ownership_route, "
                            + writer.prefix() + "_ownership_request to \"" + reader.username() + "\"");
                }
            }
        }
    }
''';

String serviceStateCallAssemblyTestJava(ServiceAssemblyPlan plan) {
  final remote =
      plan.calls.any((c) => c.transport == ServiceCallTransport.kafka);
  final queries = plan.calls.any((c) =>
      c.transport == ServiceCallTransport.kafka && c.stateDomainRef != null);
  return _test
      .replaceAll(
          '@REMOTE_CONFIG@',
          remote
              ? 'ServiceTestRemote.configure(values, ServiceApplication.SERVICES);'
              : '')
      .replaceAll('@DISCOVERY_TEST_CONFIGURATION@',
          discoveryTestSetup(plan.discoveryServices.isNotEmpty || plan.nacosDirectDirectories.isNotEmpty || plan.leaseDirectories.isNotEmpty))
      .replaceAll('@REMOTE_FIELDS@',
          remote ? '''private ServiceRemoteRuntime remote;''' : '')
      .replaceAll('@QUERY_FIELDS@',
          queries ? 'private ServiceStateQueries queries;' : '')
      .replaceAll(
          '@REMOTE_PREPARE@',
          remote
              ? 'var remotePrepared = ServiceRemoteRuntime.prepare(ServiceApplication.SERVICES, settings, startups);'
              : '')
      .replaceAll(
          '@QUERY_PREPARE@',
          queries
              ? 'var queryPrepared = ServiceStateQueries.prepare(ServiceApplication.SERVICES, settings);'
              : '')
      .replaceAll(
          '@REMOTE_OPEN@',
          remote
              ? '''remote = new ServiceRemoteRuntime(remotePrepared, executions, identities); calls.remote(remote);'''
              : '')
      .replaceAll(
          '@QUERY_OPEN@',
          queries
              ? 'queries = new ServiceStateQueries(queryPrepared); remote.queries(queries);'
              : '')
      .replaceAll('@REMOTE_BIND@', remote ? 'remote.bind(calls);' : '')
      .replaceAll(
          '@REMOTE_STOP@', remote ? 'if (remote != null) remote.stop();' : '')
      .replaceAll(
          '@REMOTE_DRAIN@',
          remote
              ? 'if (remote != null) remote.await(entry.getKey(), entry.getValue());'
              : '')
      .replaceAll(
          '@REMOTE_CLOSE@',
          remote
              ? 'if (remote != null) actions.add(CloseSequence.once(remote));'
              : '')
      .replaceAll(
          '@QUERY_CLOSE@',
          queries
              ? 'if (queries != null) actions.add(CloseSequence.once(queries));'
              : '');
}

const _test = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.ownership.OwnedStateService;
import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.runtime.bootstrap.CloseSequence;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 所选同进程/真实Kafka+PG组件链；同JVM测试不能替代独立进程验收，入口主体由测试显式提供。 @author zn */
class ServiceStateCallAssemblyTest {
    @TempDir Path temporary;
    private final ServiceTestState materials = new ServiceTestState();
    @org.junit.jupiter.api.AfterEach void releaseMaterials() throws Exception { materials.close(); }

    @Test void boundProtocolsPreserveOriginalIntentAndNeverRunAnArbitraryBusinessWrite() throws Exception {
        try (var runtime = new Components(configured())) {
            int index = 0;
            for (var link : ServiceCallRuntime.links()) if (link.stateDomainRef() != null) {
                String id = "bound-" + index++;
                var state = runtime.states.forService(link.target()).get(link.stateDomainRef());
                // 按当前持久版本提交；不同链路可引用同一域，不能各自把它重置为版本0。
                long version = runtime.versions.getOrDefault(link.stateDomainRef(), 0L);
                var body = request("commit", id, version, "input");
                if (link.operations().contains("commit")) {
                    var committed = runtime.call(link, "alice", body); success(committed, "COMMITTED", version + 1);
                    success(runtime.call(link, "alice", body), "REPLAYED", version + 1);
                    var changed = request("commit", id, version, "changed");
                    assertEquals(OwnershipErrorCode.REQUEST_CONFLICT.code(), runtime.call(link, "alice", changed).get("errorCode").getAsString());
                    assertEquals(OwnershipErrorCode.VERSION_CONFLICT.code(), runtime.call(link, "alice", request("commit", id + "-stale", version, "new")).get("errorCode").getAsString());
                } else {
                    var intent = ServiceStateProtocol.intent("alice", body);
                    assertTrue(state.execute(intent, context(), runtime.mutation).committed());
                }
                runtime.versions.put(link.stateDomainRef(), version + 1);
                if (link.operations().contains("receipt")) {
                    success(runtime.call(link, "alice", request("receipt", id, version, "input")), "REPLAYED", version + 1);
                    assertEquals(OwnershipErrorCode.REQUEST_CONFLICT.code(), runtime.call(link, "bob", request("receipt", id, version, "input")).get("errorCode").getAsString());
                    assertEquals("UNOBSERVED", runtime.call(link, "alice", request("receipt", id + "-absent", version, "none")).getAsJsonObject("result").get("status").getAsString());
                }
                assertThrows(RuntimeException.class, () -> runtime.call(link, "unknown", body));
                var invalid = request("unselected", id, version, "input");
                assertThrows(RuntimeException.class, () -> runtime.call(link, "alice", invalid));
                assertThrows(IllegalStateException.class, () -> state.bind(Set.of("replace"), runtime.mutation));
            }
            assertEquals(0, runtime.arbitraryWrites.get());
        }
    }

    @Test void missingBindingFailsRootStartupAndDoesNotPublishAnOwner() throws Exception {
        var link = ServiceCallRuntime.links().stream().filter(value -> value.stateDomainRef() != null).findFirst().orElseThrow();
        var settings = configured();
        var factories = new AtomicInteger();
        assertThrows(IllegalStateException.class, () -> ServiceApplication.forProcess(ServiceTestState.processFor(link.target()), settings,
                id -> resources -> { factories.incrementAndGet(); return new DefaultServiceBusiness(resources); }));
        assertTrue(factories.get() > 0);
        var config = ServiceStateRuntime.prepare(ServiceApplication.SERVICES, settings).get(link.target());
        var domain = ServiceStateRuntime.DOMAINS.stream().filter(value -> value.id().equals(link.stateDomainRef())).findFirst().orElseThrow();
        try (var pool = group.zn.zero.data.postgresql.PostgresqlPool.createBounded(config.driver(), 1, Duration.ofMillis(config.timeoutMillis()))) {
            var db = group.zn.zero.ownership.postgresql.PostgresqlOwnershipDatabase.existingSchema(pool, config.prefix());
            var router = new group.zn.zero.ownership.postgresql.PostgresqlOwnershipRouter(db);
            assertTrue(router.resolve(new group.zn.zero.ownership.OwnershipResource("service-state", domain.id(), domain.generation())).isEmpty());
        }
    }

    @Test void defaultEntryProvidesReplaceableReferenceBindings() throws Exception {
        var settings = configured();
        var roots = new ArrayList<ServiceApplication>();
        try {
            for (String process : ServiceProcesses.ASSIGNMENTS.keySet()) roots.add(ServiceApplication.forProcess(process, settings));
            assertEquals(ServiceProcesses.ASSIGNMENTS.size(), roots.size());
        } finally {
            new CloseSequence(roots.reversed().stream().map(CloseSequence::once).toArray(CloseSequence.Action[]::new)).close();
        }
    }

    private ServiceSettings configured() throws Exception {
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        @REMOTE_CONFIG@@DISCOVERY_TEST_CONFIGURATION@
        byte[] token = new byte[32]; new java.security.SecureRandom().nextBytes(token);
        String hash = java.util.HexFormat.of().formatHex(java.security.MessageDigest.getInstance("SHA-256").digest(token));
        new java.security.SecureRandom().nextBytes(token);
        String otherHash = java.util.HexFormat.of().formatHex(java.security.MessageDigest.getInstance("SHA-256").digest(token));
        Path identity = temporary.resolve("subjects.tsv"); Files.writeString(identity, "alice\t" + hash + "\nbob\t" + otherHash + "\n");
        for (var spec : ServiceApplication.SERVICES) if (spec.remote()) {
            values.put(spec.id() + ".credentialsFile", identity.toString());
            for (String type : java.util.List.of("tcp", "websocket")) {
                String key = spec.id() + "." + type + ".port"; if (values.containsKey(key)) values.put(key, "0");
            }
        }
        ServiceTestTls.configure(values, temporary, ServiceApplication.SERVICES);
        materials.configureLinked(values);
        return ServiceSettings.checked(values);
    }
    private static JsonObject request(final String operation, final String id, final long version, final String input) {
        var body = new JsonObject(); body.addProperty("operation", operation); body.addProperty("action", "replace");
        body.addProperty("requestId", id); body.addProperty("expectedVersion", Long.toString(version)); body.addProperty("input", input); return body;
    }
    private static ServiceCallContext context() {
        long end = System.nanoTime() + TimeUnit.SECONDS.toNanos(5);
        return new ServiceCallContext(() -> end - System.nanoTime(), null);
    }
    private static void success(final JsonObject response, final String status, final long version) {
        assertTrue(response.get("ok").getAsBoolean()); var body = response.getAsJsonObject("result");
        assertEquals(status, body.get("status").getAsString()); assertEquals(Long.toString(version), body.get("version").getAsString());
        assertEquals("stored:input", body.get("response").getAsString());
    }

    /** 与生产相同组件、材料和生命周期，省去网络入口；这里明确将多个物理进程的组件放在同一测试JVM。 */
    private static final class Components implements AutoCloseable {
        private final Map<String, ZeroRuntimeExecutors> executions = new LinkedHashMap<>();
        private final Map<String, ServiceBusiness> entries = new LinkedHashMap<>();
        private final Map<String, Long> versions = new LinkedHashMap<>();
        private final AtomicInteger arbitraryWrites = new AtomicInteger();
        private final OwnedStateService.Mutation mutation = (intent, previous) -> new OwnedStateService.Change(intent.input(), "stored:" + intent.input());
        private final ServiceCallRuntime calls;
        private ServiceStateRuntime states;
        @REMOTE_FIELDS@
        @QUERY_FIELDS@
        Components(final ServiceSettings settings) throws Exception {
            calls = new ServiceCallRuntime(settings);
            var startups = new LinkedHashMap<String, ServiceProcesses.Startup>();
            for (String process : ServiceProcesses.ASSIGNMENTS.keySet()) startups.putAll(ServiceProcesses.startup(ServiceProcesses.services(process)));
            var identities = new LinkedHashMap<String, ServiceCredentials>();
            for (var spec : ServiceApplication.SERVICES) if (spec.remote()) identities.put(spec.id(), ServiceCredentials.load(settings.text(spec.id() + ".credentialsFile"), 10000));
            var statePrepared = ServiceStateRuntime.prepare(ServiceApplication.SERVICES, settings);
            @REMOTE_PREPARE@
            @QUERY_PREPARE@
            try {
                for (var spec : ServiceApplication.SERVICES) if (spec.remote()) executions.put(spec.id(), ZeroRuntimeExecutors.remoteIo("state-test-" + spec.id(), Duration.ofSeconds(3)));
                @REMOTE_OPEN@
                states = new ServiceStateRuntime(statePrepared, executions, identities, startups);
                @QUERY_OPEN@
                for (var spec : ServiceApplication.SERVICES) if (spec.remote()) {
                    for (var state : states.forService(spec.id()).values()) state.bind(Set.of("replace"), mutation);
                    entries.put(spec.id(), calls.register(spec.id(), ServiceBusiness.asynchronous((subject, request, context) -> {
                        if (request.has("link")) return context.call(ServiceJson.string(request, "link"), request.getAsJsonObject("body"));
                        arbitraryWrites.incrementAndGet(); return CompletableFuture.failedFuture(new AssertionError("bound call escaped to arbitrary business"));
                    }), identities.get(spec.id()).subjects()));
                    calls.executor(spec.id(), executions.get(spec.id()).remoteIoExecutor());
                    calls.stateBindings(spec.id(), states.forService(spec.id()));
                }
                @REMOTE_BIND@
                calls.publish(); states.publish();
            } catch (RuntimeException | Error failure) {
                try { close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); } throw failure;
            }
        }
        JsonObject call(final ServiceCallRuntime.Link link, final String subject, final JsonObject body) throws Exception {
            var request = new JsonObject(); request.addProperty("link", link.id()); request.add("body", body);
            try { return entries.get(link.source()).executeAsync(subject, request, context()).toCompletableFuture().get(5, TimeUnit.SECONDS); }
            catch (java.util.concurrent.ExecutionException failure) { throw new IllegalStateException("state call failed", failure.getCause()); }
        }
        @Override public void close() {
            if (states != null) states.seal(); var deadlines = calls.seal(); @REMOTE_STOP@
            var actions = new ArrayList<CloseSequence.Action>();
            for (var entry : deadlines.entrySet()) actions.add(CloseSequence.once(() -> {
                calls.await(entry.getKey(), entry.getValue()); @REMOTE_DRAIN@
            }));
            @REMOTE_CLOSE@
            @QUERY_CLOSE@
            if (states != null) actions.add(CloseSequence.once(states));
            for (var execution : new ArrayList<>(executions.values()).reversed()) actions.add(CloseSequence.once(execution));
            new CloseSequence(actions.toArray(CloseSequence.Action[]::new)).close();
        }
    }
}
''';
