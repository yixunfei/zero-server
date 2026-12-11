package group.zn.zero.rpc.query;

import group.zn.zero.rpc.RpcCallOptions;
import group.zn.zero.rpc.RpcCallContext;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.client.RpcClientFactory;
import group.zn.zero.rpc.common.RpcResult;
import group.zn.zero.rpc.kafka.KafkaRpcAdapter;
import group.zn.zero.rpc.kafka.KafkaRpcConsumerExecution;
import group.zn.zero.rpc.kafka.KafkaRpcSettings;
import group.zn.zero.rpc.observer.RpcTransportObserver;
import group.zn.zero.rpc.observer.RpcTransportSnapshot;
import group.zn.zero.rpc.server.RpcBoundService;
import group.zn.zero.rpc.server.RpcServiceBinder;
import group.zn.zero.rpc.spi.RpcHandler;
import group.zn.zero.rpc.spi.RpcHandlerRegistration;
import group.zn.zero.rpc.spi.RpcHandlerRegistry;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import group.zn.zero.security.SecurityContextBridge;
import java.time.Duration;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

/** Kafka 查询组合根；仅持有本实例资源，不改变通用传输实现。 @author zn */
public final class QueryRuntime implements AutoCloseable {
    /** 外部材料启动快照。 */
    private final QuerySettings config;
    /** 显式借用或按配置独占创建的追踪owner。 */
    private final QueryTracing tracing;
    /** 非null表示本runtime拥有追踪；只在配置显式选择时创建。 */
    private final group.zn.zero.log.InMemoryTraceExporter traceMemory;
    /** 受管线程所有者。 */
    private final ZeroRuntimeExecutors executors;
    /** 独占 transport。 */
    private final KafkaRpcAdapter adapter;
    /** 仅调用端显式启用，借用受管执行器；关闭先阻止后续尝试。 */
    private final group.zn.zero.rpc.client.RpcRetryExecutor retries;
    /** provider 的受限准入门。 */
    private final QueryGuard guard;
    /** provider 的精确绑定句柄，caller 为 null。 */
    private final RpcBoundService binding;
    /** caller 的 common 接口代理，provider 为 null。 */
    private final QueryService client;
    /** 关闭只执行一次；调用者关闭后停止准入。 */
    private final AtomicBoolean closed = new AtomicBoolean();
    /** 共享关闭顺序保留首次失败，重复调用仍可清理晚完成的自有追踪。 */
    private final group.zn.zero.runtime.bootstrap.CloseSequence closing;
    /** 自动诊断最多一次未完报告和一次终态报告，重复close不无限输出。 */
    private boolean traceReported;
    private boolean finalTraceReported;

    /**
     * 启动真实 Kafka 资源，调用者在组合根使用；初始化失败按逆序清理。
     * @param config 已校验外部配置，不可为空。
     * @throws RuntimeException 初始化失败；配置/传输异常绑定 RPC 错误码。
     */
    public QueryRuntime(final QuerySettings config) {
        this(config, config != null && config.role().equals("provider")
                ? request -> CompletableFuture.completedFuture(RpcResult.success(new EchoResponse(request.text()))) : null);
    }

    /**
     * 注入只读业务实现；provider 必须提供实现，caller 必须传 null，取得资源前验证。
     * 实现在受管 IO 域调用，须线程安全、快速返回非空异步阶段，不自行创建线程。
     * 实现及其借用资源仍由调用方拥有，应在本 runtime 关闭之后释放。
     * @param config 已校验外部配置，不可为空。
     * @param implementation provider 的 QueryService 实现；caller 为 null。
     * @throws RuntimeException 角色/实现不匹配或启动失败；已取得资源逆序回滚。
     */
    public QueryRuntime(final QuerySettings config, final QueryService implementation) {
        this(config, implementation, null);
    }

    /**
     * 可选追踪装配；null时按options决定是否创建有界内存观测，无后台线程。
     * @param config 已校验外部配置。
     * @param implementation provider业务实现，caller为null。
     * @param tracing 借用的观测owner；需关闭配置自动追踪，调用者在runtime之后关闭它。
     */
    public QueryRuntime(final QuerySettings config, final QueryService implementation, final QueryTracing tracing) {
        this.config = java.util.Objects.requireNonNull(config, "config");
        if (config.role().equals("provider") != (implementation != null)) throw QuerySettings.invalid();
        if (tracing != null && config.options().tracingEnabled()) throw QuerySettings.invalid();
        traceMemory = config.options().tracingEnabled()
                ? new group.zn.zero.log.InMemoryTraceExporter(config.options().traceRetainedSpans()) : null;
        this.tracing = traceMemory == null ? tracing : new QueryTracing(traceMemory,
                config.options().traceSamplePerMille(), config.options().traceMaxInflight(),
                Duration.ofMillis(config.options().closeMillis()));
        String instance = UUID.randomUUID().toString().replace("-", "");
        KafkaRpcSettings settings = config.kafka(instance);
        ZeroRuntimeExecutors createdExecutors = null;
        KafkaRpcAdapter created = null;
        group.zn.zero.rpc.client.RpcRetryExecutor createdRetries = null;
        guard = new QueryGuard(config.namespace(), config.allowedSubject(), config.options().maxInflight());
        try {
            QueryTopics.prepare(config, settings);
            createdExecutors = ZeroRuntimeExecutors.localPrototype("rpc-query", 1, Duration.ofMillis(config.options().closeMillis()));
            executors = createdExecutors;
            created = new KafkaRpcAdapter(settings, RpcTransportObserver.noop(),
                    KafkaRpcConsumerExecution.partitionOrdered(executors.remoteIoExecutor()),
                    executors.scheduledExecutor("query"));
            created.securityMetadataVerifier(config.verifier());
            adapter = created;
            if (config.role().equals("provider")) {
                retries = null;
                binding = new RpcServiceBinder(new GuardedRegistry(), QueryCodecs.create()).bind(QueryService.class, implementation);
                client = null;
            } else {
                binding = null;
                if (config.options().retryPolicy() != null) {
                    createdRetries = new group.zn.zero.rpc.client.RpcRetryExecutor(config.options().retryPolicy(),
                            config.options().maxInflight(), executors.remoteIoExecutor(), executors.scheduledExecutor("query"));
                }
                retries = createdRetries;
                client = new RpcClientFactory(adapter, QueryCodecs.create(),
                        RpcCallOptions.defaults().withReplyTopic(settings.replyTopic()),
                        new group.zn.zero.rpc.DefaultRpcCorrelationIdGenerator(adapter.name()), config.assertion(), retries)
                        .create(QueryService.class);
            }
        } catch (RuntimeException | Error failure) {
            if (createdRetries != null) {
                try { createdRetries.close(); }
                catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            }
            if (created != null) {
                try { created.close(); }
                catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            }
            if (createdExecutors != null) {
                try { createdExecutors.close(); }
                catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            }
            if (traceMemory != null) {
                try { this.tracing.close(); }
                catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            }
            throw failure;
        }
        closing = createCloseSequence();
    }

    /** 在成功装配后声明关闭顺序；此处不调用资源，不创建额外线程。 */
    private group.zn.zero.runtime.bootstrap.CloseSequence createCloseSequence() {
        var actions = new java.util.ArrayList<group.zn.zero.runtime.bootstrap.CloseSequence.Action>();
        actions.add(group.zn.zero.runtime.bootstrap.CloseSequence.once(() -> { if (retries != null) retries.close(); }));
        actions.add(group.zn.zero.runtime.bootstrap.CloseSequence.once(() -> {
            guard.stop();
            RuntimeException failure = awaitDrain();
            if (failure != null) throw failure;
        }));
        actions.add(group.zn.zero.runtime.bootstrap.CloseSequence.once(() -> { if (binding != null) binding.close(); }));
        actions.add(group.zn.zero.runtime.bootstrap.CloseSequence.once(adapter));
        actions.add(group.zn.zero.runtime.bootstrap.CloseSequence.once(executors));
        if (traceMemory != null) {
            actions.add(group.zn.zero.runtime.bootstrap.CloseSequence.repeatable(tracing));
            actions.add(group.zn.zero.runtime.bootstrap.CloseSequence.repeatable(this::reportTrace));
        }
        return new group.zn.zero.runtime.bootstrap.CloseSequence(
                actions.toArray(group.zn.zero.runtime.bootstrap.CloseSequence.Action[]::new));
    }

    /**
     * 发起只读逻辑查询，线程安全；默认单次，显式策略可安全重试，不改变业务状态。
     * @param text 受限 UTF-8 文本。
     * @return 可取消 future；超时/取消不证明远端未执行。
     * @throws RuntimeException 配置过期、输入错误或角色错误。
     */
    public CompletionStage<RpcResult<EchoResponse>> echo(final String text) {
        if (closed.get()) throw ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE, "query runtime closed", null);
        if (client == null) throw QuerySettings.invalid();
        if (tracing != null) return RpcCallContext.with(RpcCallContext.current()
                .withTimeoutMillis(config.options().requestTimeoutMillis()), () -> tracing.call(() -> SecurityContextBridge.with(
                config.context(RpcCallContext.current().resolveTraceId(RpcCallOptions.defaults())),
                () -> client.echo(new EchoRequest(text)))));
        String trace = UUID.randomUUID().toString();
        return SecurityContextBridge.with(config.context(trace), () -> RpcCallContext.with(
                RpcCallContext.empty().withTraceId(trace).withTimeoutMillis(config.options().requestTimeoutMillis()),
                () -> client.echo(new EchoRequest(text))));
    }

    /** @return 线程安全不可变快照，无 IO；不包含 payload 或安全材料。 */
    public RpcTransportSnapshot snapshot() { return adapter.snapshot(); }

    /** @return provider 实际业务在途数；caller 为零；不包含敏感信息。 */
    public int inFlight() { return guard.inFlight(); }

    /** @return 配置所选内存出口的有限快照；关闭后仍可读，借用/未选返回空。 */
    public java.util.List<group.zn.zero.log.SpanData> traceSpans() {
        return traceMemory == null ? java.util.List.of() : traceMemory.spans();
    }

    /** @return 内存容量淘汰计数；0不代表其它出口已完整收集。 */
    public long evictedTraceSpans() { return traceMemory == null ? 0 : traceMemory.evictedSpans(); }

    /** @return 观测实际资源快照；未选时为null，无资源获取。 */
    public QueryTracing.Snapshot traceSnapshot() { return tracing == null ? null : tracing.snapshot(); }

    /**
     * 停止准入，按配置排空provider业务，再关闭绑定/transport/线程及独占追踪。
     * caller 在途在 transport 关闭时失败，不等待远端；结果仍可能未知。
     * 只能由外部生命周期线程调用，不能从自身 handler/完成回调同步关闭。
     * @throws RuntimeException 任一关闭失败；仍尝试其余资源，不宣称业务回滚。
     */
    @Override public void close() {
        closed.set(true);
        closing.close();
    }

    /** 已选诊断出口才输出；记录和摘要均来自实际span生命周期，不输出业务信息。 */
    private void reportTrace() {
        var snapshot = tracing.snapshot();
        boolean complete = snapshot.active() == 0 && snapshot.export().delegateClosed();
        if (complete ? finalTraceReported : traceReported) return;
        traceReported = true;
        if (complete) finalTraceReported = true;
        QueryTraceDiagnostics.write(System.err, config.role(), traceMemory.spans(), snapshot, traceMemory.evictedSpans(), complete);
    }

    private RuntimeException awaitDrain() {
        try { guard.drained().toCompletableFuture().get(config.options().drainMillis(), TimeUnit.MILLISECONDS); return null; }
        catch (InterruptedException failure) {
            Thread.currentThread().interrupt();
            return ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE, "query drain interrupted; result unknown", failure);
        } catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException failure) {
            return ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE, "query drain failed; result unknown", failure);
        }
    }

    /** binder 精确注册时安装权限门，不为该 profile 暴露裸 handler 注册。 */
    private final class GuardedRegistry implements RpcHandlerRegistry {
        /** 委托 scoped 所有权，包装只作用于本绑定。 */
        @Override public RpcHandlerRegistration registerScoped(final String service, final String method,
                final String topic, final String group, final RpcHandler handler) {
            return adapter.registerScoped(service, method, topic, group,
                    guard.protect(tracing == null ? handler : tracing.protect(handler)));
        }
        /** 裸注册不是本组合根能力，拒绝而不部分修改。 */
        @Override public void register(final String service, final String method, final RpcHandler handler) {
            throw QuerySettings.invalid();
        }
        /** 裸注销不是本组合根能力，拒绝而不部分修改。 */
        @Override public void unregister(final String service, final String method) { throw QuerySettings.invalid(); }
    }
}
