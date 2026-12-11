package group.zn.zero.rpc.kafka;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;

import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.observer.RpcTransportEventType;
import group.zn.zero.rpc.observer.RpcTransportObserver;
import group.zn.zero.rpc.security.RpcRequestAssertion;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityMetadataAssertion;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;

/**
 * Kafka RPC adapter observer 与注销事务安全测试。
 *
 * @author zn
 */
class KafkaRpcAdapterSafetyTest {
    /** 测试拥有计时器，Adapter 仅拥有任务。 */
    @org.junit.jupiter.api.extension.RegisterExtension
    private final KafkaTestTimer timer = new KafkaTestTimer();

    /** 测试使用的第三方敏感异常标记。 */
    private static final String FAILURE_SECRET = "adapter-observer-secret";

    @org.junit.jupiter.params.ParameterizedTest
    @org.junit.jupiter.params.provider.ValueSource(strings = {"missing", "expired", "sync", "async", "null", "route", "deadline"})
    void allRejectionPathsObserveOnceAndNeverExecute(final String mode) {
        var gateway = new SafetyGateway(false);
        var rejected = new AtomicInteger();
        var calls = new AtomicInteger();
        var source = request("reject-" + mode, "service", "method");
        var metadata = source.securityMetadata();
        if (mode.equals("missing")) metadata = null;
        if (mode.equals("expired")) {
            metadata = new group.zn.zero.security.SecurityMetadataSnapshot(metadata.subject(), metadata.transport(),
                    metadata.peerAddress(), metadata.trustedSourceAddress(), metadata.traceId(), metadata.correlationId(),
                    metadata.permissions(), metadata.assertionReference(), Instant.now().minusSeconds(2),
                    Instant.now().minusSeconds(1), metadata.signature());
        }
        var request = new RpcRequest(source.correlationId(), source.replyTopic(), source.serviceName(), source.methodName(),
                source.traceId(), mode.equals("deadline") ? Instant.now().minusSeconds(1) : source.timeoutAt(),
                source.mode(), source.topic(), source.group(), source.partitionKey(), metadata, source.payload());
        try (var adapter = new KafkaRpcAdapter(settings(), gateway, event -> {
            if (event.type() == RpcTransportEventType.REQUEST_REJECTED) rejected.incrementAndGet();
        }, timer.executor())) {
            adapter.securityMetadataVerifier((snapshot, now) -> switch (mode) {
                case "sync" -> throw new IllegalStateException("rejected");
                case "async" -> CompletableFuture.failedFuture(new IllegalStateException("rejected"));
                default -> null;
            });
            adapter.register("service", "method", current -> { calls.incrementAndGet(); return CompletableFuture.completedFuture(null); });
            if (mode.equals("route")) adapter.register("service", "other", current -> CompletableFuture.completedFuture(null));
            if (mode.equals("route")) adapter.unregister("service", "method");
            gateway.emitRequest(request);
            assertEquals(1, rejected.get());
            assertEquals(0, calls.get());
        }
    }

    @Test
    void onewayAuthenticationRejectionIsObservedExactlyOnce() {
        var gateway = new SafetyGateway(false);
        var calls = new AtomicInteger();
        var rejected = new AtomicInteger();
        try (var adapter = new KafkaRpcAdapter(settings(), gateway, event -> {
            if (event.type() == RpcTransportEventType.REQUEST_REJECTED) rejected.incrementAndGet();
        }, timer.executor())) {
            adapter.register("service", "method", request -> {
                calls.incrementAndGet();
                return CompletableFuture.completedFuture(null);
            });
            gateway.emitRequest(request("rejected", "service", "method"));
            assertEquals(0, calls.get());
            assertEquals(1, rejected.get());
        }
    }

    @Test
    void onewayOnlyUsesExplicitSignedRouteAndNeverAcquiresReplyResources() {
        var gateway = new SafetyGateway(false);
        var now = Instant.now();
        var secret = SecurityMetadataAssertion.digest(new byte[32]);
        var signed = RpcRequestAssertion.sign(new RpcRequest("id", "", "service", "method", "trace",
                        now.plusSeconds(10), RpcMode.ONEWAY, "request-topic", "request-group", "", null, new byte[0]),
                new SecurityContext("source", now, now.plusSeconds(20), "kafka", "peer", "trusted", "trace", "id",
                        java.util.Set.of("rpc.invoke"), Map.of()), secret);
        var completion = new CompletableFuture<group.zn.zero.rpc.RpcResponse>();
        var calls = new AtomicInteger();
        try (var adapter = new KafkaRpcAdapter(settings(), gateway, RpcTransportObserver.noop(),
                null, null, true)) {
            adapter.securityMetadataVerifier(SecurityMetadataAssertion.verifier(secret));
            adapter.register("service", "method", "request-topic", "request-group", request -> {
                calls.incrementAndGet();
                return completion;
            });
            var active = gateway.deliver("request-topic", signed);
            assertFalse(active.toCompletableFuture().isDone());
            completion.complete(null);
            active.toCompletableFuture().join();
            gateway.deliver("another-topic", signed).toCompletableFuture().join();
            var tampered = new RpcRequest(signed.correlationId(), "", signed.serviceName(), signed.methodName(),
                    signed.traceId(), signed.timeoutAt(), RpcMode.ONEWAY, signed.topic(), signed.group(), "",
                    signed.securityMetadata(), new byte[] { 1 });
            gateway.deliver("request-topic", tampered).toCompletableFuture().join();
            var requestResponse = new RpcRequest(signed.correlationId(), "reply", signed.serviceName(),
                    signed.methodName(), signed.traceId(), signed.timeoutAt(), RpcMode.REQUEST_RESPONSE,
                    signed.topic(), signed.group(), "", signed.securityMetadata(), new byte[0]);
            gateway.deliver("request-topic", requestResponse).toCompletableFuture().join();
            assertThrows(group.zn.zero.core.error.ZeroException.class, () -> adapter.request(requestResponse));
            assertThrows(group.zn.zero.core.error.ZeroException.class,
                    () -> adapter.oneway(request("invalid", "service", "method")));
            assertEquals(1, calls.get());
            assertEquals(3, adapter.snapshot().requestRejectedCount());
            assertEquals(0, gateway.replySubscriptions.get());
            assertEquals(0, gateway.sends.get());
            adapter.oneway(signed).toCompletableFuture().join();
            assertEquals(1, gateway.sends.get());
            adapter.register("service", "method", "request-topic", "request-group", request ->
                    CompletableFuture.failedFuture(group.zn.zero.core.error.ZeroException.of(
                            group.zn.zero.rpc.error.RpcErrorCode.CLOSED)));
            assertThrows(java.util.concurrent.CompletionException.class,
                    () -> gateway.deliver("request-topic", signed).toCompletableFuture().join());
        }
    }

    @Test
    void publicationBindsOneSignedRecordToIndependentConsumerGroups() {
        var gateway = new SafetyGateway(false);
        var now = Instant.now();
        var secret = SecurityMetadataAssertion.digest(new byte[32]);
        var context = new SecurityContext("source", now, now.plusSeconds(20), "kafka", "peer", "trusted",
                "trace", "published-id", java.util.Set.of("publish"), Map.of());
        var signed = RpcRequestAssertion.sign(new RpcRequest("published-id", "", "publisher", "out", "trace",
                now.plusSeconds(10), RpcMode.ONEWAY, "published-topic", "published-port", "", null, new byte[0]),
                context, secret);
        var wrong = RpcRequestAssertion.sign(new RpcRequest("published-id", "", "publisher", "out", "trace",
                now.plusSeconds(10), RpcMode.ONEWAY, "published-topic", "subscriber-second", "", null, new byte[0]),
                context, secret);
        var first = new CompletableFuture<group.zn.zero.rpc.RpcResponse>();
        var second = new AtomicInteger();
        try (var adapter = new KafkaRpcAdapter(settings(), gateway, RpcTransportObserver.noop(), null, null, true)) {
            adapter.securityMetadataVerifier(SecurityMetadataAssertion.verifier(secret));
            var firstRegistration = adapter.registerOnewayPublication("publisher", "out", "published-topic",
                    "subscriber-first", "published-port", request -> first);
            adapter.registerOnewayPublication("publisher", "out", "published-topic",
                    "subscriber-second", "published-port", request -> {
                        second.incrementAndGet();
                        return CompletableFuture.completedFuture(null);
                    });
            assertThrows(group.zn.zero.core.error.ZeroException.class, () -> adapter.register("publisher", "out",
                    "published-topic", "subscriber-second", request -> CompletableFuture.completedFuture(null)));
            var blocked = gateway.deliverToGroup("published-topic", "subscriber-first", signed);
            assertFalse(blocked.toCompletableFuture().isDone());
            gateway.deliverToGroup("published-topic", "subscriber-second", wrong).toCompletableFuture().join();
            assertEquals(0, second.get());
            gateway.deliverToGroup("published-topic", "subscriber-second", signed).toCompletableFuture().join();
            assertEquals(1, second.get());
            first.complete(null);
            blocked.toCompletableFuture().join();
            firstRegistration.close();
            firstRegistration.close();
            assertEquals(List.of("published-topic#subscriber-first"), gateway.requestUnsubscribeRoutes());
            gateway.deliverToGroup("published-topic", "subscriber-second", signed).toCompletableFuture().join();
            assertEquals(2, second.get());
            assertEquals(0, gateway.replySubscriptions.get());
        }
        assertEquals(List.of("published-topic#subscriber-first", "published-topic#subscriber-second"),
                gateway.requestUnsubscribeRoutes());
    }

    @Test
    void observerCannotConsumeDeadlineAndStillStartHandler() {
        var gateway = new SafetyGateway(false);
        var calls = new AtomicInteger();
        var source = request("deadline", "service", "method");
        var deadline = Instant.now().plusMillis(200);
        var request = new RpcRequest(source.correlationId(), source.replyTopic(), source.serviceName(),
                source.methodName(), source.traceId(), deadline, source.mode(), source.topic(), source.group(),
                source.partitionKey(), source.securityMetadata(), source.payload());
        var started = new AtomicInteger();
        try (var adapter = new KafkaRpcAdapter(settings(), gateway, event -> {
            if (event.type() == RpcTransportEventType.HANDLER_STARTED) {
                started.incrementAndGet();
                while (Instant.now().isBefore(deadline.plusMillis(1))) {
                    java.util.concurrent.locks.LockSupport.parkNanos(1_000_000);
                }
            }
        }, timer.executor())) {
            adapter.securityMetadataVerifier((metadata, now) -> CompletableFuture.completedFuture(
                    new group.zn.zero.security.SecurityContext("test", now, now.plusSeconds(60), "kafka",
                            "peer", "trusted", "trace", "deadline", java.util.Set.of(), Map.of())));
            adapter.register("service", "method", current -> {
                calls.incrementAndGet();
                return CompletableFuture.completedFuture(null);
            });
            gateway.emitRequest(request);
            assertEquals(1, started.get());
            assertEquals(0, calls.get());
            assertEquals(1, adapter.snapshot().requestRejectedCount());
        }
    }

    /**
     * 验证普通业务发送事件的 observer {@link Error} 不改变 oneway 完成结果。
     */
    @Test
    void adapterObserverErrorShouldNotChangeBusinessCompletion() {
        SafetyGateway gateway = new SafetyGateway(false);
        AtomicInteger observerCalls = new AtomicInteger();
        RpcTransportObserver observer = event -> {
            if (event.type() == RpcTransportEventType.ONEWAY_SENT) {
                observerCalls.incrementAndGet();
                throw new AssertionError(FAILURE_SECRET + "-oneway");
            }
        };
        KafkaRpcAdapter adapter = new KafkaRpcAdapter(settings(), gateway, observer, timer.executor());

        adapter.oneway(request("observer-error", "service", "method")).toCompletableFuture().join();

        assertEquals(1, observerCalls.get());
        assertEquals(1L, adapter.snapshot().onewaySentCount());
        adapter.close();
        assertEquals(1, gateway.closeCount());
    }

    /**
     * 验证 request unsubscribe 失败不会提前删除 handler/route/refcount，后续重试仍真实取消订阅。
     */
    @Test
    void unregisterFailureShouldPreserveRegistrationForRetry() {
        SafetyGateway gateway = new SafetyGateway(true);
        KafkaRpcAdapter adapter = new KafkaRpcAdapter(settings(), gateway, timer.executor());
        adapter.securityMetadataVerifier(group.zn.zero.security.SecurityMetadataAssertion.verifier(
                group.zn.zero.security.SecurityMetadataAssertion.digest(java.util.Arrays.copyOf(new byte[] {1}, 32))));
        AtomicInteger handlerCalls = new AtomicInteger();
        adapter.register("service", "method", "request-topic", "request-group", request -> {
            handlerCalls.incrementAndGet();
            return CompletableFuture.completedFuture(null);
        });

        KafkaRpcResourceException failure = assertThrows(KafkaRpcResourceException.class,
                () -> adapter.unregister("service", "method"));

        assertEquals("unsubscribe kafka rpc request topic failed", failure.getMessage());
        assertNull(failure.getCause());
        assertEquals(0, failure.getSuppressed().length);
        assertFalse(failure.toString().contains(FAILURE_SECRET));
        assertEquals("1", adapter.snapshot().attributes().get("requestSubscriptionCount"));
        gateway.emitRequest(request("after-unregister-failure", "service", "method"));
        assertEquals(1, handlerCalls.get());

        adapter.unregister("service", "method");

        assertEquals(2, gateway.requestUnsubscribeCount());
        assertEquals(List.of(
                "request-topic#request-group",
                "request-topic#request-group"), gateway.requestUnsubscribeRoutes());
        assertEquals("0", adapter.snapshot().attributes().get("requestSubscriptionCount"));
        adapter.close();
        assertEquals(2, gateway.requestUnsubscribeCount());
        assertEquals(1, gateway.closeCount());
    }

    /**
     * 创建测试 adapter 配置。
     *
     * @return 非空、不可变、线程安全配置。
     */
    private KafkaRpcSettings settings() {
        return new KafkaRpcSettings(
                "localhost:9092",
                "adapter-safety-client",
                "adapter-safety-group",
                "adapter.safety",
                "adapter-safety-reply",
                8,
                Duration.ofMillis(10),
                Duration.ofSeconds(1),
                Map.of(),
                Map.of());
    }

    /**
     * 创建有效的 oneway 测试请求。
     *
     * @param correlationId 关联 ID；不可为空。
     * @param serviceName 服务名；不可为空。
     * @param methodName 方法名；不可为空。
     * @return 非空、线程安全请求。
     */
    private RpcRequest request(
            final String correlationId,
            final String serviceName,
            final String methodName) {
        return new RpcRequest(
                correlationId,
                "reply",
                serviceName,
                methodName,
                "trace",
                Instant.now().plusSeconds(30),
                RpcMode.ONEWAY, "", "", "",
                group.zn.zero.security.SecurityMetadataAssertion.signed(
                        new group.zn.zero.security.SecurityContext("test", Instant.now(),
                                Instant.now().plusSeconds(60), "kafka", "peer", "trusted", "trace", correlationId,
                                java.util.Set.of("rpc.invoke"), Map.of()), "test-assertion",
                        group.zn.zero.security.SecurityMetadataAssertion.digest(java.util.Arrays.copyOf(new byte[] {1}, 32))), new byte[0]);
    }

    /**
     * 支持 request 注销故障注入与消息回放的测试网关。
     *
     * @author zn
     */
    private static final class SafetyGateway implements KafkaRpcMessageGateway {

        /** 首次 request unsubscribe 是否注入 Error。 */
        private final boolean failFirstRequestUnsubscribe;

        /** request unsubscribe 次数。 */
        private final AtomicInteger requestUnsubscribeCount = new AtomicInteger();

        /** request unsubscribe 使用的 topic/group 有序记录。 */
        private final List<String> requestUnsubscribeRoutes = new CopyOnWriteArrayList<>();

        /** close 次数。 */
        private final AtomicInteger closeCount = new AtomicInteger();
        private final AtomicInteger replySubscriptions = new AtomicInteger();
        private final AtomicInteger sends = new AtomicInteger();

        /** 当前 request 消息监听器。 */
        private volatile KafkaRpcMessageListener requestListener;
        private final Map<List<String>, KafkaRpcMessageListener> groupListeners = new ConcurrentHashMap<>();

        /**
         * 创建测试网关。
         *
         * @param failFirstRequestUnsubscribe true 表示首次 request unsubscribe 抛出 Error。
         */
        private SafetyGateway(final boolean failFirstRequestUnsubscribe) {
            this.failFirstRequestUnsubscribe = failFirstRequestUnsubscribe;
        }

        /**
         * 立即完成消息发送。
         *
         * @param message Kafka 消息；不可为空。
         * @return 已成功完成阶段；不可为空，线程安全。
         */
        @Override
        public CompletionStage<Void> send(final KafkaRpcMessage message) {
            sends.incrementAndGet();
            return CompletableFuture.completedFuture(null);
        }

        /**
         * 接受默认 reply 订阅。
         *
         * @param topic reply topic；不可为空。
         * @param listener reply listener；不可为空。
         */
        @Override
        public void subscribe(final String topic, final KafkaRpcMessageListener listener) {
            replySubscriptions.incrementAndGet();
        }

        /**
         * 保存 request listener 以支持测试消息回放。
         *
         * @param topic request topic；不可为空。
         * @param group request group；不可为空。
         * @param listener request listener；不可为空。
         */
        @Override
        public void subscribe(
                final String topic,
                final String group,
                final KafkaRpcMessageListener listener) {
            requestListener = listener;
            groupListeners.put(List.of(topic, group), listener);
        }

        /**
         * 接受默认 reply 取消订阅。
         *
         * @param topic reply topic；不可为空。
         * @param listener reply listener；不可为空。
         */
        @Override
        public void unsubscribe(final String topic, final KafkaRpcMessageListener listener) {
        }

        /**
         * 首次按配置注入 Error，成功重试后清除 request listener。
         *
         * @param topic request topic；不可为空。
         * @param group request group；不可为空。
         * @param listener request listener；不可为空。
         * @throws AssertionError 配置首次故障注入时抛出。
         */
        @Override
        public void unsubscribe(
                final String topic,
                final String group,
                final KafkaRpcMessageListener listener) {
            int attempt = requestUnsubscribeCount.incrementAndGet();
            requestUnsubscribeRoutes.add(topic + "#" + group);
            if (failFirstRequestUnsubscribe && attempt == 1) {
                throw new AssertionError(FAILURE_SECRET + "-unsubscribe");
            }
            groupListeners.remove(List.of(topic, group), listener);
            requestListener = null;
        }

        /** 记录网关关闭。 */
        @Override
        public void close() {
            closeCount.incrementAndGet();
        }

        /**
         * 向当前 request listener 回放请求。
         *
         * @param request RPC 请求；不可为空。
         */
        private void emitRequest(final RpcRequest request) {
            deliver("request-topic", request);
        }

        private CompletionStage<Void> deliver(final String topic, final RpcRequest request) {
            return deliverTo(requestListener, topic, request);
        }

        private CompletionStage<Void> deliverToGroup(final String topic, final String group, final RpcRequest request) {
            return deliverTo(groupListeners.get(List.of(topic, group)), topic, request);
        }

        private CompletionStage<Void> deliverTo(final KafkaRpcMessageListener listener, final String topic, final RpcRequest request) {
            KafkaRpcEnvelopeCodec codec = new KafkaRpcEnvelopeCodec();
            return listener.onMessageAsync(new KafkaRpcMessage(topic, request.correlationId(), codec.encodeRequest(request)));
        }

        /**
         * 返回 request unsubscribe 次数。
         *
         * @return 调用次数；线程安全。
         */
        private int requestUnsubscribeCount() {
            return requestUnsubscribeCount.get();
        }

        /**
         * 返回 request unsubscribe 的 topic/group 有序快照。
         *
         * @return 有序、不可变、非空路由列表；线程安全。
         */
        private List<String> requestUnsubscribeRoutes() {
            return List.copyOf(requestUnsubscribeRoutes);
        }

        /**
         * 返回 close 次数。
         *
         * @return 调用次数；线程安全。
         */
        private int closeCount() {
            return closeCount.get();
        }
    }
}
