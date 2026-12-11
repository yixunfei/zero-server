package group.zn.zero.rpc.kafka;

import group.zn.zero.core.error.ErrorCode;
import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.RpcResponse;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.observer.RpcTransportEvent;
import group.zn.zero.rpc.observer.RpcTransportEventType;
import group.zn.zero.rpc.observer.RpcTransportObserver;
import group.zn.zero.rpc.observer.RpcTransportSnapshot;
import group.zn.zero.rpc.security.RpcRequestAssertion;
import group.zn.zero.rpc.spi.RpcHandler;
import group.zn.zero.rpc.spi.RpcHandlerRegistration;
import group.zn.zero.rpc.spi.RpcHandlerRegistry;
import group.zn.zero.rpc.spi.RpcRoute;
import group.zn.zero.rpc.spi.RpcTransport;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityMetadataSnapshot;
import group.zn.zero.security.SecurityMetadataVerifier;
import java.time.Duration;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ConcurrentMap;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;

/**
 * Kafka RPC 适配器。
 *
 * <p>请求和单向发布分别使用 request 与 oneway。
 * 组合根显式装配回复路径后才能把请求完成解释为业务应答，单向发布只提供自身的投递语义。</p>
 *
 * @author zn
 */
public final class KafkaRpcAdapter implements RpcTransport, RpcHandlerRegistry, AutoCloseable {

    /**
     * Kafka RPC adapter 内部异常日志器。
     */
    private static final System.Logger LOGGER = System.getLogger(KafkaRpcAdapter.class.getName());

    /**
     * Kafka RPC 配置。
     */
    private final KafkaRpcSettings settings;

    /**
     * Kafka RPC 消息网关。
     */
    private final KafkaRpcMessageGateway gateway;

    /**
     * RPC 传输观测器。
     */
    private final RpcTransportObserver observer;
    /** 接收端验证器；未配置时拒绝请求。 */
    private volatile SecurityMetadataVerifier securityMetadataVerifier = SecurityMetadataVerifier.failClosed();
    /** 只在组合根声明永久退役的独占请求主题时启用。 */
    private volatile KafkaRpcRequestDrain exclusiveRequestDrain;

    /**
     * topic 解析器。
     */
    private final KafkaRpcTopicResolver topicResolver;

    /**
     * envelope 编解码器。
     */
    private final KafkaRpcEnvelopeCodec envelopeCodec = new KafkaRpcEnvelopeCodec();

    /**
     * pending 请求表，仅请求响应适配器持有。
     */
    private final KafkaRpcPendingRequests pendingRequests;
    private final boolean onewayOnly;

    /**
     * RPC handler 映射表。
     */
    private final ConcurrentMap<RpcRoute, RpcHandler> handlers = new ConcurrentHashMap<>();

    /**
     * request 订阅引用计数。
     */
    private final ConcurrentMap<RequestSubscription, AtomicInteger> requestSubscriptionReferences =
            new ConcurrentHashMap<>();

    /**
     * RPC 路由到 request 订阅的映射。
     */
    private final ConcurrentMap<RpcRoute, RequestSubscription> requestSubscriptionsByRoute =
            new ConcurrentHashMap<>();

    /** 发布订阅的回调绑定实际 topic/group，生命周期由注册监视器独占。 */
    private final Map<RequestSubscription, KafkaRpcMessageListener> publicationListeners = new LinkedHashMap<>();

    /** handler/request subscription 注册事务与 close 的线性化监视器；不进入 RPC 消息热路径。 */
    private final Object registrationLifecycleMonitor = new Object();

    /**
     * 已订阅 reply topic 集合。
     */
    private final Set<String> replyTopics = ConcurrentHashMap.newKeySet();

    /**
     * 是否已经关闭。
     */
    private final AtomicBoolean closed = new AtomicBoolean();

    /**
     * request/response 发送成功次数。
     */
    private final AtomicLong requestSentCount = new AtomicLong();

    /**
     * oneway 发送成功次数。
     */
    private final AtomicLong onewaySentCount = new AtomicLong();

    /**
     * 收到请求次数。
     */
    private final AtomicLong requestReceivedCount = new AtomicLong();

    /**
     * 消费端拒绝请求次数。
     */
    private final AtomicLong requestRejectedCount = new AtomicLong();

    /**
     * 响应发送成功次数。
     */
    private final AtomicLong responseSentCount = new AtomicLong();

    /**
     * 发送失败次数。
     */
    private final AtomicLong sendFailureCount = new AtomicLong();

    /**
     * consumer 重启尝试次数。
     */
    private final AtomicLong consumerRestartCount = new AtomicLong();

    /**
     * 最近一次发送失败。
     */
    private volatile Throwable lastSendFailure;
    /** 单个响应的有限重试计数；超过上限后终止该消息，避免 replyTopic 配置错误导致无限重投。 */
    private final ConcurrentMap<String, AtomicInteger> responseSendFailures = new ConcurrentHashMap<>();
    /** 响应发送失败后允许的重投次数。 */
    private static final int MAX_RESPONSE_SEND_FAILURES = 3;

    /**
     * request topic 消息监听器。
     */
    private final KafkaRpcMessageListener requestListener = new KafkaRpcMessageListener() {
        @Override
        public void onMessage(final KafkaRpcMessage message) {
            onRequestMessage(message);
        }

        @Override
        public CompletionStage<Void> onMessageAsync(final KafkaRpcMessage message) {
            return onRequestMessageAsync(message);
        }
    };

    /**
     * reply topic 消息监听器。
     */
    private final KafkaRpcMessageListener replyListener = this::onReplyMessage;

    /**
     * 创建 Kafka RPC 适配器。
     *
     * @param settings Kafka RPC 配置；不可为空。
     * @throws NullPointerException 当配置为空时抛出。
     * @throws ZeroException 当 Kafka producer 创建失败时抛出。
     */
    public KafkaRpcAdapter(final KafkaRpcSettings settings, final java.util.concurrent.ScheduledExecutorService timer) {
        this(settings, RpcTransportObserver.noop(), KafkaRpcConsumerExecution.compatibilityDefault(), timer);
    }

    /**
     * 创建 Kafka RPC 适配器。
     *
     * @param settings Kafka RPC 配置；不可为空。
     * @param observer RPC 传输观测器；不可为空。
     * @throws NullPointerException 当任一参数为空时抛出。
     * @throws ZeroException 当 Kafka producer 创建失败时抛出。
     */
    @Deprecated
    public KafkaRpcAdapter(final KafkaRpcSettings settings, final RpcTransportObserver observer, final java.util.concurrent.ScheduledExecutorService timer) {
        this(settings, observer, KafkaRpcConsumerExecution.compatibilityDefault(), timer);
    }

    /**
     * 创建使用显式 consumer 业务执行策略的 Kafka RPC 适配器。
     *
     * @param settings Kafka RPC 配置；不可为空。
     * @param observer RPC 传输观测器；不可为空。
     * @param consumerExecution 监听器业务执行策略；不可为空，生产必须使用受管非内联执行器。
     * @param timer 超时清理计时器；不可为空。
     */
    public KafkaRpcAdapter(
            final KafkaRpcSettings settings,
            final RpcTransportObserver observer,
            final KafkaRpcConsumerExecution consumerExecution,
            final java.util.concurrent.ScheduledExecutorService timer) {
        this(settings, null, observer, consumerExecution, timer);
    }

    /**
     * 创建仅单向投递的适配器。使用相同 Kafka 网关和线格式，不取得回复订阅或等待响应的计时器。
     * @param settings Kafka 配置，不可为空。
     * @param observer 传输观测器，不可为空。
     * @param consumerExecution 受管消费者执行策略，不可为空。
     * @return 单向适配器，调用方负责关闭。
     */
    public static KafkaRpcAdapter onewayOnly(final KafkaRpcSettings settings, final RpcTransportObserver observer,
            final KafkaRpcConsumerExecution consumerExecution) {
        return new KafkaRpcAdapter(settings, null, observer, consumerExecution, null, true);
    }

    /**
     * 创建 Kafka RPC 适配器。
     *
     * @param settings Kafka RPC 配置；不可为空。
     * @param gateway Kafka RPC 消息网关；可为空，为空时创建 Apache Kafka gateway。
     * @throws NullPointerException 当配置为空时抛出。
     */
    KafkaRpcAdapter(final KafkaRpcSettings settings, final KafkaRpcMessageGateway gateway, final java.util.concurrent.ScheduledExecutorService timer) {
        this(settings, gateway, RpcTransportObserver.noop(), KafkaRpcConsumerExecution.compatibilityDefault(), timer);
    }

    /**
     * 创建 Kafka RPC 适配器。
     *
     * @param settings Kafka RPC 配置；不可为空。
     * @param gateway Kafka RPC 消息网关；可为空，为空时创建 Apache Kafka gateway。
     * @param observer RPC 传输观测器；不可为空。
     * @throws NullPointerException 当配置或 observer 为空时抛出。
     */
    KafkaRpcAdapter(
            final KafkaRpcSettings settings,
            final KafkaRpcMessageGateway gateway,
            final RpcTransportObserver observer, final java.util.concurrent.ScheduledExecutorService timer) {
        this(settings, gateway, observer, KafkaRpcConsumerExecution.compatibilityDefault(), timer);
    }

    /** 创建允许测试网关注入与显式业务执行策略的适配器。 */
    KafkaRpcAdapter(
            final KafkaRpcSettings settings,
            final KafkaRpcMessageGateway gateway,
            final RpcTransportObserver observer,
            final KafkaRpcConsumerExecution consumerExecution,
            final java.util.concurrent.ScheduledExecutorService timer) {
        this(settings, gateway, observer, consumerExecution, timer, false);
    }

    KafkaRpcAdapter(final KafkaRpcSettings settings, final KafkaRpcMessageGateway gateway,
            final RpcTransportObserver observer, final KafkaRpcConsumerExecution consumerExecution,
            final java.util.concurrent.ScheduledExecutorService timer, final boolean onewayOnly) {
        this.settings = Objects.requireNonNull(settings, "settings");
        this.observer = Objects.requireNonNull(observer, "observer");
        this.onewayOnly = onewayOnly;
        KafkaRpcMessageGateway currentGateway = gateway == null
                ? new ApacheKafkaRpcMessageGateway(settings, this::observe,
                        Objects.requireNonNull(consumerExecution, "consumerExecution"))
                : gateway;
        this.gateway = currentGateway;
        KafkaRpcPendingRequests currentPendingRequests = null;
        try {
            this.topicResolver = new KafkaRpcTopicResolver(settings.topicPrefix());
            if (!onewayOnly) {
                currentPendingRequests = new KafkaRpcPendingRequests(settings.pendingCapacity(), this::observe, name(), timer);
            }
            this.pendingRequests = currentPendingRequests;
            if (!onewayOnly) ensureReplySubscription(settings.replyTopic());
        } catch (RuntimeException | Error ex) {
            throw rollbackConstruction(currentGateway, currentPendingRequests, ex);
        }
    }

    /** Configures the application-owned receiver verifier. */
    public void securityMetadataVerifier(final SecurityMetadataVerifier verifier) {
        this.securityMetadataVerifier = Objects.requireNonNull(verifier, "verifier");
    }

    /**
     * @return 提供者名称；不可为空；线程安全。
     */
    @Override
    public String name() {
        return "kafka";
    }

    /**
     * 发送 request/response 请求。
     *
     * @param request RPC 请求；不可为空。
     * @return 响应阶段；不可为空；线程安全。
     * @throws ZeroException 当请求非法、过期或 adapter 已关闭时抛出。
     */
    @Override
    public CompletionStage<RpcResponse> request(final RpcRequest request) {
        if (onewayOnly) throw ZeroException.of(RpcErrorCode.CONTRACT_INVALID);
        RpcRequest current = validate(request, RpcMode.REQUEST_RESPONSE);
        ensureReplySubscription(current.replyTopic());
        CompletableFuture<RpcResponse> responseFuture = pendingRequests.register(current);
        if (responseFuture.isDone()) {
            return responseFuture;
        }
        CompletionStage<Void> sent;
        try { sent = sendRequest(current); }
        catch (RuntimeException | Error failure) { sent = CompletableFuture.failedFuture(failure); }
        sent.whenComplete((ignored, throwable) -> {
            if (throwable != null) {
                Throwable failure = unwrap(throwable);
                RpcErrorCode code = failure instanceof ZeroException zero
                        && RpcErrorCode.TRANSIENT_TRANSPORT_FAILURE.code().equals(zero.errorCode().code())
                        ? RpcErrorCode.TRANSIENT_TRANSPORT_FAILURE : RpcErrorCode.TRANSPORT_UNAVAILABLE;
                observe(RpcTransportEventType.SEND_FAILED, current, topicResolver.requestTopic(current),
                        current.group(), code, "send kafka rpc request failed");
                pendingRequests.fail(
                        current.correlationId(),
                        responseFuture,
                        code,
                        "send kafka rpc request failed",
                        failure);
            } else {
                observe(RpcTransportEventType.REQUEST_SENT, current, topicResolver.requestTopic(current),
                        current.group(), null, "kafka rpc request sent");
            }
        });
        return responseFuture;
    }

    /**
     * 发送 oneway 请求。
     *
     * @param request RPC 请求；不可为空。
     * @return 发送完成阶段；不可为空；线程安全。
     * @throws ZeroException 当请求非法、过期或 adapter 已关闭时抛出。
     */
    @Override
    public CompletionStage<Void> oneway(final RpcRequest request) {
        RpcRequest current = validate(request, RpcMode.ONEWAY);
        if (onewayOnly && (current.topic().isBlank() || current.group().isBlank() || !current.replyTopic().isEmpty())) {
            throw ZeroException.of(RpcErrorCode.INVALID_REQUEST);
        }
        return sendRequest(current).whenComplete((ignored, throwable) -> {
            if (throwable != null) {
                observe(RpcTransportEventType.SEND_FAILED, current, topicResolver.requestTopic(current),
                        current.group(), RpcErrorCode.TRANSPORT_UNAVAILABLE, "send kafka rpc oneway failed");
            } else {
                observe(RpcTransportEventType.ONEWAY_SENT, current, topicResolver.requestTopic(current),
                        current.group(), null, "kafka rpc oneway sent");
            }
        });
    }

    /**
     * 注册 RPC 请求处理器。
     *
     * @param serviceName 路由服务名；不可为空。
     * @param methodName 路由方法名；不可为空。
     * @param handler 处理器；不可为空。
     * @throws NullPointerException 当任一参数为空时抛出。
     * @throws ZeroException 当 adapter 已关闭时抛出。
     */
    @Override
    public void register(final String serviceName, final String methodName, final RpcHandler handler) {
        register(serviceName, methodName, "", "", handler);
    }

    /**
     * 注册带 Kafka 元数据的 RPC 请求处理器。
     *
     * @param serviceName 路由服务名；不可为空。
     * @param methodName 路由方法名；不可为空。
     * @param topic request topic；可为空。
     * @param group 消费组；为空时使用 adapter 默认 consumer group。
     * @param handler 处理器；不可为空。
     * @throws NullPointerException 当服务名、方法名或处理器为空时抛出。
     * @throws ZeroException 当 adapter 已关闭时抛出。
     */
    @Override
    public void register(
            final String serviceName,
            final String methodName,
            final String topic,
            final String group,
            final RpcHandler handler) {
        synchronized (registrationLifecycleMonitor) {
            requireOpen();
            RpcRoute route = new RpcRoute(serviceName, methodName);
            RpcHandler current = Objects.requireNonNull(handler, "handler");
            String requestTopic = topic == null || topic.isBlank() ? topicResolver.requestTopic(serviceName) : topic;
            RequestSubscription subscription = new RequestSubscription(requestTopic, effectiveGroup(group));
            if (publicationListeners.containsKey(subscription)) {
                throw ZeroException.of(RpcErrorCode.CONTRACT_INVALID, "kafka subscription already registered", null);
            }
            registerLinearized(route, current, subscription);
        }
    }

    /**
     * 取消注册 RPC 请求处理器。
     *
     * @param serviceName 路由服务名；不可为空。
     * @param methodName 路由方法名；不可为空。
     * @throws NullPointerException 当服务名或方法名为空时抛出。
     */
    @Override
    public void unregister(final String serviceName, final String methodName) {
        synchronized (registrationLifecycleMonitor) {
            if (closed.get()) {
                return;
            }
            RpcRoute route = new RpcRoute(serviceName, methodName);
            RpcHandler previousHandler = handlers.get(route);
            if (previousHandler == null) {
                return;
            }
            RequestSubscription previousSubscription = requestSubscriptionsByRoute.get(route);
            RequestSubscription effectiveSubscription = previousSubscription == null
                    ? new RequestSubscription(topicResolver.requestTopic(route.serviceName()),
                            settings.consumerGroupId())
                    : previousSubscription;
            releaseRequestSubscription(effectiveSubscription);
            handlers.remove(route, previousHandler);
            if (previousSubscription != null) {
                requestSubscriptionsByRoute.remove(route, previousSubscription);
            }
        }
    }

    /** 独占注册并按处理器身份回收，避免绑定回滚删除其他注册。 */
    @Override
    public group.zn.zero.rpc.spi.RpcHandlerRegistration registerScoped(final String serviceName,
            final String methodName, final String topic, final String group, final RpcHandler handler) {
        Objects.requireNonNull(handler, "handler");
        RpcHandler owned = handler::handle;
        synchronized (registrationLifecycleMonitor) {
            RpcRoute route = new RpcRoute(serviceName, methodName);
            if (handlers.containsKey(route)) {
                throw ZeroException.of(RpcErrorCode.CONTRACT_INVALID, "rpc route already registered", null);
            }
            register(serviceName, methodName, topic, group, owned);
            return () -> {
                synchronized (registrationLifecycleMonitor) {
                    if (handlers.get(route) == owned) unregister(serviceName, methodName);
                }
            };
        }
    }

    /**
     * 将一个单向发布的签名路由绑定到本地独立消费组。同一记录供不同组读取，签名组是发布标识。
     * @param publisher 签名发布职责。
     * @param port 签名发布端口。
     * @param topic 实际共享主题，也必须出现在签名中。
     * @param consumerGroup 本订阅的 Kafka 消费组。
     * @param publicationGroup 所有订阅共用的签名发布标识。
     * @param handler 本订阅的实际处理器。
     * @return 拥有该精确 topic/group 注册的释放句柄。
     */
    public RpcHandlerRegistration registerOnewayPublication(final String publisher, final String port,
            final String topic, final String consumerGroup, final String publicationGroup, final RpcHandler handler) {
        if (topic == null || topic.isBlank() || consumerGroup == null || consumerGroup.isBlank()
                || publicationGroup == null || publicationGroup.isBlank()) {
            throw new IllegalArgumentException("explicit kafka publication topic and groups required");
        }
        var subscription = new RequestSubscription(topic, consumerGroup);
        var publication = new PublicationRoute(new RpcRoute(publisher, port), topic, publicationGroup,
                Objects.requireNonNull(handler, "handler"));
        var listener = new KafkaRpcMessageListener() {
            @Override public void onMessage(final KafkaRpcMessage message) { onMessageAsync(message); }
            @Override public CompletionStage<Void> onMessageAsync(final KafkaRpcMessage message) {
                return consumeRequest(message, publication);
            }
        };
        synchronized (registrationLifecycleMonitor) {
            requireOpen();
            if (!onewayOnly || exclusiveRequestDrain != null || publicationListeners.containsKey(subscription)
                    || requestSubscriptionReferences.containsKey(subscription)) {
                throw ZeroException.of(RpcErrorCode.CONTRACT_INVALID, "kafka publication subscription unavailable", null);
            }
            subscribeRequestTopic(subscription, listener);
            publicationListeners.put(subscription, listener);
        }
        return () -> unregisterPublication(subscription, listener);
    }

    private void unregisterPublication(final RequestSubscription subscription, final KafkaRpcMessageListener listener) {
        synchronized (registrationLifecycleMonitor) {
            if (closed.get() || publicationListeners.get(subscription) != listener) return;
            try {
                gateway.unsubscribe(subscription.topic(), subscription.group(), listener);
            } catch (RuntimeException | Error failure) {
                throw KafkaRpcResourceException.sanitize("unsubscribe kafka publication failed", failure);
            }
            publicationListeners.remove(subscription);
        }
    }

    private record PublicationRoute(RpcRoute route, String topic, String group, RpcHandler handler) {
        boolean accepts(final RpcRequest request) {
            return route.serviceName().equals(request.serviceName()) && route.methodName().equals(request.methodName())
                    && topic.equals(request.topic()) && group.equals(request.group());
        }
    }

    /**
     * 等待一个已登记请求订阅首次取得分区，供独占消费者在发布就绪前使用。
     * 普通注册继续异步。返回后仍可能重平衡或关闭，调用方负责其后续生命周期。
     * @param topic 已登记的请求主题。
     * @param group 已登记的请求消费组，空白使用本适配器默认组。
     * @param timeout 正等待期限，最多五分钟。
     */
    public void awaitRequestAssignment(final String topic, final String group, final Duration timeout) {
        if (topic == null || topic.isBlank() || timeout == null || timeout.isZero() || timeout.isNegative()
                || timeout.compareTo(Duration.ofMinutes(5)) > 0) {
            throw new IllegalArgumentException("invalid kafka rpc assignment observation");
        }
        String actualGroup = effectiveGroup(group);
        synchronized (registrationLifecycleMonitor) {
            requireOpen();
            var subscription = new RequestSubscription(topic, actualGroup);
            if (!requestSubscriptionReferences.containsKey(subscription) && !publicationListeners.containsKey(subscription)) {
                throw KafkaRpcResourceException.create("kafka rpc request subscription is not registered");
            }
        }
        gateway.awaitAssignment(topic, actualGroup, timeout);
    }

    /**
     * 在注册前选择独占请求排空。此 adapter 的所有入站主题须由本实例永久退役。
     * 共享消费组或交给其他实例接续的请求主题应使用普通注册。
     */
    public void enableExclusiveRequestDrain() {
        synchronized (registrationLifecycleMonitor) {
            requireOpen();
            if (onewayOnly || exclusiveRequestDrain != null || !requestSubscriptionReferences.isEmpty()) {
                throw new IllegalStateException("exclusive kafka request drain must be enabled once before registration");
            }
            exclusiveRequestDrain = new KafkaRpcRequestDrain();
        }
    }

    /**
     * 停止接纳独占主题上的后续消息，等待已接纳处理和真实回复提交终结。
     * 新消息无需业务执行或回复，随本实例主题退役。调用方按原关闭期限观察后再关闭 adapter。
     * @return 可独立取消的观察阶段，重复调用幂等。
     */
    public CompletionStage<Void> sealExclusiveRequests() {
        var drain = exclusiveRequestDrain;
        if (drain == null) throw new IllegalStateException("exclusive kafka request drain is not enabled");
        return drain.seal();
    }

    /**
     * 关闭 Kafka RPC 适配器。
     *
     * @throws ZeroException 当关闭过程中被中断或网关关闭失败时抛出。
     */
    @Override
    public void close() {
        synchronized (registrationLifecycleMonitor) {
            if (!closed.compareAndSet(false, true)) {
                return;
            }
        }
        KafkaRpcResourceException failure = closeRequestSubscriptions(null);
        failure = closeReplySubscriptions(failure);
        failure = closePendingRequests(failure);
        failure = closeGateway(failure);
        handlers.clear();
        requestSubscriptionsByRoute.clear();
        requestSubscriptionReferences.clear();
        publicationListeners.clear();
        replyTopics.clear();
            responseSendFailures.clear();
        if (failure != null) {
            throw failure;
        }
    }

    /**
     * 返回 Kafka RPC 传输只读快照。
     *
     * @return 传输快照；不可为空；线程安全。
     */
    public RpcTransportSnapshot snapshot() {
        return new RpcTransportSnapshot(
                name(),
                closed.get(),
                onewayOnly ? 0 : pendingRequests.size(),
                onewayOnly ? 0 : pendingRequests.capacity(),
                requestSentCount.get(),
                onewaySentCount.get(),
                requestReceivedCount.get(),
                requestRejectedCount.get(),
                responseSentCount.get(),
                sendFailureCount.get(),
                onewayOnly ? 0 : pendingRequests.rejectedCount(),
                onewayOnly ? 0 : pendingRequests.timeoutCount(),
                consumerRestartCount.get(),
                Map.of(
                        "replyTopicCount", String.valueOf(replyTopics.size()),
                        "requestSubscriptionCount", String.valueOf(requestSubscriptionReferences.size()),
                        "pendingRegisteredCount", String.valueOf(onewayOnly ? 0 : pendingRequests.registeredCount()),
                        "pendingCompletedCount", String.valueOf(onewayOnly ? 0 : pendingRequests.completedCount()),
                        "pendingFailedCount", String.valueOf(onewayOnly ? 0 : pendingRequests.failedCount())));
    }

    private CompletionStage<Void> sendRequest(final RpcRequest request) {
        KafkaRpcMessage message = new KafkaRpcMessage(
                topicResolver.requestTopic(request),
                request.partitionKey().isBlank() ? request.correlationId() : request.partitionKey(),
                envelopeCodec.encodeRequest(request));
        return gateway.send(message);
    }

    private void onReplyMessage(final KafkaRpcMessage message) {
        final KafkaRpcEnvelope envelope;
        try {
            envelope = envelopeCodec.decode(message.value());
        } catch (RuntimeException | Error failure) {
            LOGGER.log(System.Logger.Level.WARNING, "kafka rpc reply envelope decode failed", failure);
            return;
        }
        if (envelope.kind() == KafkaRpcEnvelopeKind.RESPONSE) {
            pendingRequests.complete(envelope.response());
        }
    }

    private void onRequestMessage(final KafkaRpcMessage message) {
        onRequestMessageAsync(message);
    }

    private CompletionStage<Void> onRequestMessageAsync(final KafkaRpcMessage message) {
        var drain = exclusiveRequestDrain;
        if (drain == null) return consumeRequest(message, null);
        if (!drain.enter()) return CompletableFuture.completedStage(null);
        try {
            var actual = consumeRequest(message, null);
            actual.whenComplete((ignored, failure) -> drain.release());
            return actual;
        } catch (RuntimeException | Error failure) {
            drain.release();
            throw failure;
        }
    }

    private CompletionStage<Void> consumeRequest(final KafkaRpcMessage message, final PublicationRoute publication) {
        final KafkaRpcEnvelope envelope;
        try {
            envelope = envelopeCodec.decode(message.value());
        } catch (RuntimeException | Error failure) {
            LOGGER.log(System.Logger.Level.WARNING, "kafka rpc request envelope decode failed", failure);
            return CompletableFuture.completedFuture(null);
        }
        if (envelope.kind() != KafkaRpcEnvelopeKind.REQUEST) {
            return CompletableFuture.completedFuture(null);
        }
        RpcRequest request = envelope.request();
        observe(RpcTransportEventType.REQUEST_RECEIVED, request, message.topic(), request.group(),
                null, "kafka rpc request received");
        if (onewayOnly && !acceptsOneway(request, message.topic(), publication)) {
            observe(RpcTransportEventType.REQUEST_REJECTED, request, message.topic(), request.group(),
                    RpcErrorCode.INVALID_REQUEST, "oneway kafka route or mode rejected");
            return CompletableFuture.completedFuture(null);
        }
        if (!request.timeoutAt().isAfter(Instant.now())) {
            return reject(request, RpcErrorCode.REQUEST_TIMEOUT, "rpc request already timed out");
        }
        RpcHandler handler = publication == null
                ? handlers.get(new RpcRoute(request.serviceName(), request.methodName())) : publication.handler();
        if (handler == null) {
            return reject(request, RpcErrorCode.SERVICE_NOT_FOUND,
                    "rpc handler not found: " + request.serviceName() + "#" + request.methodName());
        }
        if (request.securityMetadata() == null || request.securityMetadata().expired(Instant.now())
                || request.securityMetadata().issuedAt().isAfter(Instant.now())) {
            return reject(request, RpcErrorCode.INVALID_REQUEST, "rpc security metadata is required");
        }
        CompletionStage<SecurityContext> verified;
        try {
            verified = onewayOnly ? RpcRequestAssertion.verify(request, securityMetadataVerifier)
                    : securityMetadataVerifier.verify(request.securityMetadata(), Instant.now());
        } catch (RuntimeException exception) {
            return reject(request, RpcErrorCode.INVALID_REQUEST, "rpc security metadata rejected");
        }
        if (verified == null) {
            return reject(request, RpcErrorCode.INVALID_REQUEST, "rpc security metadata rejected");
        }
        return verified.handle((securityContext, failure) -> failure == null ? securityContext : null)
                .thenCompose(securityContext -> {
            if (closed.get()) {
                return CompletableFuture.failedFuture(ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE,
                        "kafka rpc adapter closed during authentication", null));
            }
            if (!request.timeoutAt().isAfter(Instant.now())) {
                return reject(request, RpcErrorCode.REQUEST_TIMEOUT, "rpc request expired during authentication");
            }
            if (securityContext == null || securityContext.expired(Instant.now())) {
                return reject(request, RpcErrorCode.INVALID_REQUEST, "rpc security metadata rejected");
            }
            return group.zn.zero.security.SecurityContextBridge.with(securityContext,
                    () -> handle(request, handler));
        });
    }

    private CompletionStage<Void> handle(final RpcRequest request, final RpcHandler handler) {
        if (!request.timeoutAt().isAfter(Instant.now())) {
            return reject(request, RpcErrorCode.REQUEST_TIMEOUT, "rpc request expired before handler execution");
        }
        CompletionStage<RpcResponse> stage;
        try {
            observe(RpcTransportEventType.HANDLER_STARTED, request, topicResolver.requestTopic(request),
                    request.group(), null, "kafka rpc handler started");
            if (!request.timeoutAt().isAfter(Instant.now())) {
                return reject(request, RpcErrorCode.REQUEST_TIMEOUT, "rpc request expired during handler observation");
            }
            stage = Objects.requireNonNull(handler.handle(request), "handlerStage");
        } catch (RuntimeException | Error ex) {
            if (onewayClosed(ex)) return CompletableFuture.failedFuture(ex);
            observe(RpcTransportEventType.HANDLER_FAILED, request, topicResolver.requestTopic(request),
                    request.group(), RpcErrorCode.HANDLER_FAILED, messageOf(ex));
            if (request.mode() == RpcMode.ONEWAY) {
                return CompletableFuture.completedFuture(null);
            }
            return reject(request, RpcErrorCode.HANDLER_FAILED, messageOf(ex));
        }
        CompletionStage<CompletionStage<Void>> completion = stage.handle((response, throwable) -> {
            if (throwable != null) {
                if (onewayClosed(throwable)) return CompletableFuture.failedFuture(unwrap(throwable));
                observe(RpcTransportEventType.HANDLER_FAILED, request, topicResolver.requestTopic(request),
                        request.group(), RpcErrorCode.HANDLER_FAILED, messageOf(unwrap(throwable)));
                if (request.mode() == RpcMode.ONEWAY) {
                    return CompletableFuture.completedFuture(null);
                }
                return reject(request, RpcErrorCode.HANDLER_FAILED, messageOf(unwrap(throwable)));
            }
            observe(RpcTransportEventType.HANDLER_SUCCEEDED, request, topicResolver.requestTopic(request),
                    request.group(), null, "kafka rpc handler succeeded");
            if (request.mode() == RpcMode.ONEWAY) {
                return CompletableFuture.completedFuture(null);
            }
            if (!request.timeoutAt().isAfter(Instant.now())) {
                observe(RpcTransportEventType.REQUEST_REJECTED, request, topicResolver.requestTopic(request),
                        request.group(), RpcErrorCode.REQUEST_TIMEOUT, "kafka rpc request expired before response sent");
                return CompletableFuture.completedFuture(null);
            }
            RpcResponse current = response == null
                    ? errorResponse(request, RpcErrorCode.HANDLER_FAILED, "rpc handler returned null response")
                    : response;
            return sendResponse(request.replyTopic(), current);
        });
        return completion.thenCompose(stageResult -> stageResult);
    }

    private boolean acceptsOneway(final RpcRequest request, final String topic, final PublicationRoute publication) {
        if (request.mode() != RpcMode.ONEWAY || !request.replyTopic().isEmpty() || !topic.equals(request.topic())) {
            return false;
        }
        if (publication != null) return publication.accepts(request);
        var subscription = requestSubscriptionsByRoute.get(new RpcRoute(request.serviceName(), request.methodName()));
        return subscription != null && topic.equals(subscription.topic()) && request.group().equals(subscription.group());
    }

    /** 停止接收时保留未处理的偏移，正常业务失败仍作为终态消费。 */
    private boolean onewayClosed(final Throwable failure) {
        return onewayOnly && unwrap(failure) instanceof ZeroException zero
                && RpcErrorCode.CLOSED.code().equals(zero.errorCode().code());
    }

    private CompletionStage<Void> reject(final RpcRequest request, final ErrorCode errorCode, final String message) {
        observe(RpcTransportEventType.REQUEST_REJECTED, request, topicResolver.requestTopic(request),
                request.group(), errorCode, message);
        if (request.mode() == RpcMode.ONEWAY || !request.timeoutAt().isAfter(Instant.now())) {
            return CompletableFuture.completedFuture(null);
        }
        return sendResponse(request.replyTopic(), errorResponse(request, errorCode, message));
    }

    private CompletionStage<Void> sendResponse(final String replyTopic, final RpcResponse response) {
        KafkaRpcMessage message = new KafkaRpcMessage(
                replyTopic,
                response.correlationId(),
                envelopeCodec.encodeResponse(response));
        CompletionStage<Void> sendStage;
        try {
            sendStage = gateway.send(message);
        } catch (RuntimeException | Error failure) {
            recordResponseSendFailure(response, replyTopic, failure);
            return completeResponseSendFailure(response, replyTopic, failure);
        }
        CompletableFuture<Void> outcome = new CompletableFuture<>();
        sendStage.whenComplete((ignored, throwable) -> {
            if (throwable != null) {
                recordResponseSendFailure(response, replyTopic, throwable);
                completeResponseSendFailure(outcome, response, replyTopic, throwable);
            } else {
                responseSendFailures.remove(response.correlationId());
                observe(RpcTransportEventType.RESPONSE_SENT, response, replyTopic, "",
                        null, "kafka rpc response sent");
                outcome.complete(null);
            }
        });
        return outcome;
    }

    /** 统一同步与异步 producer 失败的可观测性。 */
    private void recordResponseSendFailure(
            final RpcResponse response, final String replyTopic, final Throwable failure) {
        lastSendFailure = unwrap(failure);
        observe(RpcTransportEventType.SEND_FAILED, response, replyTopic, "",
                RpcErrorCode.TRANSPORT_UNAVAILABLE, "send kafka rpc response failed");
        LOGGER.log(System.Logger.Level.ERROR,
                "send kafka rpc response failed: replyTopic=" + replyTopic,
                lastSendFailure);
    }

    private CompletionStage<Void> completeResponseSendFailure(
            final RpcResponse response, final String replyTopic, final Throwable failure) {
        CompletableFuture<Void> outcome = new CompletableFuture<>();
        completeResponseSendFailure(outcome, response, replyTopic, failure);
        return outcome;
    }

    private void completeResponseSendFailure(
            final CompletableFuture<Void> outcome, final RpcResponse response,
            final String replyTopic, final Throwable failure) {
        int attempts = responseSendFailures.computeIfAbsent(response.correlationId(), ignored -> new AtomicInteger())
                .incrementAndGet();
        if (attempts >= MAX_RESPONSE_SEND_FAILURES) {
            LOGGER.log(System.Logger.Level.ERROR,
                    "dropping kafka rpc response after bounded send failures: replyTopic=" + replyTopic
                            + ", attempts=" + attempts,
                    unwrap(failure));
            responseSendFailures.remove(response.correlationId());
            // 终止策略：提交消费 offset，避免永久重投；外部观测器已收到 SEND_FAILED 事件。
            outcome.complete(null);
        } else {
            outcome.completeExceptionally(failure);
        }
    }

    private RpcResponse errorResponse(
            final RpcRequest request,
            final ErrorCode errorCode,
            final String message) {
        return new RpcResponse(
                request.correlationId(),
                request.traceId(),
                new KafkaRpcWireErrorCode(errorCode.category(), errorCode.code(), message),
                message,
                new byte[0]);
    }

    private RpcRequest validate(final RpcRequest request, final RpcMode expectedMode) {
        requireOpen();
        RpcRequest current = Objects.requireNonNull(request, "request");
        if (current.mode() != expectedMode) {
            throw ZeroException.of(
                    RpcErrorCode.INVALID_REQUEST,
                    "rpc mode mismatch: " + current.mode(),
                    null);
        }
        if (!current.timeoutAt().isAfter(Instant.now())) {
            throw ZeroException.of(
                    RpcErrorCode.REQUEST_TIMEOUT,
                    "rpc request already timed out: " + current.correlationId(),
                    null);
        }
        return current;
    }

    private void requireOpen() {
        if (closed.get()) {
            throw ZeroException.of(
                    RpcErrorCode.TRANSPORT_UNAVAILABLE,
                    "kafka rpc adapter is closed",
                    null);
        }
    }

    private void ensureReplySubscription(final String replyTopic) {
        subscribeReplyTopic(gateway, replyTopic);
    }

    private void subscribeReplyTopic(
            final KafkaRpcMessageGateway targetGateway,
            final String replyTopic) {
        String currentTopic = Objects.requireNonNull(replyTopic, "replyTopic");
        if (!replyTopics.add(currentTopic)) {
            return;
        }
        try {
            targetGateway.subscribeReply(currentTopic, replyListener);
            requireOpen();
        } catch (RuntimeException | Error ex) {
            replyTopics.remove(currentTopic);
            KafkaRpcResourceException failure = KafkaRpcResourceException.sanitize(
                    "subscribe kafka rpc reply topic failed",
                    ex);
            try {
                targetGateway.unsubscribeReply(currentTopic, replyListener);
            } catch (RuntimeException | Error cleanupFailure) {
                failure = KafkaRpcResourceException.merge(
                        failure,
                        cleanupFailure,
                        "rollback kafka rpc reply subscription failed");
            }
            throw failure;
        }
    }

    private KafkaRpcResourceException rollbackConstruction(
            final KafkaRpcMessageGateway currentGateway,
            final KafkaRpcPendingRequests currentPendingRequests,
            final Throwable failure) {
        KafkaRpcResourceException primary = KafkaRpcResourceException.sanitize(
                "initialize kafka rpc adapter failed",
                failure);
        if (currentPendingRequests != null) {
            try {
                currentPendingRequests.close();
            } catch (RuntimeException | Error cleanupFailure) {
                primary = KafkaRpcResourceException.merge(
                        primary,
                        cleanupFailure,
                        "rollback kafka rpc pending requests failed");
            }
        }
        try {
            currentGateway.close();
        } catch (RuntimeException | Error cleanupFailure) {
            primary = KafkaRpcResourceException.merge(
                    primary,
                    cleanupFailure,
                    "rollback kafka rpc gateway failed");
        }
        return primary;
    }

    private KafkaRpcResourceException closeRequestSubscriptions(
            final KafkaRpcResourceException primary) {
        KafkaRpcResourceException failure = primary;
        for (RequestSubscription subscription : requestSubscriptionReferences.keySet()) {
            failure = closeRequestSubscription(subscription, requestListener, failure);
        }
        for (var entry : publicationListeners.entrySet()) {
            failure = closeRequestSubscription(entry.getKey(), entry.getValue(), failure);
        }
        return failure;
    }

    private KafkaRpcResourceException closeRequestSubscription(final RequestSubscription subscription,
            final KafkaRpcMessageListener listener, final KafkaRpcResourceException primary) {
        try {
            gateway.unsubscribe(subscription.topic(), subscription.group(), listener);
            return primary;
        } catch (RuntimeException | Error failure) {
            return KafkaRpcResourceException.merge(primary, failure, "close kafka rpc request subscription failed");
        }
    }

    private KafkaRpcResourceException closeReplySubscriptions(
            final KafkaRpcResourceException primary) {
        KafkaRpcResourceException failure = primary;
        for (String topic : replyTopics) {
            try {
                gateway.unsubscribeReply(topic, replyListener);
            } catch (RuntimeException | Error ex) {
                failure = KafkaRpcResourceException.merge(
                        failure,
                        ex,
                        "close kafka rpc reply subscription failed");
            }
        }
        return failure;
    }

    private KafkaRpcResourceException closePendingRequests(
            final KafkaRpcResourceException primary) {
        if (onewayOnly) return primary;
        try {
            pendingRequests.close();
            return primary;
        } catch (RuntimeException | Error ex) {
            return KafkaRpcResourceException.merge(
                    primary,
                    ex,
                    "close kafka rpc pending requests failed");
        }
    }

    private KafkaRpcResourceException closeGateway(final KafkaRpcResourceException primary) {
        try {
            gateway.close();
            return primary;
        } catch (RuntimeException | Error ex) {
            return KafkaRpcResourceException.merge(primary, ex, "close kafka rpc gateway failed");
        }
    }

    private void registerLinearized(
            final RpcRoute route,
            final RpcHandler handler,
            final RequestSubscription subscription) {
        RpcHandler previousHandler = handlers.put(route, handler);
        RequestSubscription previousSubscription = requestSubscriptionsByRoute.put(route, subscription);
        if (subscription.equals(previousSubscription)) {
            return;
        }
        try {
            retainRequestSubscription(subscription);
        } catch (RuntimeException | Error failure) {
            restoreRegistration(route, handler, subscription, previousHandler, previousSubscription);
            throw KafkaRpcResourceException.sanitize(
                    "register kafka rpc request subscription failed",
                    failure);
        }
        if (previousSubscription == null) {
            return;
        }
        try {
            releaseRequestSubscription(previousSubscription);
        } catch (RuntimeException | Error failure) {
            restoreRegistration(route, handler, subscription, previousHandler, previousSubscription);
            KafkaRpcResourceException primary = KafkaRpcResourceException.sanitize(
                    "replace kafka rpc request subscription failed",
                    failure);
            try {
                releaseRequestSubscription(subscription);
            } catch (RuntimeException | Error cleanupFailure) {
                primary = KafkaRpcResourceException.merge(
                        primary,
                        cleanupFailure,
                        "rollback kafka rpc request subscription replacement failed");
            }
            throw primary;
        }
    }

    private void restoreRegistration(
            final RpcRoute route,
            final RpcHandler currentHandler,
            final RequestSubscription currentSubscription,
            final RpcHandler previousHandler,
            final RequestSubscription previousSubscription) {
        if (previousHandler == null) {
            handlers.remove(route, currentHandler);
        } else {
            handlers.put(route, previousHandler);
        }
        if (previousSubscription == null) {
            requestSubscriptionsByRoute.remove(route, currentSubscription);
        } else {
            requestSubscriptionsByRoute.put(route, previousSubscription);
        }
    }

    private void retainRequestSubscription(final RequestSubscription subscription) {
        requestSubscriptionReferences.compute(subscription, (key, counter) -> {
            if (counter != null) {
                counter.incrementAndGet();
                return counter;
            }
            subscribeRequestTopic(key, requestListener);
            return new AtomicInteger(1);
        });
    }

    private void releaseRequestSubscription(final RequestSubscription subscription) {
        AtomicInteger counter = requestSubscriptionReferences.get(subscription);
        if (counter == null) {
            return;
        }
        requestSubscriptionReferences.computeIfPresent(subscription, (key, current) -> {
            if (current.get() > 1) {
                current.decrementAndGet();
                return current;
            }
            try {
                gateway.unsubscribe(key.topic(), key.group(), requestListener);
                return null;
            } catch (RuntimeException | Error ex) {
                throw KafkaRpcResourceException.sanitize(
                        "unsubscribe kafka rpc request topic failed",
                        ex);
            }
        });
    }

    private void subscribeRequestTopic(final RequestSubscription subscription, final KafkaRpcMessageListener listener) {
        try {
            gateway.subscribe(subscription.topic(), subscription.group(), listener);
        } catch (RuntimeException | Error ex) {
            KafkaRpcResourceException failure = KafkaRpcResourceException.sanitize(
                    "subscribe kafka rpc request topic failed",
                    ex);
            try {
                gateway.unsubscribe(subscription.topic(), subscription.group(), listener);
            } catch (RuntimeException | Error cleanupFailure) {
                failure = KafkaRpcResourceException.merge(
                        failure,
                        cleanupFailure,
                        "rollback kafka rpc request subscription failed");
            }
            throw failure;
        }
    }

    private String effectiveGroup(final String group) {
        return group == null || group.isBlank() ? settings.consumerGroupId() : group;
    }

    /**
     * request topic + consumer group 订阅键。
     *
     * @param topic request topic。
     * @param group consumer group。
     */
    private record RequestSubscription(String topic, String group) {

        /**
         * 创建 request 订阅键。
         */
        private RequestSubscription {
            Objects.requireNonNull(topic, "topic");
            Objects.requireNonNull(group, "group");
        }
    }

    private Throwable unwrap(final Throwable throwable) {
        Throwable current = throwable;
        while (current instanceof CompletionException || current instanceof java.util.concurrent.ExecutionException) {
            if (current.getCause() == null) {
                break;
            }
            current = current.getCause();
        }
        return current;
    }

    private String messageOf(final Throwable throwable) {
        return throwable == null || throwable.getMessage() == null
                ? SystemErrorCode.SYSTEM_ERROR.message()
                : throwable.getMessage();
    }

    private void observe(final RpcTransportEvent event) {
        RpcTransportEvent current = Objects.requireNonNull(event, "event");
        switch (current.type()) {
            case REQUEST_SENT -> requestSentCount.incrementAndGet();
            case ONEWAY_SENT -> onewaySentCount.incrementAndGet();
            case REQUEST_RECEIVED -> requestReceivedCount.incrementAndGet();
            case REQUEST_REJECTED -> requestRejectedCount.incrementAndGet();
            case RESPONSE_SENT -> responseSentCount.incrementAndGet();
            case SEND_FAILED -> sendFailureCount.incrementAndGet();
            case CONSUMER_RESTARTING -> consumerRestartCount.incrementAndGet();
        }
        try {
            observer.onEvent(current);
        } catch (RuntimeException | Error observerFailure) {
            LOGGER.log(System.Logger.Level.WARNING,
                    "kafka rpc observer failed: type=" + current.type());
        }
    }

    private void observe(
            final RpcTransportEventType type,
            final RpcRequest request,
            final String topic,
            final String group,
            final ErrorCode errorCode,
            final String message) {
        observe(RpcTransportEvent.now(
                type,
                name(),
                request.correlationId(),
                request.traceId(),
                request.serviceName(),
                request.methodName(),
                topic,
                group,
                errorCode,
                message,
                Map.of()));
    }

    private void observe(
            final RpcTransportEventType type,
            final RpcResponse response,
            final String topic,
            final String group,
            final ErrorCode errorCode,
            final String message) {
        observe(RpcTransportEvent.now(
                type,
                name(),
                response.correlationId(),
                response.traceId(),
                "",
                "",
                topic,
                group,
                errorCode,
                message,
                Map.of()));
    }
}
