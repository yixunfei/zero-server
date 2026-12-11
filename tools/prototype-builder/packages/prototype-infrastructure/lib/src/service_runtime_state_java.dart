import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

String serviceStateResourceId(
    String projectId, DataScope scope, String domain) {
  final projectKey = sha256.convert(utf8.encode(projectId));
  return 'scope:$projectKey:${scope.namespace}:$domain';
}

/// 只生成所选状态域的组合声明；提交、fencing、连接池和租约复用框架。
String serviceStateRuntimeJava(ServiceAssemblyPlan plan,
    {required String projectId}) {
  final scoped = plan.stateScopes.isNotEmpty;
  final declarations = plan.stateDomains.map((domain) {
    final scope = plan.stateScopes[domain.id];
    final resource = scope == null
        ? domain.id
        : serviceStateResourceId(projectId, scope, domain.id);
    final resourceArgument = scoped ? ', ${jsonEncode(resource)}' : '';
    return 'new Domain(${jsonEncode(domain.id)}, ${jsonEncode(domain.owner)}, ${domain.generation}L$resourceArgument)';
  }).join(',\n        ');
  return _runtime
      .replaceAll('@DOMAINS@', declarations)
      .replaceAll('@RESOURCE_FIELD@', scoped ? ', String resourceId' : '')
      .replaceAll('@RESOURCE_CONSTRUCTOR@', scoped ? _scopedResource : ' { }')
      .replaceAll(
          '@RESOURCE_USE@',
          scoped
              ? 'domain.resource()'
              : 'new OwnershipResource("service-state", domain.id(), domain.generation())')
      .replaceAll(
          '@OWNER_ENDPOINT@',
          plan.calls.any((call) =>
                  call.stateDomainRef != null &&
                  call.transport == ServiceCallTransport.kafka)
              ? '''ServiceCallRuntime.links().stream().anyMatch(link -> link.remote() && link.stateDomainRef() != null && link.target().equals(id))
                    ? group.zn.zero.ownership.rpc.StaticOwnerRpcRoutes.serviceEndpoint(ServiceRemoteRuntime.NAMESPACE, id, process).requestTopic()
                    : "local-service:" + id + ":" + process.incarnationId()'''
              : '"local-service:" + id + ":" + process.incarnationId()');
}

const _scopedResource = r''' {
        OwnershipResource resource() {
            return new OwnershipResource("service-state", resourceId, generation);
        }
    }''';

String serviceStateJava({required bool typed}) =>
    _stateJava.replaceAll('@TYPED_BINDING@', typed ? _typedBinding : '');

const _typedBinding = r'''
    /** Typed skeletons remain runnable and reject calls until an explicit domain rule is bound. */
    synchronized ServiceBusiness typedBusiness() {
        bindingSealed = true;
        if (boundBusiness != null) return boundBusiness;
        return ServiceBusiness.asynchronous((subject, request, context) ->
                java.util.concurrent.CompletableFuture.completedStage(ServiceJson.error("STATE_RULES_REQUIRED")));
    }
''';

const _stateJava = r'''package group.zn.zero.prototype;

import group.zn.zero.ownership.CapacityBudget;
import group.zn.zero.ownership.CapacityRejectedException;
import group.zn.zero.ownership.CommitResult;
import group.zn.zero.ownership.OwnedStateService;
import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.ownership.OwnershipException;
import group.zn.zero.ownership.rpc.OwnerLeaseSession;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.atomic.AtomicBoolean;

/** 固定状态域的借用入口；连接、租约和关闭均由生成组合根持有。 @author zn */
public final class ServiceState {
    private final OwnedStateService business;
    private final OwnerLeaseSession<OwnedStateService.CommittedState> lease;
    private final CapacityBudget capacity;
    private final AtomicBoolean writable;
    private final Set<String> subjects;
    private ServiceBusiness boundBusiness;
    private boolean bindingSealed;

    ServiceState(final OwnedStateService business,
            final OwnerLeaseSession<OwnedStateService.CommittedState> lease,
            final CapacityBudget capacity, final AtomicBoolean writable, final Set<String> subjects) {
        this.business = business; this.lease = lease; this.capacity = capacity;
        this.writable = writable; this.subjects = Set.copyOf(subjects);
    }

    /**
     * 在业务工厂中为此域注册一次纯Mutation；跨进程绑定只调用此适配器，不调用任意业务写入。
     * 返回同一本地适配器，可作为工厂结果；多域可各自bind，远程分派由固定链路决定。
     * 重复注册或根开始发布后注册拒绝；不取得资源，Mutation仍须线程安全且无外部副作用。
     */
    public synchronized ServiceBusiness bind(final Set<String> actions, final OwnedStateService.Mutation mutation) {
        if (bindingSealed || boundBusiness != null) throw new IllegalStateException("state business already bound or sealed");
        boundBusiness = business(actions, mutation); return boundBusiness;
    }

    /** 组合根在工厂结束后冻结；只针对实际选中的绑定要求业务实现。 */
    synchronized ServiceBusiness requiredBusiness() {
        bindingSealed = true;
        if (boundBusiness == null) throw new IllegalStateException("state call requires resources.state(domain).bind(actions, mutation) in business factory");
        return boundBusiness;
    }
@TYPED_BINDING@
    /**
     * 最小框架协议适配：业务只声明允许的action与纯Mutation，不必拼装provider或收据JSON。
     * request严格五字段：operation(commit/receipt)、action、requestId、expectedVersion(十进制字符串)、input。
     * 本服务已认证主体可调用所声明action；更细的业务权限须在Mutation中拒绝，查询仍绑定原主体/意图。
     * 返回COMMITTED/REPLAYED/UNOBSERVED，响应错误保留机器码和查询责任；不自动重发或降级。
     */
    public ServiceBusiness business(final Set<String> allowedActions, final OwnedStateService.Mutation mutation) {
        var actions = Set.copyOf(allowedActions); java.util.Objects.requireNonNull(mutation);
        if (actions.isEmpty() || actions.size() > 256 || actions.stream().anyMatch(value -> value.isBlank() || value.length() > 96)) {
            throw new IllegalArgumentException("invalid state actions");
        }
        return ServiceBusiness.asynchronous((subject, request, context) -> {
            com.google.gson.JsonObject response;
            try {
                var intent = ServiceStateProtocol.intent(subject, request);
                String operation = ServiceJson.string(request, "operation");
                if (!actions.contains(intent.operation())) throw new IllegalArgumentException("state action not allowed");
                Optional<CommitResult<String>> result = switch (operation) {
                    case "commit" -> Optional.of(execute(intent, context, mutation));
                    case "receipt" -> lookup(intent, context);
                    default -> throw new IllegalArgumentException("state operation not allowed");
                };
                response = ServiceStateProtocol.response(result);
            } catch (group.zn.zero.ownership.OwnershipException failure) {
                response = ServiceStateProtocol.failure(failure);
            } catch (IllegalArgumentException failure) {
                response = ServiceJson.error("INVALID_OR_UNAUTHORIZED_REQUEST");
            }
            return java.util.concurrent.CompletableFuture.completedFuture(response);
        });
    }

    /**
     * 在原请求剩余期限内提交一次，不自动重试。intent.subject须来自本次入口的可信主体。
     * 业务负责操作权限与纯Mutation；不能IO或执行外部副作用。结果未知时保留完整原意图查询。
     * 同步provider只在受管业务/IO域调用，不得在Netty事件线程调用。
     */
    public CommitResult<String> execute(final OwnedStateService.Intent intent,
            final ServiceCallContext context, final OwnedStateService.Mutation mutation) {
        authorize(intent); context.requireRemaining();
        if (!writable.get()) throw new OwnershipException(OwnershipErrorCode.STALE_FENCE, "state owner is not writable");
        try (var permit = permit()) {
            if (!writable.get()) throw new OwnershipException(OwnershipErrorCode.STALE_FENCE, "state owner is not writable");
            var current = fence();
            var requested = context.stateFence();
            if (requested != null && (!requested.resource().equals(current.resource())
                    || !requested.owner().equals(current.owner()))) {
                throw new OwnershipException(OwnershipErrorCode.WRONG_OWNER, "request is bound to a different state owner");
            }
            if (requested != null && requested.epoch() != current.epoch()) {
                throw new OwnershipException(OwnershipErrorCode.STALE_FENCE, "request carries a different ownership epoch");
            }
            // 本地直接入口使用当前租约；远程请求必须保留路由时的原快照到实际提交，不自动刷新。
            return business.execute(requested == null ? current : requested, intent, mutation, context::remainingNanos);
        }
    }

    /** 同进程固定域调用在入队前捕获原快照；只读内存，不刷新或取得租约。 */
    group.zn.zero.ownership.OwnershipLease fence() {
        if (!writable.get()) throw new OwnershipException(OwnershipErrorCode.STALE_FENCE, "state owner is not writable");
        try { return lease.currentLease(); }
        catch (IllegalStateException inactive) {
            throw new OwnershipException(OwnershipErrorCode.STALE_FENCE, "state owner is not ready or has stopped", inactive);
        }
    }

    /** 组合根最后发布；先设置候选准入，currentLease在发布成功前仍拒绝任何写入。 */
    synchronized void publish() {
        bindingSealed = true;
        writable.set(true);
        lease.publish();
    }

    /**
     * 只查询原意图收据，失租后仍可查询；空表示未观察到，不证明未执行，不触发重发。
     * 异常同样不转换为空或内存结果；关闭期间停止新查询并等待真实IO。
     */
    public Optional<CommitResult<String>> lookup(final OwnedStateService.Intent intent, final ServiceCallContext context) {
        authorize(intent); context.requireRemaining();
        try (var permit = permit()) {
            var result = business.lookup(intent); context.requireRemaining(); return result;
        }
    }

    private void authorize(final OwnedStateService.Intent intent) {
        if (!subjects.contains(intent.subject())) throw new IllegalArgumentException("state subject is not allowed");
    }

    private CapacityBudget.Permit permit() {
        try {
            return capacity.tryAcquire().orElseThrow(() -> new OwnershipException(
                    OwnershipErrorCode.OVERLOADED, "state operation capacity exceeded"));
        } catch (CapacityRejectedException closed) {
            throw new OwnershipException(OwnershipErrorCode.CLOSED, "state operations are draining or closed", closed);
        }
    }
}
''';

const _runtime = r'''package group.zn.zero.prototype;

import com.zaxxer.hikari.HikariDataSource;
import group.zn.zero.data.postgresql.PostgresqlDriverSettings;
import group.zn.zero.data.postgresql.PostgresqlPool;
import group.zn.zero.ownership.CapacityBudget;
import group.zn.zero.ownership.OwnedStateService;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.ProcessIncarnation;
import group.zn.zero.ownership.postgresql.OwnedStatePayloadCodec;
import group.zn.zero.ownership.postgresql.PostgresqlFencedStateStore;
import group.zn.zero.ownership.postgresql.PostgresqlOwnershipDatabase;
import group.zn.zero.ownership.postgresql.PostgresqlOwnershipRouter;
import group.zn.zero.ownership.postgresql.PostgresqlOwnershipStore;
import group.zn.zero.ownership.rpc.OwnerLeaseSession;
import group.zn.zero.runtime.bootstrap.PeriodicAsyncTask;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Properties;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

/** 所选服务的持久状态生命周期；没有状态域的服务不取得池、租约或维护任务。 @author zn */
final class ServiceStateRuntime implements AutoCloseable {
    record Domain(String id, String owner, long generation@RESOURCE_FIELD@)@RESOURCE_CONSTRUCTOR@
    static final List<Domain> DOMAINS = List.of(@DOMAINS@);
    record Prepared(PostgresqlDriverSettings driver, String prefix, int connections, int timeoutMillis,
            int leaseMillis, int maxInflight, int drainMillis, OwnedStateService.Limits limits,
            group.zn.zero.ownership.postgresql.PostgresqlStateStorageLimits storageLimits) { }
    private final Map<String, Owner> owners = new LinkedHashMap<>();

    /** 材料仅包含连接属性；不从系统属性/环境隐式读取，不在异常中带原内容。 */
    static Map<String, Prepared> prepare(final List<ServiceSpec> selected, final ServiceSettings settings) throws IOException {
        var result = new LinkedHashMap<String, Prepared>();
        for (var service : selected) {
            if (service.stateDomains().isEmpty()) continue;
            var expected = DOMAINS.stream().filter(domain -> domain.owner().equals(service.id()))
                    .map(Domain::id).collect(java.util.stream.Collectors.toSet());
            if (!service.stateDomains().equals(expected)) throw new IllegalArgumentException("state selection differs from generated ownership");
            String path = service.id() + ".runtime.state.";
            var limits = new OwnedStateService.Limits(settings.number(path + "inputBytes"),
                    settings.number(path + "stateBytes"), settings.number(path + "responseBytes"));
            var storageLimits = new group.zn.zero.ownership.postgresql.PostgresqlStateStorageLimits(
                    settings.number(path + "storageRecords"), settings.number(path + "receiptRecords"), settings.number(path + "storageBytes"));
            var driver = driver(settings.text(service.id() + ".state.credentialsFile"));
            String prefix = driver.tableName();
            PostgresqlPool.validateBounded(driver, settings.number(path + "maxConnections"),
                    Duration.ofMillis(settings.number(path + "databaseTimeoutMillis")));
            result.put(service.id(), new Prepared(driver, prefix, settings.number(path + "maxConnections"),
                    settings.number(path + "databaseTimeoutMillis"), settings.number(path + "leaseMillis"),
                    settings.number(path + "maxInflight"), settings.number(service.id() + ".runtime.network.drainMillis"), limits, storageLimits));
        }
        return Map.copyOf(result);
    }

    /** 写owner和只读查询共同使用严格材料预检；不创建池，也不打印原连接内容。 */
    static PostgresqlDriverSettings driver(final String file) throws IOException {
        var material = material(file);
        String prefix = material.getProperty("tablePrefix");
        if (!prefix.matches("[A-Za-z][A-Za-z0-9_]{0,39}")) throw new IllegalArgumentException("invalid state table prefix");
        var driver = new PostgresqlDriverSettings(material.getProperty("jdbcUrl"), material.getProperty("username"),
                material.getProperty("password"), prefix);
        if (driver.password().isBlank() || org.postgresql.Driver.parseURL(driver.jdbcUrl(), new Properties()) == null) {
            throw new IllegalArgumentException("invalid state database material");
        }
        return driver;
    }

    private static Properties material(final String file) throws IOException {
        var result = new UniqueProperties();
        try (var input = Files.newInputStream(Path.of(file))) {
            byte[] bytes = ServiceSettings.readExternalInput(input, 65536, "state material budget exceeded");
            try { result.load(new java.io.ByteArrayInputStream(bytes)); }
            finally { java.util.Arrays.fill(bytes, (byte) 0); }
        }
        if (!result.stringPropertyNames().equals(Set.of("jdbcUrl", "username", "password", "tablePrefix"))) {
            throw new IllegalArgumentException("state material requires exactly jdbcUrl, username, password, tablePrefix");
        }
        return result;
    }

    private static final class UniqueProperties extends Properties {
        @Override public synchronized Object put(final Object key, final Object value) {
            if (containsKey(key)) throw new IllegalArgumentException("duplicate state material key");
            return super.put(key, value);
        }
    }

    ServiceStateRuntime(final Map<String, Prepared> prepared, final Map<String, ZeroRuntimeExecutors> executors,
            final Map<String, ServiceCredentials> credentials, final Map<String, ServiceProcesses.Startup> startups) {
        try {
            for (var entry : prepared.entrySet()) {
                var owner = new Owner(entry.getKey(), entry.getValue()); owners.put(entry.getKey(), owner);
                owner.start(executors.get(entry.getKey()), credentials.get(entry.getKey()).subjects(), startups.get(entry.getKey()));
            }
        } catch (RuntimeException | Error failure) {
            try { close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    Map<String, ServiceState> forService(final String id) {
        var owner = owners.get(id); return owner == null ? Map.of() : Map.copyOf(owner.states);
    }

    /** 业务和接收入口都就绪后才使路由可见；失败由外层根回滚全部已取得资源。 */
    void publish() {
        for (var owner : owners.values()) for (var state : owner.states.values()) state.publish();
    }

    /** 停止全部新业务和续约；各服务从同一时刻计排空，不因前一服务等待而续期。 */
    void seal() {
        long now = System.nanoTime();
        for (var owner : owners.values()) owner.seal(now);
    }

    @Override public void close() {
        seal(); RuntimeException failure = null;
        for (var owner : new ArrayList<>(owners.values()).reversed()) {
            try { owner.close(); } catch (RuntimeException cause) {
                if (failure == null) failure = cause; else failure.addSuppressed(cause);
            }
        }
        if (failure != null) throw failure;
    }

    private static final class Owner implements AutoCloseable {
        private final String id;
        private final Prepared config;
        private final CapacityBudget capacity;
        private final Map<String, ServiceState> states = new LinkedHashMap<>();
        private final List<OwnerLeaseSession<OwnedStateService.CommittedState>> leases = new ArrayList<>();
        private final List<PeriodicAsyncTask> renewals = new ArrayList<>();
        private final List<CompletionStage<Void>> pending = new ArrayList<>();
        private final AtomicBoolean maintaining = new AtomicBoolean(true);
        private HikariDataSource pool;
        private Long deadline;
        private boolean closed;
        private RuntimeException closeFailure;

        Owner(final String id, final Prepared config) {
            this.id = id; this.config = config; capacity = new CapacityBudget(config.maxInflight(), 0);
        }

        void start(final ZeroRuntimeExecutors executors, final Set<String> subjects, final ServiceProcesses.Startup startup) {
            pool = PostgresqlPool.createBounded(config.driver(), config.connections(), Duration.ofMillis(config.timeoutMillis()));
            var database = new PostgresqlOwnershipDatabase(pool, config.prefix(), config.storageLimits());
            var store = new PostgresqlOwnershipStore(database);
            var router = new PostgresqlOwnershipRouter(database);
            var data = new PostgresqlFencedStateStore<>(database, new OwnedStatePayloadCodec(config.limits()));
            var process = new ProcessIncarnation(startup.processId(), startup.incarnationId());
            String endpoint = @OWNER_ENDPOINT@;
            for (var domain : DOMAINS) {
                if (!domain.owner().equals(id)) continue;
                var resource = @RESOURCE_USE@;
                var writable = new AtomicBoolean();
                var lease = new OwnerLeaseSession<>(store, router, data, resource, process,
                        endpoint, Duration.ofMillis(config.leaseMillis()),
                        () -> writable.set(false));
                leases.add(lease); lease.prepare(false);
                states.put(domain.id(), new ServiceState(new OwnedStateService(resource, process, store, data, config.limits()),
                        lease, capacity, writable, subjects));
                var renewal = new PeriodicAsyncTask(executors, "state-" + domain.id(),
                        Duration.ofMillis(config.leaseMillis()).dividedBy(3), () -> {
                            if (maintaining.get()) lease.renew();
                            return CompletableFuture.completedFuture(null);
                        });
                renewals.add(renewal); renewal.start();
            }
        }

        void seal(final long now) {
            if (deadline != null) return;
            deadline = now + TimeUnit.MILLISECONDS.toNanos(config.drainMillis());
            maintaining.set(false);
            capacity.drain();
            for (var renewal : renewals) pending.add(renewal.quiesce());
        }

        @Override public void close() {
            if (closed) { if (closeFailure != null) throw closeFailure; return; }
            closed = true; seal(System.nanoTime());
            try {
                if (!capacity.awaitDrained(Duration.ofNanos(Math.max(0, deadline - System.nanoTime())))) {
                    throw new IllegalStateException("state operations remain after drain deadline; outcome unknown");
                }
                for (var stage : pending) stage.toCompletableFuture().get(Math.max(0, deadline - System.nanoTime()), TimeUnit.NANOSECONDS);
            } catch (InterruptedException failure) {
                Thread.currentThread().interrupt(); record(new IllegalStateException("state drain interrupted", failure));
            } catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException | RuntimeException failure) {
                record(new IllegalStateException("state drain failed", failure));
            }
            // 不能在原截止已耗尽时调用stop重新等待每个维护任务；quiesce已取消timer，借用执行域随后关闭。
            for (int index = 0; index < renewals.size(); index++) {
                if (pending.get(index).toCompletableFuture().isDone()) {
                    try { renewals.get(index).stop(); } catch (RuntimeException failure) { record(failure); }
                }
            }
            for (var lease : leases.reversed()) {
                try { lease.close(); } catch (RuntimeException failure) { record(failure); }
            }
            capacity.close();
            if (pool != null) { try { pool.close(); } catch (RuntimeException failure) { record(failure); } }
            if (closeFailure != null) throw closeFailure;
        }

        private void record(final RuntimeException failure) {
            if (closeFailure == null) closeFailure = failure; else closeFailure.addSuppressed(failure);
        }
    }
}
''';
