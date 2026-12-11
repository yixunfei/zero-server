/// 两个profile仅发现工厂不同；用户规则组合公开入口，不持有执行器/客户端。
Map<String, String> ownerAcceptanceFiles(String mode) => {
      'src/main/java/example/NormalizeStateMain.java': _normalizer,
      'src/test/java/example/NormalizeStateMainTest.java': _normalizerTest,
      'src/main/java/example/OwnerAcceptanceCaller.java': _caller
          .replaceAll(
              '@DIRECTORY@',
              mode == 'nacos'
                  ? 'new group.zn.zero.ownership.nacos.NacosOwnerPrototypeDirectory(config)'
                  : 'null')
          .replaceAll('@MODE@', mode),
      'src/main/java/group/zn/zero/ownership/prototype/OwnerAcceptanceProbe.java':
          _probe,
      'src/main/java/group/zn/zero/ownership/prototype/OwnerAcceptanceWire.java':
          _wire,
      if (mode == 'nacos')
        'src/main/java/group/zn/zero/ownership/prototype/OwnerAcceptanceDiscovery.java':
            _nacosDiscovery,
    };

const _normalizer = r'''package example;

import group.zn.zero.prototype.OwnerStateMain;
import java.util.Locale;

/** 用户业务校验与归一化示例，不修改受管入口。 @author zn */
public final class NormalizeStateMain {
    private NormalizeStateMain() { }

    /** 纯业务规则；拒绝空值，Unicode内容保留。 */
    public static String normalize(final String value) {
        String result = value.strip().toUpperCase(Locale.ROOT);
        if (result.isEmpty()) throw new IllegalArgumentException("empty state");
        return result;
    }

    /** 借用公开生成入口，资源仍由原组合根管理。 */
    public static void main(final String[] args) {
        if (args.length != 4 || !args[0].equals("commit")) throw new IllegalArgumentException("commit required");
        String[] normalized = args.clone();
        normalized[3] = normalize(normalized[3]);
        if (OwnerStateMain.run(normalized) != 0) throw new IllegalStateException("owner user command failed");
    }
}
''';

const _normalizerTest = r'''package example;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import org.junit.jupiter.api.Test;

/** 用户规则可直接单测，无外部服务。 @author zn */
class NormalizeStateMainTest {
    /** 常规Unicode状态经规则处理。 */
    @Test void normalizesState() { assertEquals("你好-ZERO", NormalizeStateMain.normalize("  你好-zero  ")); }
    /** 业务非法输入在访问框架前拒绝。 */
    @Test void rejectsEmptyState() { assertThrows(IllegalArgumentException.class, () -> NormalizeStateMain.normalize("  ")); }
}
''';

const _caller = r'''package example;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.ownership.OwnershipException;
import group.zn.zero.ownership.StateVersion;
import group.zn.zero.ownership.prototype.OwnerPrototypeRuntime;
import group.zn.zero.ownership.prototype.OwnerPrototypeSettings;
import group.zn.zero.ownership.rpc.OwnedStateCommand;
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.util.Base64;
import java.util.concurrent.TimeUnit;

/** 可复用受控caller；一次只处理一个命令，不增加线程池或中间件客户端。 @author zn */
public final class OwnerAcceptanceCaller {
    private OwnerAcceptanceCaller() { }

    /** 借用公开组合根，EOF自然排空/关闭；仅本次受控专项使用。 */
    public static void main(final String[] args) throws Exception {
        var config = OwnerPrototypeSettings.load(Path.of(System.getenv("ZERO_OWNER_CONFIG_FILE")), "@MODE@");
        try (group.zn.zero.ownership.prototype.OwnerPrototypeDirectory directory = @DIRECTORY@;
                var runtime = new OwnerPrototypeRuntime(config, directory)) {
            System.out.println("OWNER_USER_READY reply=" + config.value("namespace")
                    + ".reply.caller." + runtime.process().incarnationId());
            var input = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8));
            for (String line = input.readLine(); line != null; line = input.readLine()) execute(runtime, config, line);
        }
    }

    private static void execute(final OwnerPrototypeRuntime runtime, final OwnerPrototypeSettings config,
            final String line) {
        try {
            String[] parts = line.split("\\t", -1);
            if (parts.length != 3) throw new IllegalArgumentException("three fields required");
            String value = new String(Base64.getDecoder().decode(parts[2]), StandardCharsets.UTF_8);
            var command = new OwnedStateCommand(config.resource(), parts[0], new StateVersion(Long.parseLong(parts[1])), value);
            var result = runtime.commit(command).toCompletableFuture().get(45, TimeUnit.SECONDS);
            System.out.println("OWNER_USER_COMMITTED version=" + result.newVersion().value() + " replayed="
                    + result.replayed() + " valueBase64=" + Base64.getEncoder().encodeToString(
                            result.payload().getBytes(StandardCharsets.UTF_8)));
        } catch (Exception failure) {
            Throwable cause = failure;
            while (cause.getCause() != null && (cause instanceof java.util.concurrent.ExecutionException
                    || cause instanceof java.util.concurrent.CompletionException)) cause = cause.getCause();
            String code = cause instanceof ZeroException zero ? zero.code()
                    : cause instanceof OwnershipException owned ? owned.errorCode().code() : "INVALID-CONTROL";
            System.out.println("OWNER_USER_FAILED code=" + code);
        }
    }
}
''';

// QA oracle is separate from the user rule. Same package reuses existing configuration/data binding
// solely to inspect task-owned tables; it does not introduce another production composition root.
const _probe = r'''package group.zn.zero.ownership.prototype;

import group.zn.zero.ownership.CommitResult;
import group.zn.zero.ownership.FencedStateStore;
import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.ownership.OwnershipException;
import group.zn.zero.ownership.OwnershipLease;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.ProcessIncarnation;
import group.zn.zero.ownership.StateCommitRequest;
import group.zn.zero.ownership.StateSnapshot;
import group.zn.zero.ownership.StateVersion;
import group.zn.zero.ownership.rpc.OwnedStateCommand;
import group.zn.zero.ownership.rpc.OwnerRpcCodec;
import group.zn.zero.ownership.rpc.OwnerRpcEnvelope;
import group.zn.zero.ownership.rpc.OwnerRpcReceiver;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.Base64;
import java.util.Optional;
import java.util.UUID;
import org.postgresql.ds.PGSimpleDataSource;

/** 正式验收QA oracle；只访问显式配置表族，不作为业务扩展API示例。 @author zn */
public final class OwnerAcceptanceProbe {
    private OwnerAcceptanceProbe() { }

    /** 受控动作；异常只输出固定类型，禁止打印外部驱动异常正文。 */
    public static void main(final String[] args) {
        try {
            if (args.length != 2) throw new IllegalArgumentException("action mode required");
            var config = OwnerPrototypeSettings.load(Path.of(System.getenv("ZERO_OWNER_CONFIG_FILE")), args[1]);
            switch (args[0]) {
                case "tables" -> tables(config);
                case "snapshot" -> snapshot(config);
                case "expire" -> expire(config);
                case "fences" -> fences(config);
                default -> throw new IllegalArgumentException("unknown action");
            }
        } catch (Exception failure) {
            System.err.println("OWNER_QA_FAILED " + failure.getClass().getSimpleName());
            System.exit(1);
        }
    }

    static PGSimpleDataSource source(final OwnerPrototypeSettings config) throws Exception {
        var source = new PGSimpleDataSource();
        source.setURL(config.value("databaseUrl"));
        source.setUser(config.value("databaseUser"));
        source.setPassword(Files.readString(Path.of(config.value("databasePasswordFile")), StandardCharsets.UTF_8).strip());
        source.setConnectTimeout(3); source.setSocketTimeout(5);
        source.setOptions("-c statement_timeout=4000 -c lock_timeout=3000");
        return source;
    }

    private static void tables(final OwnerPrototypeSettings config) throws Exception {
        int present = 0;
        try (var connection = source(config).getConnection();
                var statement = connection.prepareStatement("select to_regclass(?) is not null")) {
            for (String suffix : new String[] {"lease", "state", "request", "migration", "route"}) {
                statement.setString(1, config.value("tablePrefix") + "_ownership_" + suffix);
                try (var result = statement.executeQuery()) {
                    if (!result.next()) throw new IllegalStateException("missing table query result");
                    if (result.getBoolean(1)) present++;
                }
            }
        }
        System.out.println("OWNER_QA_TABLES present=" + present);
    }

    private static void snapshot(final OwnerPrototypeSettings config) throws Exception {
        var database = new OwnerPrototypeDatabase(config);
        var state = database.states.read(config.resource());
        var lease = database.owners.current(config.resource(), Instant.now());
        var route = database.routes.resolve(config.resource());
        long receipts;
        try (var connection = source(config).getConnection();
                var statement = connection.prepareStatement("select count(*) from "
                        + config.value("tablePrefix") + "_ownership_request where resource_type=? and resource_id=? and generation=?")) {
            bind(statement, config.resource());
            try (var result = statement.executeQuery()) {
                if (!result.next()) throw new IllegalStateException("missing receipt query result");
                receipts = result.getLong(1);
            }
        }
        System.out.println("OWNER_QA_STATE version=" + state.map(item -> item.version().value()).orElse(0L)
                + " valueBase64=" + state.map(item -> Base64.getEncoder().encodeToString(
                        item.value().getBytes(StandardCharsets.UTF_8))).orElse("")
                + " receipts=" + receipts + " owner=" + lease.map(item -> item.owner().processId()).orElse("none")
                + " incarnation=" + lease.map(item -> item.owner().incarnationId()).orElse("none")
                + " epoch=" + lease.map(OwnershipLease::epoch).orElse(0L) + " route=" + route.isPresent());
    }

    private static void expire(final OwnerPrototypeSettings config) throws Exception {
        try (Connection connection = source(config).getConnection();
                PreparedStatement statement = connection.prepareStatement("update " + config.value("tablePrefix")
                        + "_ownership_lease set expires_at=clock_timestamp()-interval '1 second'"
                        + " where resource_type=? and resource_id=? and generation=? and expires_at>=clock_timestamp()")) {
            bind(statement, config.resource());
            if (statement.executeUpdate() != 1) throw new IllegalStateException("one live test lease required");
        }
        System.out.println("OWNER_QA_EXPIRED rows=1");
    }

    private static void bind(final PreparedStatement statement, final OwnershipResource resource) throws Exception {
        statement.setString(1, resource.resourceType()); statement.setString(2, resource.resourceId()); statement.setLong(3, resource.generation());
    }

    private static void fences(final OwnerPrototypeSettings config) {
        var database = new OwnerPrototypeDatabase(config);
        var resource = new OwnershipResource(config.resource().resourceType(), "qa-" + UUID.randomUUID(), config.resource().generation());
        var oldProcess = new ProcessIncarnation("qa-old", "old-incarnation");
        var nextProcess = new ProcessIncarnation("qa-new", "new-incarnation");
        var lease = database.owners.acquire(resource, oldProcess, Duration.ofMinutes(1));
        var command = new OwnedStateCommand(resource, "fence-request", StateVersion.initial(), "original");
        var queue = new ArrayDeque<Runnable>();
        var receiver = new OwnerRpcReceiver(oldProcess, resource, "qa-topic", database.owners, database.states,
                request -> true, queue::add, 1);
        int checks = 0;
        for (var bad : new OwnershipLease[] {
            new OwnershipLease(resource, nextProcess, lease.epoch(), lease.expiresAt()),
            new OwnershipLease(resource, new ProcessIncarnation("qa-old", "other-incarnation"), lease.epoch(), lease.expiresAt()),
            new OwnershipLease(resource, oldProcess, lease.epoch() + 1, lease.expiresAt())}) {
            var response = receiver.handle(request(bad, command)).toCompletableFuture();
            queue.remove().run();
            var code = response.join().errorCode();
            ensure(code == OwnershipErrorCode.WRONG_OWNER || code == OwnershipErrorCode.STALE_FENCE);
            checks++;
        }
        var other = new OwnershipResource(resource.resourceType(), resource.resourceId(), resource.generation() + 1);
        var wrongGeneration = new OwnedStateCommand(other, "wrong-generation", StateVersion.initial(), "bad");
        var changed = new OwnershipLease(other, oldProcess, lease.epoch(), lease.expiresAt());
        var response = receiver.handle(request(changed, wrongGeneration)).toCompletableFuture();
        queue.remove().run(); ensure(response.join().errorCode() == OwnershipErrorCode.WRONG_OWNER); checks++;
        receiver.stop().toCompletableFuture().join();
        ensure(database.states.read(resource).isEmpty());
        FencedStateStore<String> interleave = new FencedStateStore<>() {
            @Override public Optional<group.zn.zero.ownership.StateCommitReceipt<String>> findReceipt(
                    final group.zn.zero.ownership.StateCommitKey key) { return database.states.findReceipt(key); }
            @Override public Optional<StateSnapshot<String>> read(final OwnershipResource key) { return database.states.read(key); }
            @Override public CommitResult<String> commit(final StateCommitRequest<String> request) {
                ensure(database.owners.release(lease));
                database.owners.claim(resource, nextProcess, Duration.ofMinutes(1));
                return database.states.commit(request);
            }
        };
        var late = new OwnerRpcReceiver(oldProcess, resource, "qa-topic", database.owners, interleave,
                request -> true, queue::add, 1);
        var lateReply = late.handle(request(lease, command)).toCompletableFuture();
        queue.remove().run(); ensure(lateReply.join().errorCode() == OwnershipErrorCode.STALE_FENCE); checks++;
        ensure(database.states.read(resource).isEmpty());
        var current = database.owners.current(resource, Instant.now()).orElseThrow();
        var commit = new StateCommitRequest<>(resource, current, StateVersion.initial(), "receipt", "durable");
        ensure(database.states.commit(commit).committed());
        ensure(database.owners.release(current));
        var restarted = database.owners.claim(resource, new ProcessIncarnation("qa-new", "restart"), Duration.ofMinutes(1));
        ensure(database.states.commit(new StateCommitRequest<>(resource, restarted, StateVersion.initial(), "receipt", "durable")).replayed());
        checks++;
        try { database.states.commit(commit); throw new IllegalStateException("old fence accepted replay"); }
        catch (OwnershipException failure) { ensure(failure.errorCode() == OwnershipErrorCode.STALE_FENCE); checks++; }
        ensure(database.owners.release(restarted)); late.stop().toCompletableFuture().join();
        System.out.println("OWNER_QA_FENCES checks=" + checks);
    }

    private static RpcRequest request(final OwnershipLease lease, final OwnedStateCommand command) {
        return new RpcRequest(UUID.randomUUID().toString(), "qa-reply", "zero.owned-state", "commit", "qa-trace",
                Instant.now().plusSeconds(30), RpcMode.REQUEST_RESPONSE, "qa-topic", "qa-group", "qa-key",
                OwnerRpcCodec.encode(new OwnerRpcEnvelope(lease, command)));
    }

    private static void ensure(final boolean condition) {
        if (!condition) throw new IllegalStateException("owner QA assertion failed");
    }
}
''';

const _wire = r'''package group.zn.zero.ownership.prototype;

import group.zn.zero.core.error.ErrorCode;
import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.ownership.OwnershipLease;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.ProcessIncarnation;
import group.zn.zero.ownership.StateVersion;
import group.zn.zero.ownership.rpc.OwnedStateCommand;
import group.zn.zero.ownership.rpc.OwnerRpcCodec;
import group.zn.zero.ownership.rpc.OwnerRpcEnvelope;
import group.zn.zero.ownership.rpc.OwnerRpcRouteResolver;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.kafka.KafkaRpcAdapter;
import group.zn.zero.rpc.kafka.KafkaRpcConsumerExecution;
import group.zn.zero.rpc.observer.RpcTransportObserver;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.rpc.security.RpcRequestAssertion;
import java.nio.file.Path;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.TimeUnit;

/** QA-only真实协议边界；复用原配置/安全装配，不作为业务开发入口。 @author zn */
public final class OwnerAcceptanceWire {
    private OwnerAcceptanceWire() { }

    /** 到精确原实例topic，不允许随机provider或静态回退。 */
    public static void main(final String[] args) {
        try {
            if (args.length != 2) throw new IllegalArgumentException("action mode required");
            var config = OwnerPrototypeSettings.load(Path.of(System.getenv("ZERO_OWNER_CONFIG_FILE")), args[1]);
            var lease = lease(config);
            var security = new OwnerPrototypeSecurity(config);
            String boot = UUID.randomUUID().toString().replace("-", "");
            var settings = OwnerPrototypeKafka.settings(config, boot);
            OwnerPrototypeKafka.prepare(config, List.of(settings.replyTopic()));
            try (var executors = ZeroRuntimeExecutors.remoteIo("owner-qa", Duration.ofSeconds(10));
                    var adapter = new KafkaRpcAdapter(settings, RpcTransportObserver.noop(),
                            KafkaRpcConsumerExecution.partitionOrdered(executors.remoteIoExecutor()),
                            executors.scheduledExecutor("rpc"))) {
                adapter.securityMetadataVerifier(security.verifier());
                if (args[0].equals("closed")) {
                    verify(adapter, settings.replyTopic(), config, security, lease,
                            new Case(lease, config.resource(), true, true, RpcErrorCode.TRANSPORT_UNAVAILABLE));
                    System.out.println("OWNER_QA_WIRE_CLOSED checks=1");
                } else if (args[0].equals("fences")) {
                    int checks = 0;
                    for (var test : cases(config.resource(), lease)) {
                        verify(adapter, settings.replyTopic(), config, security, lease, test); checks++;
                    }
                    System.out.println("OWNER_QA_WIRE_FENCES checks=" + checks);
                } else throw new IllegalArgumentException("unknown action");
            }
        } catch (Exception failure) {
            System.err.println("OWNER_QA_WIRE_FAILED " + failure.getClass().getSimpleName()); System.exit(1);
        }
    }

    private static List<Case> cases(final OwnershipResource resource, final OwnershipLease lease) {
        var different = new OwnershipResource(resource.resourceType(), resource.resourceId(), resource.generation() + 1);
        return List.of(
                new Case(new OwnershipLease(resource, new ProcessIncarnation("wrong-owner", lease.owner().incarnationId()),
                        lease.epoch(), lease.expiresAt()), resource, true, true, OwnershipErrorCode.WRONG_OWNER),
                new Case(new OwnershipLease(resource, new ProcessIncarnation(lease.owner().processId(), "wrong-incarnation"),
                        lease.epoch(), lease.expiresAt()), resource, true, true, OwnershipErrorCode.WRONG_OWNER),
                new Case(new OwnershipLease(resource, lease.owner(), lease.epoch() + 1, lease.expiresAt()),
                        resource, true, true, OwnershipErrorCode.STALE_FENCE),
                new Case(new OwnershipLease(different, lease.owner(), lease.epoch(), lease.expiresAt()),
                        different, true, true, OwnershipErrorCode.WRONG_OWNER),
                new Case(lease, resource, false, true, RpcErrorCode.INVALID_REQUEST),
                new Case(lease, resource, true, false, RpcErrorCode.INVALID_REQUEST));
    }

    private static void verify(final KafkaRpcAdapter adapter, final String reply,
            final OwnerPrototypeSettings config, final OwnerPrototypeSecurity security,
            final OwnershipLease original, final Case test) throws Exception {
        String trace = UUID.randomUUID().toString();
        SecurityContext context = security.context(trace);
        if (!test.permission()) context = new SecurityContext(context.subject(), context.authenticatedAt(), context.expiresAt(),
                context.transport(), context.peerAddress(), context.trustedSourceAddress(), trace, trace, Set.of("unrelated"), java.util.Map.of());
        var command = new OwnedStateCommand(test.resource(), "wire-" + trace, StateVersion.initial(), "must-not-commit");
        String topic = config.value("namespace") + ".request." + original.owner().processId() + "." + original.owner().incarnationId();
        String group = config.value("namespace") + ".group." + original.owner().processId() + "." + original.owner().incarnationId();
        var request = new RpcRequest(trace, reply, OwnerRpcRouteResolver.SERVICE, OwnerRpcRouteResolver.METHOD,
                trace, Instant.now().plusSeconds(5), RpcMode.REQUEST_RESPONSE, topic, group, config.resource().resourceId(),
                null, OwnerRpcCodec.encode(new OwnerRpcEnvelope(test.lease(), command)));
        var signed = test.signed() ? RpcRequestAssertion.sign(request, context, security.assertion()) : request;
        var response = adapter.request(signed).toCompletableFuture().get(8, TimeUnit.SECONDS);
        if (!response.errorCode().code().equals(test.expected().code())) throw new IllegalStateException("wire boundary rejected with unexpected code");
    }

    private static OwnershipLease lease(final OwnerPrototypeSettings config) throws Exception {
        try (var connection = OwnerAcceptanceProbe.source(config).getConnection();
                var statement = connection.prepareStatement("select process_id,incarnation_id,epoch,expires_at from "
                        + config.value("tablePrefix") + "_ownership_lease where resource_type=? and resource_id=? and generation=?")) {
            statement.setString(1, config.resource().resourceType()); statement.setString(2, config.resource().resourceId());
            statement.setLong(3, config.resource().generation());
            try (var result = statement.executeQuery()) {
                if (!result.next()) throw new IllegalStateException("test lease required");
                return new OwnershipLease(config.resource(), new ProcessIncarnation(result.getString(1), result.getString(2)),
                        result.getLong(3), result.getTimestamp(4).toInstant());
            }
        }
    }

    /** 有限协议变体，不接受任意命令/字段脚本。 */
    private record Case(OwnershipLease lease, OwnershipResource resource, boolean signed, boolean permission, ErrorCode expected) { }
}
''';

const _nacosDiscovery = r'''package group.zn.zero.ownership.prototype;

import group.zn.zero.discovery.ServiceInstance;
import group.zn.zero.discovery.nacos.NacosDiscoveryAdapter;
import group.zn.zero.discovery.nacos.NacosDiscoverySettings;
import group.zn.zero.discovery.nacos.NacosHealthUpdateMode;
import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.ownership.OwnershipException;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.ProcessIncarnation;
import group.zn.zero.ownership.rpc.OwnerRpcRouteResolver;
import group.zn.zero.rpc.discovery.NacosRpcMetadataMapper;
import group.zn.zero.rpc.discovery.RpcServiceInstance;
import group.zn.zero.rpc.discovery.RpcServiceQuery;
import group.zn.zero.rpc.discovery.ServiceDiscoveryRpcServiceResolver;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.Map;
import java.util.UUID;

/** QA-only专用注册；不覆盖实际provider，也不修改任何账户/权限。 @author zn */
public final class OwnerAcceptanceDiscovery {
    private OwnerAcceptanceDiscovery() { }

    /** 真实Nacos缺失/唯一/歧义/精确撤销；仅在本任务表族与namespace中创建QA资源。 */
    public static void main(final String[] args) {
        try {
            var config = OwnerPrototypeSettings.load(Path.of(System.getenv("ZERO_OWNER_CONFIG_FILE")), "nacos");
            var discovery = new NacosDiscoveryAdapter(settings(config));
            var duplicatePublisher = new NacosDiscoveryAdapter(settings(config));
            try (AutoCloseable closing = () -> {
                try { duplicatePublisher.stop(); } finally { discovery.stop(); }
            }) {
                discovery.start(); duplicatePublisher.start(); exercise(config, discovery, duplicatePublisher);
            }
        } catch (Exception failure) {
            System.err.println("OWNER_QA_DISCOVERY_FAILED " + failure.getClass().getSimpleName()); System.exit(1);
        }
    }

    private static NacosDiscoverySettings settings(final OwnerPrototypeSettings config) throws Exception {
        var values = OwnerPrototypeSettings.readProperties(Path.of(config.value("nacosPropertiesFile")));
        String password = Files.readString(Path.of(values.get("passwordFile")), StandardCharsets.UTF_8).strip();
        return new NacosDiscoverySettings(values.get("serverAddr"), values.get("namespace"), values.get("username"),
                password, "", "", config.value("namespace"), "DEFAULT", 3000, false,
                NacosHealthUpdateMode.REREGISTER, Map.of());
    }

    private static void exercise(final OwnerPrototypeSettings config, final NacosDiscoveryAdapter discovery,
            final NacosDiscoveryAdapter duplicatePublisher) throws Exception {
        String boot = UUID.randomUUID().toString().replace("-", "");
        var resource = new OwnershipResource(config.resource().resourceType(), "qa-discovery-" + boot, config.resource().generation());
        var database = new OwnerPrototypeDatabase(config);
        var process = new ProcessIncarnation("qa-discovery", boot);
        var lease = database.owners.acquire(resource, process, Duration.ofSeconds(30));
        String topic = config.value("namespace") + ".request.qa-discovery." + boot;
        try (AutoCloseable releasing = () -> {
            try { database.routes.withdraw(lease); } finally { database.owners.release(lease); }
        }) {
            database.routes.publish(lease, topic);
            var query = RpcServiceQuery.of(OwnerRpcRouteResolver.SERVICE, 1).withTransport("kafka")
                    .withGroupName(config.value("namespace"));
            var services = new ServiceDiscoveryRpcServiceResolver(discovery);
            var resolver = new OwnerRpcRouteResolver(database.routes, services, query);
            System.out.println("OWNER_QA_DISCOVERY_PHASE initial-missing");
            waitForCount(services, query, process, 0); rejected(resolver, resource);
            var logical = new RpcServiceInstance(OwnerRpcRouteResolver.SERVICE, 1, process.processId(), "kafka", topic,
                    config.value("namespace") + ".group.qa." + boot, "127.0.0.1", 0,
                    query.groupName(), boot, "qa", true, true, 1, Map.of(OwnerRpcRouteResolver.INCARNATION, boot));
            var metadata = NacosRpcMetadataMapper.toServiceInstance(logical).metadata();
            var first = instance(query, "qa-first-" + boot, boot, 6201, metadata);
            var second = instance(query, "qa-second-" + boot, boot, 6202, metadata);
            try {
                discovery.register(first);
                System.out.println("OWNER_QA_DISCOVERY_PHASE first-registered");
                waitForCount(services, query, process, 1);
                ensure(resolver.resolve(resource).provider().requestTopic().equals(topic));
                try {
                    // Nacos single register publishes one instance per client/service. A second live client
                    // represents the second real provider; re-registering through one client would replace it.
                    duplicatePublisher.register(second);
                    System.out.println("OWNER_QA_DISCOVERY_PHASE second-registered");
                    waitForCount(services, query, process, 2); rejected(resolver, resource);
                } finally { duplicatePublisher.unregister(second.serviceName(), second.groupName(), second.instanceId()); }
                waitForCount(services, query, process, 1);
                System.out.println("OWNER_QA_DISCOVERY_PHASE second-removed");
                ensure(resolver.resolve(resource).provider().requestTopic().equals(topic));
            } finally { discovery.unregister(first.serviceName(), first.groupName(), first.instanceId()); }
            waitForCount(services, query, process, 0); rejected(resolver, resource);
            System.out.println("OWNER_QA_DISCOVERY_PHASE all-removed");
        }
        System.out.println("OWNER_QA_DISCOVERY checks=5 exactRegistrationsRemoved=true");
    }

    private static ServiceInstance instance(final RpcServiceQuery query, final String physicalId,
            final String boot, final int port, final Map<String, String> metadata) {
        return new ServiceInstance(query.serviceName(), physicalId, "127.0.0.1", port, query.groupName(), boot,
                true, true, true, 1, 1, metadata);
    }

    private static void waitForCount(final ServiceDiscoveryRpcServiceResolver resolver, final RpcServiceQuery query,
            final ProcessIncarnation process, final int expected) throws Exception {
        long deadline = System.nanoTime() + Duration.ofSeconds(3).toNanos();
        while (true) {
            long count = resolver.snapshot(query).instances().stream().filter(instance ->
                    instance.instanceId().equals(process.processId())
                    && process.incarnationId().equals(instance.attributes().get(OwnerRpcRouteResolver.INCARNATION))).count();
            if (count == expected) return;
            if (System.nanoTime() >= deadline) {
                System.out.println("OWNER_QA_DISCOVERY_COUNT expected=" + expected + " actual=" + count);
                throw new IllegalStateException("Nacos registration visibility budget exceeded");
            }
            // Explicit bounded observation of naming propagation, never a business request retry.
            Thread.sleep(20);
        }
    }

    private static void rejected(final OwnerRpcRouteResolver resolver, final OwnershipResource resource) {
        try { resolver.resolve(resource); throw new IllegalStateException("ambiguous/missing owner incorrectly fell back"); }
        catch (OwnershipException failure) {
            if (failure.errorCode() != OwnershipErrorCode.ROUTE_UNAVAILABLE)
                System.out.println("OWNER_QA_DISCOVERY_CODE " + failure.errorCode().code());
            ensure(failure.errorCode() == OwnershipErrorCode.ROUTE_UNAVAILABLE);
        }
    }

    private static void ensure(final boolean condition) {
        if (!condition) throw new IllegalStateException("discovery QA assertion failed");
    }
}
''';
