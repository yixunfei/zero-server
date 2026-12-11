/// 测试使用同一组合根与真实PG；派生材料只写入用户明确给定的受保护材料目录。
const serviceStateTestFieldsJava = r'''
    private final ServiceTestState stateTests = new ServiceTestState();
    @org.junit.jupiter.api.AfterEach void releaseStateTestMaterials() throws Exception { stateTests.close(); }
''';

/// 旧网络组件断言只装配它原本测试的组件；完整状态选择由独立的真实根验收覆盖。
String stateComponentTests(String source, bool selected) => selected
    ? source.replaceAll(
        'new ServiceResources(spec, settings, credentials.subjects())',
        'ServiceTestState.componentResources(spec, settings, credentials.subjects())')
    : source;

const serviceStateTestSupportJava = r'''package group.zn.zero.prototype;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Properties;
import java.util.Set;
import java.util.UUID;

/** 显式外部测试材料和独立表族；不覆盖原材料，不删除数据库数据。 @author zn */
final class ServiceTestState implements AutoCloseable {
    private final List<Path> owned = new ArrayList<>();
    @LINKED_CONFIGURATION@
    void configure(final Map<String, String> values, final List<ServiceSpec> selected) throws Exception {
        var stateOwners = selected.stream().filter(spec -> !spec.stateDomains().isEmpty()).toList();
        if (stateOwners.isEmpty()) return;
        String input = System.getProperty("service.test.settingsFile");
        if (input == null || input.isBlank()) throw new IllegalArgumentException(
                "PostgreSQL state tests require -Dservice.test.settingsFile=<protected test settings>; see README");
        var external = ServiceSettings.load(Path.of(input));
        var validated = ServiceStateRuntime.prepare(stateOwners, external);
        for (var spec : stateOwners) {
            if (owned.size() >= 128) throw new IllegalStateException("state test material budget exceeded");
            String key = spec.id() + ".state.credentialsFile";
            Path source = Path.of(external.text(key)).toRealPath();
            Path parent = source.getParent();
            Path file = Files.createTempFile(parent, "zero-state-test-", ".properties");
            owned.add(file);
            var driver = validated.get(spec.id()).driver();
            var properties = new Properties();
            properties.setProperty("jdbcUrl", driver.jdbcUrl()); properties.setProperty("username", driver.username());
            properties.setProperty("password", driver.password());
            // 独立且合法的表族不触碰运行配置指向的业务状态；同一次配置的重启仍复用此表族。
            properties.setProperty("tablePrefix", "gtest_" + UUID.randomUUID().toString().replace("-", ""));
            try (var output = Files.newOutputStream(file)) { properties.store(output, "owned temporary test material"); }
            values.put(key, file.toString());
        }
    }
    /** 旧网络组件测试明确不选择外部状态；不能用此fixture替代完整根测试。 */
    static ServiceResources componentResources(final ServiceSpec selected, final ServiceSettings settings, final Set<String> subjects) {
        var components = new ServiceSpec(selected.id(), selected.remote(), selected.userData(), selected.statePush(),
                selected.chat(), selected.friends(), selected.ranking(), selected.worldBoss());
        return new ServiceResources(components, settings, subjects);
    }
    static String processFor(final String service) {
        return ServiceProcesses.ASSIGNMENTS.entrySet().stream().filter(entry -> entry.getValue().contains(service))
                .map(Map.Entry::getKey).findFirst().orElseThrow();
    }
    @Override public void close() throws IOException {
        IOException failure = null;
        for (Path file : owned.reversed()) {
            try { Files.deleteIfExists(file); }
            catch (IOException problem) { if (failure == null) failure = problem; else failure.addSuppressed(problem); }
        }
        owned.clear(); if (failure != null) throw failure;
    }
}
''';

const serviceStateAssemblyTestJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.ownership.OwnedStateService;
import group.zn.zero.ownership.OwnershipErrorCode;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 实际PG与完整生成根；直接调用可信业务端口，TCP身份/期限由原网络测试另验。 @author zn */
class ServiceStateAssemblyTest {
    @TempDir Path temporary;
    private final ServiceTestState stateTests = new ServiceTestState();
    @org.junit.jupiter.api.AfterEach void releaseStateTestMaterials() throws Exception { stateTests.close(); }

    @Test void originalFenceSurvivesContinuationAndWrongOwnerOrEpochCannotRunMutation() throws Exception {
        var domain = ServiceStateRuntime.DOMAINS.getFirst();
        var settings = configured(domain.owner());
        var selected = ServiceProcesses.services(ServiceTestState.processFor(domain.owner()));
        var config = ServiceStateRuntime.prepare(selected, settings).get(domain.owner());
        var resource = new group.zn.zero.ownership.OwnershipResource("service-state", domain.id(), domain.generation());
        var target = new AtomicReference<ServiceState>();
        try (var app = open(domain, settings, target);
                var pool = group.zn.zero.data.postgresql.PostgresqlPool.createBounded(config.driver(),
                        config.connections(), java.time.Duration.ofMillis(config.timeoutMillis()))) {
            var database = group.zn.zero.ownership.postgresql.PostgresqlOwnershipDatabase.existingSchema(pool, config.prefix());
            var route = new group.zn.zero.ownership.postgresql.PostgresqlOwnershipRouter(database).resolve(resource).orElseThrow();
            var original = new group.zn.zero.ownership.OwnershipLease(resource, route.owner(), route.epoch(), route.expiresAt());
            long deadline = System.nanoTime() + java.util.concurrent.TimeUnit.SECONDS.toNanos(3);
            var context = new ServiceCallContext(() -> deadline - System.nanoTime(), null, "original-trace", original);
            var continued = context.forward(null, context.traceId());
            org.junit.jupiter.api.Assertions.assertSame(original, continued.stateFence());
            assertEquals("original-trace", continued.traceId());
            var computed = new AtomicInteger();
            OwnedStateService.Mutation mutation = (intent, current) -> {
                computed.incrementAndGet(); return new OwnedStateService.Change(intent.input(), "accepted");
            };
            var intent = new OwnedStateService.Intent("alice", "replace", "original-fence", new group.zn.zero.ownership.StateVersion(0), "first");
            var wrongResource = new group.zn.zero.ownership.OwnershipLease(
                    new group.zn.zero.ownership.OwnershipResource("service-state", "other", domain.generation()),
                    original.owner(), original.epoch(), original.expiresAt());
            var wrongOwner = new group.zn.zero.ownership.OwnershipLease(resource,
                    new group.zn.zero.ownership.ProcessIncarnation(original.owner().processId(), "old-instance"),
                    original.epoch(), original.expiresAt());
            for (var wrong : java.util.List.of(wrongResource, wrongOwner)) {
                var failure = assertThrows(group.zn.zero.ownership.OwnershipException.class,
                        () -> target.get().execute(intent, new ServiceCallContext(context::remainingNanos, null, "trace", wrong), mutation));
                assertEquals(OwnershipErrorCode.WRONG_OWNER, failure.errorCode());
            }
            var wrongEpoch = new group.zn.zero.ownership.OwnershipLease(resource, original.owner(), original.epoch() + 1, original.expiresAt());
            assertEquals(OwnershipErrorCode.STALE_FENCE, assertThrows(group.zn.zero.ownership.OwnershipException.class,
                    () -> target.get().execute(intent, new ServiceCallContext(context::remainingNanos, null, "trace", wrongEpoch), mutation)).errorCode());
            assertEquals(0, computed.get());
            assertTrue(target.get().execute(intent, continued, mutation).committed());
            assertEquals(1, computed.get());
            assertEquals("accepted", target.get().lookup(intent, continued).orElseThrow().payload());
        }
    }

    @Test void routeIsNotPublishedDuringBusinessFactoryAndPreparedWritesAreRejected() throws Exception {
        var domain = ServiceStateRuntime.DOMAINS.getFirst();
        var settings = configured(domain.owner());
        var selected = ServiceProcesses.services(ServiceTestState.processFor(domain.owner()));
        var config = ServiceStateRuntime.prepare(selected, settings).get(domain.owner());
        var resource = new group.zn.zero.ownership.OwnershipResource("service-state", domain.id(), domain.generation());
        try (var pool = group.zn.zero.data.postgresql.PostgresqlPool.createBounded(config.driver(),
                config.connections(), java.time.Duration.ofMillis(config.timeoutMillis()))) {
            var database = group.zn.zero.ownership.postgresql.PostgresqlOwnershipDatabase.existingSchema(pool, config.prefix());
            var router = new group.zn.zero.ownership.postgresql.PostgresqlOwnershipRouter(database);
            var owners = new group.zn.zero.ownership.postgresql.PostgresqlOwnershipStore(database);
            var computed = new AtomicInteger();
            java.util.function.Function<String, java.util.function.Function<ServiceResources, ServiceBusiness>> factory = id -> resources -> {
                if (id.equals(domain.owner())) {
                    assertTrue(router.resolve(resource).isEmpty());
                    assertTrue(owners.current(resource, java.time.Instant.now()).isPresent());
                    var business = resources.state(domain.id()).business(Set.of("replace"), (intent, current) -> {
                        computed.incrementAndGet(); return new OwnedStateService.Change("unexpected", "unexpected");
                    });
                    assertEquals(OwnershipErrorCode.STALE_FENCE.code(), invoke(business, "alice",
                            request("commit", "before-ready", "0", "none")).get("errorCode").getAsString());
                }
                return new DefaultServiceBusiness(resources);
            };
            // 工厂失败不能先发布路由；其后新启动不依赖等待旧租约到期。
            assertThrows(IllegalStateException.class, () -> ServiceApplication.forProcess(ServiceTestState.processFor(domain.owner()), settings,
                    id -> resources -> { factory.apply(id).apply(resources); throw new IllegalStateException("factory failed"); }));
            assertTrue(router.resolve(resource).isEmpty());
            assertTrue(owners.current(resource, java.time.Instant.now()).isEmpty());
            try (var app = ServiceApplication.forProcess(ServiceTestState.processFor(domain.owner()), settings, factory)) {
                assertFalse(app.activeServices().isEmpty());
                assertTrue(router.resolve(resource).isPresent());
                assertEquals(0, computed.get());
            }
            assertTrue(router.resolve(resource).isEmpty());
            assertTrue(owners.current(resource, java.time.Instant.now()).isEmpty());
        }
    }

    @Test void originalIntentAndStateSurviveRootRestartWithoutBusinessProviderGlue() throws Exception {
        for (var domain : ServiceStateRuntime.DOMAINS) {
            var settings = configured(domain.owner());
            var target = new AtomicReference<ServiceState>();
            var computed = new AtomicInteger();
            OwnedStateService.Mutation mutation = (intent, current) -> {
                if (computed.incrementAndGet() == 1) assertTrue(current.isEmpty());
                else assertEquals("first", current.orElseThrow());
                return new OwnedStateService.Change(intent.input(), "response:" + intent.input());
            };
            try (var app = open(domain, settings, target)) {
                var service = target.get().business(Set.of("replace"), mutation);
                var request = request("commit", "first", "0", "first");
                assertEquals("COMMITTED", result(service, "alice", request).get("status").getAsString());
                assertEquals("REPLAYED", result(service, "alice", request).get("status").getAsString());
                assertEquals(1, computed.get());
                assertEquals(OwnershipErrorCode.REQUEST_CONFLICT.code(), invoke(service, "alice", request("commit", "first", "0", "different")).get("errorCode").getAsString());
                assertEquals(OwnershipErrorCode.VERSION_CONFLICT.code(), invoke(service, "alice", request("commit", "stale", "0", "second")).get("errorCode").getAsString());
                assertEquals("UNOBSERVED", result(service, "alice", request("receipt", "absent", "0", "none")).get("status").getAsString());
                assertFalse(invoke(service, "unknown", request).get("ok").getAsBoolean());
                var denied = request.deepCopy(); denied.addProperty("action", "not-selected");
                assertFalse(invoke(service, "alice", denied).get("ok").getAsBoolean());
                denied = request.deepCopy(); denied.addProperty("extra", "not-ignored");
                assertFalse(invoke(service, "alice", denied).get("ok").getAsBoolean());
                assertEquals(1, computed.get());
                assertThrows(IllegalArgumentException.class, () -> target.get().business(Set.of(), mutation));
                assertTrue(app.activeServices().stream().anyMatch(spec -> spec.stateDomains().contains(domain.id())));
            }
            try (var app = open(domain, settings, target)) {
                var service = target.get().business(Set.of("replace"), mutation);
                var original = result(service, "alice", request("receipt", "first", "0", "first"));
                assertEquals("response:first", original.get("response").getAsString());
                assertEquals("1", original.get("version").getAsString());
                assertEquals("2", result(service, "alice", request("commit", "second", "1", "second")).get("version").getAsString());
                assertEquals(2, computed.get());
                assertFalse(app.activeServices().isEmpty());
            }
            var closed = target.get().business(Set.of("replace"), mutation);
            assertEquals(OwnershipErrorCode.CLOSED.code(), invoke(closed, "alice", request("receipt", "first", "0", "first")).get("errorCode").getAsString());
        }
    }

    @Test void selectedBudgetsRejectBeforeMutationAndCompetingOwnerCannotTakeOver() throws Exception {
        var domain = ServiceStateRuntime.DOMAINS.getFirst();
        var values = new LinkedHashMap<>(configured(domain.owner()).snapshot());
        values.put(domain.owner() + ".runtime.state.maxInflight", "1");
        values.put(domain.owner() + ".runtime.state.inputBytes", "1");
        values.put(domain.owner() + ".runtime.state.maxConnections", "1");
        var settings = ServiceSettings.checked(values);
        var target = new AtomicReference<ServiceState>();
        try (var app = open(domain, settings, target); var workers = java.util.concurrent.Executors.newVirtualThreadPerTaskExecutor()) {
            var entered = new java.util.concurrent.CountDownLatch(1);
            var release = new java.util.concurrent.CountDownLatch(1);
            var computed = new AtomicInteger();
            var service = target.get().business(Set.of("replace"), (intent, current) -> {
                computed.incrementAndGet(); entered.countDown();
                try { assertTrue(release.await(3, java.util.concurrent.TimeUnit.SECONDS)); }
                catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new IllegalStateException(failure); }
                return new OwnedStateService.Change(intent.input(), intent.input());
            });
            assertFalse(invoke(service, "alice", request("commit", "too-big", "0", "xx")).get("ok").getAsBoolean());
            assertEquals(0, computed.get());
            var active = workers.submit(() -> invoke(service, "alice", request("commit", "first", "0", "a")));
            try {
                assertTrue(entered.await(3, java.util.concurrent.TimeUnit.SECONDS));
                assertEquals(OwnershipErrorCode.OVERLOADED.code(), invoke(service, "alice", request("receipt", "first", "0", "a")).get("errorCode").getAsString());
                assertEquals(OwnershipErrorCode.OVERLOADED.code(), invoke(service, "alice", request("commit", "second", "0", "b")).get("errorCode").getAsString());
                assertEquals(1, computed.get());
            } finally { release.countDown(); }
            assertTrue(active.get(3, java.util.concurrent.TimeUnit.SECONDS).get("ok").getAsBoolean());
            assertThrows(RuntimeException.class, () -> open(domain, settings, new AtomicReference<>()));
            assertEquals("2", result(service, "alice", request("commit", "second", "1", "b")).get("version").getAsString());
            assertEquals(2, computed.get());
            assertFalse(app.activeServices().isEmpty());
        }
    }

    @Test void persistentReceiptBudgetSurvivesRootRestartAndAllowsExplicitGrowth() throws Exception {
        var domain = ServiceStateRuntime.DOMAINS.getFirst();
        var values = new LinkedHashMap<>(configured(domain.owner()).snapshot());
        values.put(domain.owner() + ".runtime.state.receiptRecords", "1");
        var settings = ServiceSettings.checked(values);
        var target = new AtomicReference<ServiceState>();
        OwnedStateService.Mutation mutation = (intent, current) -> new OwnedStateService.Change(intent.input(), "stored:" + intent.input());
        for (int attempt = 0; attempt < 2; attempt++) {
            try (var app = open(domain, settings, target)) {
                var business = target.get().business(Set.of("replace"), mutation);
                assertEquals(attempt == 0 ? "COMMITTED" : "REPLAYED", result(business, "alice", request("commit", "one", "0", "a")).get("status").getAsString());
                assertEquals(OwnershipErrorCode.STORAGE_CAPACITY.code(), invoke(business, "alice", request("commit", "two", "1", "b")).get("errorCode").getAsString());
                assertEquals("REPLAYED", result(business, "alice", request("receipt", "one", "0", "a")).get("status").getAsString());
                assertEquals("UNOBSERVED", result(business, "alice", request("receipt", "two", "1", "b")).get("status").getAsString());
                assertFalse(app.activeServices().isEmpty());
            }
        }
        values.put(domain.owner() + ".runtime.state.receiptRecords", "2");
        try (var app = open(domain, ServiceSettings.checked(values), target)) {
            var business = target.get().business(Set.of("replace"), mutation);
            assertEquals("2", result(business, "alice", request("commit", "two", "1", "b")).get("version").getAsString());
            assertEquals("stored:a", result(business, "alice", request("receipt", "one", "0", "a")).get("response").getAsString());
            assertFalse(app.activeServices().isEmpty());
        }
    }

    @Test void missingOrMalformedMaterialsFailBeforeFactoriesAndSelectedStateCannotBecomeMemory() throws Exception {
        assertTrue(ServiceStateRuntime.prepare(java.util.List.of(), ServiceSettings.load(null)).isEmpty());
        var domain = ServiceStateRuntime.DOMAINS.getFirst();
        var settings = configured(domain.owner()); var original = new LinkedHashMap<>(settings.snapshot());
        var factories = new AtomicInteger();
        var invalid = temporary.resolve("invalid-state.properties");
        for (String contents : java.util.List.of("jdbcUrl=x\n", "jdbcUrl=x\njdbcUrl=y\n")) {
            Files.writeString(invalid, contents); var values = new LinkedHashMap<>(original);
            values.put(domain.owner() + ".state.credentialsFile", invalid.toString());
            var broken = ServiceSettings.checked(values);
            assertThrows(IllegalArgumentException.class, () -> ServiceApplication.forProcess(ServiceTestState.processFor(domain.owner()), broken,
                    id -> resources -> { factories.incrementAndGet(); return new DefaultServiceBusiness(resources); }));
            assertEquals(0, factories.get());
        }
        var spec = ServiceApplication.SERVICES.stream().filter(value -> value.id().equals(domain.owner())).findFirst().orElseThrow();
        assertThrows(IllegalArgumentException.class, () -> new ServiceResources(spec, settings, Set.of("alice")));
        assertThrows(UnsupportedOperationException.class, () -> spec.stateDomains().clear());
        var mismatch = new ServiceSpec(spec.id(), true, false, false, false, false, false, false, Set.of("unknown.domain"));
        assertThrows(IllegalArgumentException.class, () -> ServiceStateRuntime.prepare(java.util.List.of(mismatch), ServiceSettings.load(null)));
        var unselected = new ServiceSpec(spec.id(), false, false, false);
        assertTrue(ServiceStateRuntime.prepare(java.util.List.of(unselected), ServiceSettings.load(null)).isEmpty());
        var selected = new AtomicReference<ServiceResources>();
        assertThrows(IllegalStateException.class, () -> ServiceApplication.forProcess(ServiceTestState.processFor(domain.owner()), settings,
                id -> resources -> { selected.set(resources); throw new IllegalStateException("business factory rejected"); }));
        assertNotNull(selected.get());
        try (var app = open(domain, settings, new AtomicReference<>())) { assertFalse(app.activeServices().isEmpty()); }
    }

    private ServiceSettings configured(final String owner) throws Exception {
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        var selected = ServiceProcesses.services(ServiceTestState.processFor(owner));
        byte[] token = new byte[32]; new java.security.SecureRandom().nextBytes(token);
        String hash = java.util.HexFormat.of().formatHex(java.security.MessageDigest.getInstance("SHA-256").digest(token));
        var identity = temporary.resolve("identity.tsv"); Files.writeString(identity, "alice\t" + hash + "\n");
        for (var spec : selected) {
            values.put(spec.id() + ".credentialsFile", identity.toString());
            for (String type : java.util.List.of("tcp", "websocket")) {
                String key = spec.id() + "." + type + ".port"; if (values.containsKey(key)) values.put(key, "0");
            }
        }
        ServiceTestTls.configure(values, temporary, selected);
        @REMOTE_TEST_CONFIGURATION@@DISCOVERY_TEST_CONFIGURATION@
        stateTests.configure(values, selected);
        return ServiceSettings.checked(values);
    }
    private static ServiceApplication open(final ServiceStateRuntime.Domain domain, final ServiceSettings settings,
            final AtomicReference<ServiceState> target) throws Exception {
        return ServiceApplication.forProcess(ServiceTestState.processFor(domain.owner()), settings, id -> resources -> {
            if (id.equals(domain.owner())) target.set(resources.state(domain.id()));
            return new DefaultServiceBusiness(resources);
        });
    }
    private static JsonObject request(final String operation, final String id, final String version, final String input) {
        var body = new JsonObject(); body.addProperty("operation", operation); body.addProperty("action", "replace");
        body.addProperty("requestId", id); body.addProperty("expectedVersion", version); body.addProperty("input", input); return body;
    }
    private static JsonObject invoke(final ServiceBusiness service, final String subject, final JsonObject request) {
        long end = System.nanoTime() + java.util.concurrent.TimeUnit.SECONDS.toNanos(3);
        return service.executeAsync(subject, request, new ServiceCallContext(() -> end - System.nanoTime(), null)).toCompletableFuture().join();
    }
    private static JsonObject result(final ServiceBusiness service, final String subject, final JsonObject request) {
        var response = invoke(service, subject, request); assertTrue(response.get("ok").getAsBoolean()); return response.getAsJsonObject("result");
    }
}
''';
