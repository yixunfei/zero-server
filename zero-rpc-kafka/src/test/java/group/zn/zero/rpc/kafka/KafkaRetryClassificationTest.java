package group.zn.zero.rpc.kafka;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.RpcCallOptions;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.client.RpcClientFactory;
import group.zn.zero.rpc.client.RpcRetryExecutor;
import group.zn.zero.rpc.client.RpcRetryPolicy;
import group.zn.zero.rpc.codec.RpcCodecRegistry;
import group.zn.zero.rpc.common.RpcMethod;
import group.zn.zero.rpc.common.RpcService;
import group.zn.zero.rpc.common.RpcResult;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.observer.RpcTransportObserver;
import java.time.Duration;
import java.time.Instant;
import java.util.Map;
import java.util.Properties;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.apache.kafka.clients.consumer.Consumer;
import org.apache.kafka.clients.producer.MockProducer;
import org.apache.kafka.clients.producer.Producer;
import org.apache.kafka.common.errors.AuthenticationException;
import org.apache.kafka.common.errors.TimeoutException;
import org.apache.kafka.common.serialization.ByteArraySerializer;
import org.apache.kafka.common.serialization.StringSerializer;
import org.junit.jupiter.api.Test;

/** 原生producer分类、真实Adapter预算与common代理交汇；受控客户端，不冒充broker通信。 @author zn */
class KafkaRetryClassificationTest {
    /** 异步发送分类只保留安全码，不能保存原生异常正文或cause图。 */
    @Test void nativeSendPreservesOnlyExplicitTransientCategory() {
        for (RuntimeException failure : new RuntimeException[] {
                new TimeoutException("private-marker"), new AuthenticationException("private-marker"),
                new IllegalStateException("private-marker")}) {
            var producer = new MockProducer<String, byte[]>(false, null, new StringSerializer(), new ByteArraySerializer());
            KafkaRpcClientFactory factory = new KafkaRpcClientFactory() {
                @Override public Producer<String, byte[]> createProducer(final Properties values) { return producer; }
                @Override public Consumer<String, byte[]> createConsumer(final Properties values) { throw new AssertionError("not selected"); }
            };
            try (var gateway = new ApacheKafkaRpcMessageGateway(settings(1), RpcTransportObserver.noop(), factory)) {
                var future = gateway.send(new KafkaRpcMessage("topic", "key", new byte[0])).toCompletableFuture();
                assertTrue(producer.errorNext(failure));
                var exception = (ZeroException) assertThrows(CompletionException.class, future::join).getCause();
                assertEquals(failure instanceof TimeoutException ? RpcErrorCode.TRANSIENT_TRANSPORT_FAILURE
                        : RpcErrorCode.TRANSPORT_UNAVAILABLE, exception.errorCode());
                assertNull(exception.getCause());
                assertEquals(0, exception.getSuppressed().length);
                assertFalse(exception.toString().contains("private-marker"));
                producer.sendException = failure;
                var synchronous = gateway.send(new KafkaRpcMessage("topic", "key", new byte[0])).toCompletableFuture();
                var syncFailure = (ZeroException) assertThrows(CompletionException.class, synchronous::join).getCause();
                assertEquals(exception.errorCode(), syncFailure.errorCode());
                assertNull(syncFailure.getCause());
            }
        }
    }

    /** 传输保留已分类暂时错误，但认证失败仅发送一次。 */
    @Test void adapterAndProxyRespectTransientVersusAuthenticationFailure() throws Exception {
        for (RuntimeException failure : new RuntimeException[] {new TimeoutException("private"), new AuthenticationException("private")}) {
            var timer = new ScheduledThreadPoolExecutor(1);
            timer.setRemoveOnCancelPolicy(true);
            var gateway = new Gateway(KafkaRpcResourceException.sendFailure(failure));
            try (var worker = Executors.newSingleThreadExecutor();
                    var retries = new RpcRetryExecutor(new RpcRetryPolicy(2, 300, 10, 10, 0), 2, worker, timer);
                    var adapter = new KafkaRpcAdapter(settings(2), gateway, timer)) {
                var client = client(adapter, retries);
                var result = client.read().toCompletableFuture().get(3, TimeUnit.SECONDS);
                int expected = failure instanceof TimeoutException ? 2 : 1;
                assertEquals(expected, gateway.sends.get());
                assertEquals(expected, result.attempts().attempts());
                assertEquals(expected, result.attempts().unknownOutcomes());
                assertEquals(0, adapter.snapshot().pendingSize());
            } finally { timer.shutdownNow(); assertTrue(timer.awaitTermination(3, TimeUnit.SECONDS)); }
        }
    }

    /** 真实pending容量拒绝不会被代理重发；取消观察后原名额归还。 */
    @Test void realPendingCapacityDoesNotCauseRetryAmplification() throws Exception {
        var timer = new ScheduledThreadPoolExecutor(1);
        timer.setRemoveOnCancelPolicy(true);
        var gateway = new Gateway(null);
        try (var worker = Executors.newSingleThreadExecutor();
                var retries = new RpcRetryExecutor(new RpcRetryPolicy(2, 300, 10, 10, 0), 2, worker, timer);
                var adapter = new KafkaRpcAdapter(settings(1), gateway, timer)) {
            var occupied = adapter.request(new RpcRequest("occupied", "reply", "read:v1", "1", "trace",
                    Instant.now().plusSeconds(2), RpcMode.REQUEST_RESPONSE, new byte[0])).toCompletableFuture();
            var result = client(adapter, retries).read().toCompletableFuture().get(3, TimeUnit.SECONDS);
            assertEquals(RpcErrorCode.TRANSPORT_UNAVAILABLE, result.errorCode());
            assertEquals(1, result.attempts().attempts());
            assertEquals(1, gateway.sends.get(), "only the original occupied request reached producer");
            assertTrue(occupied.cancel(false));
            assertEquals(0, adapter.snapshot().pendingSize());
        } finally { timer.shutdownNow(); assertTrue(timer.awaitTermination(3, TimeUnit.SECONDS)); }
    }

    private static Read client(final KafkaRpcAdapter adapter, final RpcRetryExecutor retries) {
        return new RpcClientFactory(adapter, new RpcCodecRegistry(), RpcCallOptions.defaults().withTimeoutMillis(1000),
                new group.zn.zero.rpc.DefaultRpcCorrelationIdGenerator("classification"), null, retries).create(Read.class);
    }

    private static KafkaRpcSettings settings(final int capacity) {
        return new KafkaRpcSettings("localhost:9092", "classification", "group", "prefix", "reply", capacity,
                Duration.ofMillis(10), Duration.ofSeconds(1), Map.of(), Map.of());
    }

    /** 无业务载荷的声明只读接口。 @author zn */
    @RpcService(name = "read") interface Read {
        /** @return 可取消的只读结果。 */
        @RpcMethod(id = 1, idempotent = true) CompletionStage<RpcResult<Void>> read();
    }

    /** 只替换broker IO，Adapter登记、错误映射、时间轮和代理保持生产实现。 @author zn */
    private static final class Gateway implements KafkaRpcMessageGateway {
        private final RuntimeException failure;
        private final AtomicInteger sends = new AtomicInteger();
        private Gateway(final RuntimeException failure) { this.failure = failure; }
        @Override public CompletionStage<Void> send(final KafkaRpcMessage message) {
            sends.incrementAndGet();
            return failure == null ? CompletableFuture.completedFuture(null) : CompletableFuture.failedFuture(failure);
        }
        @Override public void subscribe(final String topic, final KafkaRpcMessageListener listener) { }
        @Override public void unsubscribe(final String topic, final KafkaRpcMessageListener listener) { }
        @Override public void close() { }
    }
}
