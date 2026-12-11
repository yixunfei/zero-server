package group.zn.zero.ownership.prototype;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.ownership.CommitResult;
import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.ownership.ProcessIncarnation;
import group.zn.zero.ownership.rpc.OwnedStateCommand;
import group.zn.zero.ownership.rpc.OwnerLeaseSession;
import group.zn.zero.ownership.rpc.OwnerRpcClient;
import group.zn.zero.ownership.rpc.OwnerRpcCodec;
import group.zn.zero.ownership.rpc.OwnerRpcReceiver;
import group.zn.zero.ownership.rpc.OwnerRpcRouteResolver;
import group.zn.zero.ownership.rpc.StaticOwnerRpcRoutes;
import group.zn.zero.rpc.discovery.RpcServiceInstance;
import group.zn.zero.rpc.discovery.RpcServiceQuery;
import group.zn.zero.rpc.kafka.KafkaRpcAdapter;
import group.zn.zero.rpc.kafka.KafkaRpcConsumerExecution;
import group.zn.zero.rpc.observer.RpcTransportObserver;
import group.zn.zero.rpc.security.RpcRequestGate;
import group.zn.zero.runtime.bootstrap.PeriodicAsyncTask;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import group.zn.zero.security.SecurityContextBridge;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.UUID;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

/** 单资源原型组合根；显式持有网络/计时资源，目录资源由调用方拥有。 @author zn */
public final class OwnerPrototypeRuntime implements AutoCloseable {
    /** 外部配置快照。 */
    private final OwnerPrototypeSettings config;
    /** 此次启动的新进程代际。 */
    private final ProcessIncarnation process;
    /** 应用身份安全边界。 */
    private final OwnerPrototypeSecurity security;
    /** 独立受管执行器所有者。 */
    private final ZeroRuntimeExecutors executors;
    /** 关闭单次准入标记。 */
    private final AtomicBoolean closed = new AtomicBoolean();
    /** 恢复并发布权威路由后才开放 provider，失败或关闭立即撤销。 */
    private final AtomicBoolean accepting = new AtomicBoolean();
    /** 已取得传输，启动失败也统一释放。 */
    private KafkaRpcAdapter adapter;
    /** provider 接收器；caller 为 null。 */
    private OwnerRpcReceiver receiver;
    /** 共享请求绑定/验证/实际阶段名额；仅provider取得，由本组合根排空。 */
    private RpcRequestGate receivingGate;
    /** caller 命令入口；provider 为 null。 */
    private OwnerRpcClient client;
    /** 精确 RPC 注册所有权。 */
    private AutoCloseable binding;
    /** 精确发现注册所有权。 */
    private AutoCloseable published;
    /** 资源租约唯一生命周期 owner。 */
    private OwnerLeaseSession<String> lease;
    /** 续约计时任务唯一 owner。 */
    private PeriodicAsyncTask renewal;
    /** 恢复快照的版本，零代表无状态。 */
    private long restoredVersion;

    /**
     * 启动独立原型；仅组合根线程调用，执行实际 IO。失败回滚已取得资源。
     * @param config 已验证配置；不可空。
     * @param directory Nacos 组合注入目录，静态组合必须为空；由调用方关闭。
     * @throws RuntimeException 配置、依赖、所有权冲突或启动失败；清理异常附原异常。
     */
    public OwnerPrototypeRuntime(final OwnerPrototypeSettings config, final OwnerPrototypeDirectory directory) {
        this.config = Objects.requireNonNull(config);
        if (config.value("discovery").equals("static") != (directory == null)) throw OwnerPrototypeSettings.invalid();
        process = new ProcessIncarnation(config.value("processId"), UUID.randomUUID().toString().replace("-", ""));
        security = new OwnerPrototypeSecurity(config);
        executors = ZeroRuntimeExecutors.remoteIo("owner-prototype", Duration.ofSeconds(10));
        try { start(directory); }
        catch (RuntimeException | Error failure) {
            try { close(); } catch (RuntimeException | Error cleanup) { if (cleanup != failure) failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    private void start(final OwnerPrototypeDirectory directory) {
        var database = new OwnerPrototypeDatabase(config);
        var settings = OwnerPrototypeKafka.settings(config, process.incarnationId());
        String topic = config.value("namespace") + ".request." + process.processId() + "." + process.incarnationId();
        boolean provider = config.role().equals("provider");
        OwnerPrototypeKafka.prepare(config, provider ? List.of(topic, settings.replyTopic()) : List.of(settings.replyTopic()));
        adapter = new KafkaRpcAdapter(settings, RpcTransportObserver.noop(),
                KafkaRpcConsumerExecution.partitionOrdered(executors.remoteIoExecutor()), executors.scheduledExecutor("rpc"));
        adapter.securityMetadataVerifier(security.verifier());
        var query = RpcServiceQuery.of(OwnerRpcRouteResolver.SERVICE, 1).withTransport("kafka")
                .withGroupName(config.value("namespace"));
        if (provider) startProvider(database, directory, query, topic, settings.consumerGroupId());
        else {
            var resolver = directory == null
                    ? StaticOwnerRpcRoutes.create(database.routes, query, config.value("namespace"), config.processes())
                    : new OwnerRpcRouteResolver(database.routes, directory.resolver(), query);
            client = new OwnerRpcClient(resolver, adapter, settings.replyTopic(), config.requestTimeout(),
                    security.assertion(), executors.remoteIoExecutor(), 64);
        }
    }

    private void startProvider(final OwnerPrototypeDatabase database, final OwnerPrototypeDirectory directory,
            final RpcServiceQuery query, final String topic, final String group) {
        receiver = new OwnerRpcReceiver(process, config.resource(), topic, database.owners, database.states,
                request -> accepting.get() && security.authorized(request), executors.remoteIoExecutor(), 64);
        receivingGate = new RpcRequestGate(64, OwnerRpcCodec.MAX_BYTES, Set.of(config.value("allowedSubject")),
                security.verifier(), executors.remoteIoExecutor());
        var route = new RpcRequestGate.Route(OwnerRpcRouteResolver.SERVICE, OwnerRpcRouteResolver.METHOD,
                topic, group, config.value("namespace") + ".reply.caller.", OwnerPrototypeSecurity.PERMISSION);
        binding = adapter.registerScoped(route.service(), route.method(), topic, group,
                receivingGate.protect(route, (request, identity, remaining) -> SecurityContextBridge.with(identity,
                        () -> receiver.handle(request, remaining))));
        if (directory != null) {
            published = directory.register(new RpcServiceInstance(OwnerRpcRouteResolver.SERVICE, 1, process.processId(),
                    "kafka", topic, group, "127.0.0.1", 0, query.groupName(), "DEFAULT", "local", true, true, 1,
                    Map.of(OwnerRpcRouteResolver.INCARNATION, process.incarnationId())));
        }
        lease = new OwnerLeaseSession<>(database.owners, database.routes, database.states, config.resource(), process,
                topic, config.leaseDuration(), () -> stopReceiving());
        restoredVersion = lease.start(Boolean.parseBoolean(config.value("claim")))
                .map(snapshot -> snapshot.version().value()).orElse(0L);
        accepting.set(true);
        renewal = new PeriodicAsyncTask(executors, "owner-renewal", config.leaseDuration().dividedBy(3), () -> {
            if (!config.expiresAt().isAfter(Instant.now())) {
                stopReceiving(); throw ZeroException.of(OwnershipErrorCode.CLOSED);
            }
            lease.renew();
            return CompletableFuture.completedFuture(null);
        });
        renewal.start();
    }

    /** 发起已认证写命令；线程安全，异步；调用方副本取消不撤回业务。 */
    public CompletionStage<CommitResult<String>> commit(final OwnedStateCommand command) {
        return commit(command, config.requestTimeout());
    }

    /**
     * 在既有网络或Service期限内提交，调用方传入当前剩余预算而非完整配置值。
     * @param command 明确的资源、幂等键、CAS和状态值；不可空。
     * @param remainingBudget 上游剩余预算，零已过期、负数非法；不会放宽requestMillis。
     * @return 实际提交观察阶段；失败/取消仍可能结果未知，不自动重试。
     */
    public CompletionStage<CommitResult<String>> commit(final OwnedStateCommand command,
            final Duration remainingBudget) {
        if (client == null || !command.resource().equals(config.resource())) throw OwnerPrototypeSettings.invalid();
        String trace = UUID.randomUUID().toString();
        return SecurityContextBridge.with(security.context(trace), () -> client.commit(command, trace, remainingBudget));
    }

    /** @return 当前启动身份，不含秘密；线程安全。 */
    public ProcessIncarnation process() { return process; }
    /** @return 启动恢复状态版本；只供诊断，不代表后续最新版本。 */
    public long restoredVersion() { return restoredVersion; }

    /**
     * 停准入、停续约、排空、撤路由/释放租约、注销、关闭传输与执行器；同步组合根调用。
     * 幂等；异常聚合，不将超时或清理失败宣称业务回滚。
     */
    @Override public void close() {
        if (!closed.compareAndSet(false, true)) return;
        CompletionStage<Void> receiving = stopReceiving();
        CompletionStage<Void> sending = client == null ? CompletableFuture.completedStage(null) : client.stop();
        RuntimeException failure = cleanup(null, () -> { if (renewal != null) renewal.stop(); });
        failure = cleanup(failure, () -> receiving.toCompletableFuture().get(10, TimeUnit.SECONDS));
        failure = cleanup(failure, () -> sending.toCompletableFuture().get(10, TimeUnit.SECONDS));
        failure = cleanup(failure, lease);
        failure = cleanup(failure, published);
        failure = cleanup(failure, binding);
        failure = cleanup(failure, adapter);
        failure = cleanup(failure, executors);
        if (failure != null) throw failure;
    }

    private CompletionStage<Void> stopReceiving() {
        accepting.set(false);
        if (receivingGate != null) receivingGate.stop();
        var received = receiver == null ? CompletableFuture.<Void>completedStage(null) : receiver.stop();
        return receivingGate == null ? received : CompletableFuture.allOf(received.toCompletableFuture(),
                receivingGate.drained().toCompletableFuture()).minimalCompletionStage();
    }

    private static RuntimeException cleanup(final RuntimeException first, final AutoCloseable resource) {
        if (resource == null) return first;
        try { resource.close(); return first; }
        catch (Exception problem) {
            if (problem instanceof InterruptedException) Thread.currentThread().interrupt();
            RuntimeException next = problem instanceof RuntimeException runtime ? runtime
                    : ZeroException.of(OwnershipErrorCode.CLOSED, "owner resource close failed", problem);
            if (first == null) return next;
            if (first != next) first.addSuppressed(next);
            return first;
        }
    }
}
