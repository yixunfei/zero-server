package group.zn.zero.rpc.query;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.RpcResponse;
import group.zn.zero.rpc.codec.RpcPayloadCodec;
import group.zn.zero.rpc.common.RpcResult;
import group.zn.zero.rpc.descriptor.RpcServiceIntrospector;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.kafka.KafkaRpcAdapter;
import group.zn.zero.rpc.kafka.KafkaRpcConsumerExecution;
import group.zn.zero.rpc.kafka.KafkaRpcSettings;
import group.zn.zero.rpc.observer.RpcTransportObserver;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityMetadataAssertion;
import group.zn.zero.security.SecurityMetadataSnapshot;
import java.nio.file.Path;
import java.time.Duration;
import java.time.Instant;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;
import org.apache.kafka.clients.producer.KafkaProducer;
import org.apache.kafka.clients.producer.ProducerRecord;
import org.apache.kafka.common.errors.TopicAuthorizationException;
import org.junit.jupiter.api.Test;

/** 必须显式启用且配置真实认证 broker；验证消息权限与 pending 生命周期。 @author zn */
class QueryKafkaExternalIT {
    /** 注入业务仍经过真实认证/codec；并发请求和独占 caller 响应不串线。 */
    @Test void injectedServiceAndIndependentCallers() throws Exception {
        QueryService service = request -> CompletableFuture.completedFuture(
                RpcResult.success(new EchoResponse("custom:" + request.text())));
        try (var provider = new QueryRuntime(config("provider"), service);
                var first = new QueryRuntime(config("caller"));
                var second = new QueryRuntime(config("caller"))) {
            warmup(first, "custom:ready");
            var requests = new java.util.ArrayList<CompletableFuture<RpcResult<EchoResponse>>>();
            for (int i = 0; i < 12; i++) requests.add((i % 2 == 0 ? first : second).echo("message-" + i).toCompletableFuture());
            for (int i = 0; i < requests.size(); i++) {
                assertEquals("custom:message-" + i, requests.get(i).get(5, TimeUnit.SECONDS).orThrow().text());
            }
            assertEquals(0, provider.inFlight());
            assertEquals(0, first.snapshot().pendingSize());
            assertEquals(0, second.snapshot().pendingSize());
        }
    }

    /** 关闭先等待真实阶段，再释放 transport；不取消借用业务阶段。 */
    @Test void providerCloseDrainsInjectedWork() throws Exception {
        var holding = new AtomicBoolean();
        var held = new CompletableFuture<RpcResult<EchoResponse>>();
        QueryService service = request -> holding.get() ? held : echo(request);
        try (var provider = new QueryRuntime(config("provider"), service);
                var caller = new QueryRuntime(config("caller"))) {
            warmup(caller, "ready");
            holding.set(true);
            var result = caller.echo("held").toCompletableFuture();
            awaitInflight(provider);
            var failure = new AtomicReference<Throwable>();
            var closing = new java.util.concurrent.CountDownLatch(1);
            Thread closer = Thread.ofPlatform().start(() -> {
                closing.countDown();
                try { provider.close(); }
                catch (RuntimeException ex) { failure.set(ex); }
            });
            assertTrue(closing.await(1, TimeUnit.SECONDS));
            // completion 前仍持有真实额度；延后业务完成使关闭路径实际等待。
            Thread.sleep(150);
            assertTrue(closer.isAlive());
            assertEquals(1, provider.inFlight());
            assertFalse(held.isCancelled());
            held.complete(RpcResult.success(new EchoResponse("held")));
            closer.join(15000);
            assertFalse(closer.isAlive());
            assertEquals(null, failure.get());
            // 业务排空不承诺响应 ack 成功；正常路径应收到结果或明确远程失败，不能挂起。
            assertTrue(result.get(5, TimeUnit.SECONDS).success());
            assertEquals(0, provider.inFlight());
            assertTrue(provider.snapshot().closed());
            caller.close();
            assertThrows(RuntimeException.class, () -> caller.echo("closed"));
        }
    }

    /** 已开始业务超过期限，调用方结果未知；关闭排空超时仍释放 transport。 */
    @Test void slowBusinessTimeoutAndDrainFailureRemainExplicit() throws Exception {
        var holding = new AtomicBoolean();
        var held = new CompletableFuture<RpcResult<EchoResponse>>();
        try (var provider = new QueryRuntime(config("provider"), request -> holding.get() ? held : echo(request));
                var caller = new QueryRuntime(config("caller"))) {
            warmup(caller, "ready");
            holding.set(true);
            var result = caller.echo("slow").toCompletableFuture();
            awaitInflight(provider);
            assertEquals(RpcErrorCode.REQUEST_TIMEOUT.code(), result.get(5, TimeUnit.SECONDS).errorCode().code());
            assertEquals(1, provider.inFlight());
            assertFalse(held.isDone());
            long started = System.nanoTime();
            var failure = assertThrows(group.zn.zero.core.error.ZeroException.class, provider::close);
            assertTrue(failure.getCause() instanceof java.util.concurrent.TimeoutException);
            assertTrue(Duration.ofNanos(System.nanoTime() - started).toSeconds() < 18);
            assertTrue(provider.snapshot().closed());
            assertFalse(held.isCancelled());
            held.complete(RpcResult.success(new EchoResponse("late")));
            assertEquals(0, provider.inFlight());
            assertEquals(0, caller.snapshot().pendingSize());
        }
    }

    /** 非法角色绑定在取得任何 broker 资源前拒绝。 */
    @Test void roleMismatchRejectedBeforeStartup() {
        assertThrows(RuntimeException.class, () -> new QueryRuntime(config("provider"), null));
        assertThrows(RuntimeException.class, () -> new QueryRuntime(config("caller"), QueryKafkaExternalIT::echo));
    }

    /** 中断关闭保留中断与因果，仍关闭自有 transport；caller 关闭结束未决本地等待。 */
    @Test void interruptedDrainAndCallerClosePreserveUnknownOutcome() throws Exception {
        var holding = new AtomicBoolean();
        var held = new CompletableFuture<RpcResult<EchoResponse>>();
        try (var provider = new QueryRuntime(config("provider"), request -> holding.get() ? held : echo(request));
                var caller = new QueryRuntime(config("caller"))) {
            warmup(caller, "ready");
            holding.set(true);
            var result = caller.echo("interrupted").toCompletableFuture();
            awaitInflight(provider);
            caller.close();
            assertFalse(result.get(5, TimeUnit.SECONDS).success());
            assertEquals(0, caller.snapshot().pendingSize());
            Thread.currentThread().interrupt();
            try {
                var failure = assertThrows(group.zn.zero.core.error.ZeroException.class, provider::close);
                assertTrue(failure.getCause() instanceof InterruptedException);
                assertTrue(Thread.currentThread().isInterrupted());
                assertTrue(provider.snapshot().closed());
                assertFalse(held.isCancelled());
            } finally {
                Thread.interrupted();
                held.complete(RpcResult.success(new EchoResponse("late")));
            }
        }
    }

    private static CompletableFuture<RpcResult<EchoResponse>> echo(final EchoRequest request) {
        return CompletableFuture.completedFuture(RpcResult.success(new EchoResponse(request.text())));
    }

    private static void warmup(final QueryRuntime caller, final String expected) throws Exception {
        for (int attempt = 0; attempt < 3; attempt++) {
            var result = caller.echo("ready").toCompletableFuture().get(5, TimeUnit.SECONDS);
            if (result.success()) { assertEquals(expected, result.orThrow().text()); return; }
        }
        throw new AssertionError("explicit fixture readiness queries failed");
    }

    private static void awaitInflight(final QueryRuntime provider) throws InterruptedException {
        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(3);
        while (provider.inFlight() == 0 && System.nanoTime() < deadline) Thread.sleep(10);
        assertEquals(1, provider.inFlight());
    }

    /** 真实 provider 拒绝伪造/过期/越权身份、畸形与超限 payload。 */
    @Test void brokerRejectsInvalidIdentityAndPayload() throws Exception {
        try (QueryRuntime provider = new QueryRuntime(config("provider")); RawCaller caller = new RawCaller()) {
            caller.warmup();
            byte[] payload = payload("中文😀");
            for (SecurityMetadataSnapshot metadata : new SecurityMetadataSnapshot[]{null,
                    caller.metadata("other", Set.of(QueryGuard.PERMISSION), caller.config.assertion(), false),
                    caller.metadata("rpc-caller", Set.of("other"), caller.config.assertion(), false),
                    caller.metadata("rpc-caller", Set.of(QueryGuard.PERMISSION),
                            SecurityMetadataAssertion.digest(new byte[32]), false),
                    caller.metadata("rpc-caller", Set.of(QueryGuard.PERMISSION), caller.config.assertion(), true)}) {
                assertEquals(RpcErrorCode.INVALID_REQUEST.code(), caller.invoke(payload, metadata).errorCode().code());
            }
            for (byte[] invalid : new byte[][]{new byte[5000], new byte[]{1, 2, 1, (byte) 0xff},
                    new byte[]{1, 2, 0, 1}, new byte[]{1, 1, 0, 1}}) {
                assertNotEquals(SystemErrorCode.OK.code(), caller.invoke(invalid, caller.validMetadata()).errorCode().code());
            }
            assertEquals(0, caller.adapter.snapshot().pendingSize());
            assertTrue(provider.snapshot().requestReceivedCount() >= 10);
        }
    }

    /** 无 provider 时取消/超时仍回收 pending；关闭后也不残留请求。 */
    @Test void absentProviderTimeoutAndCancellationReleasePending() throws Exception {
        try (RawCaller caller = new RawCaller()) {
            long started = System.nanoTime();
            var cancelled = caller.adapter.request(caller.request(payload("cancel"), caller.validMetadata())).toCompletableFuture();
            assertTrue(cancelled.cancel(true));
            assertEquals(0, caller.adapter.snapshot().pendingSize());
            var timed = caller.adapter.request(caller.request(payload("timeout"), caller.validMetadata())).toCompletableFuture();
            var failure = assertThrows(java.util.concurrent.ExecutionException.class, () -> timed.get(5, TimeUnit.SECONDS));
            assertTrue(failure.getCause() instanceof group.zn.zero.core.error.ZeroException);
            assertEquals(RpcErrorCode.REQUEST_TIMEOUT.code(),
                    ((group.zn.zero.core.error.ZeroException) failure.getCause()).errorCode().code());
            assertEquals(0, caller.adapter.snapshot().pendingSize());
            assertTrue(Duration.ofNanos(System.nanoTime() - started).toMillis() < 5500);
        }
    }

    /** caller 不允许向自己的 reply topic 写入伪响应，真正依靠 broker ACL 拒绝。 */
    @Test void callerCannotForgeReply() throws Exception {
        try (RawCaller caller = new RawCaller()) {
            Map<String, Object> props = caller.config.clientProperties();
            props.put("key.serializer", "org.apache.kafka.common.serialization.StringSerializer");
            props.put("value.serializer", "org.apache.kafka.common.serialization.ByteArraySerializer");
            props.put("max.block.ms", "3000");
            try (var producer = new KafkaProducer<String, byte[]>(props)) {
                Exception failure = assertThrows(Exception.class, () -> producer.send(
                        new ProducerRecord<>(caller.settings.replyTopic(), "forged", new byte[]{1})).get(5, TimeUnit.SECONDS));
                Throwable cause = failure;
                while (cause.getCause() != null) cause = cause.getCause();
                assertTrue(cause instanceof TopicAuthorizationException, cause.getClass().getName());
            }
        }
    }

    private static QuerySettings config(final String role) {
        assertTrue(Boolean.getBoolean("zero.external.tests"), "external-tests must be enabled");
        String file = System.getenv("ZERO_RPC_" + role.toUpperCase(java.util.Locale.ROOT) + "_CONFIG");
        assertTrue(file != null && !file.isBlank(), "external query configuration required");
        return QuerySettings.load(Path.of(file), role);
    }

    private static byte[] payload(final String text) {
        var descriptor = RpcServiceIntrospector.describe(QueryService.class, QueryCodecs.create()).methods().getFirst();
        return RpcPayloadCodec.encodeArguments(descriptor, new Object[]{new EchoRequest(text)});
    }

    /** 真实 adapter 调用夹具，材料与线程均有明确所有者。 */
    private static final class RawCaller implements AutoCloseable {
        /** 外部 caller 材料。 */
        private final QuerySettings config = config("caller");
        /** 实例独占设置。 */
        private final KafkaRpcSettings settings = config.kafka(UUID.randomUUID().toString().replace("-", ""));
        /** 自有受管执行器。 */
        private final ZeroRuntimeExecutors executors = ZeroRuntimeExecutors.localPrototype("query-it", 1);
        /** 真实 Kafka adapter。 */
        private final KafkaRpcAdapter adapter;

        private RawCaller() {
            try {
                QueryTopics.prepare(config, settings);
                adapter = new KafkaRpcAdapter(settings, RpcTransportObserver.noop(),
                        KafkaRpcConsumerExecution.partitionOrdered(executors.remoteIoExecutor()), executors.scheduledExecutor("query-it"));
            } catch (RuntimeException | Error failure) {
                executors.close();
                throw failure;
            }
        }

        private SecurityMetadataSnapshot validMetadata() {
            return metadata("rpc-caller", Set.of(QueryGuard.PERMISSION), config.assertion(), false);
        }

        private SecurityMetadataSnapshot metadata(final String subject, final Set<String> permissions,
                final SecurityMetadataAssertion signer, final boolean expired) {
            Instant issued = Instant.now().minusSeconds(expired ? 120 : 1);
            var context = new SecurityContext(subject, issued, issued.plusSeconds(60), "kafka", "broker", "broker",
                    "query-it", "query-it", permissions, Map.of());
            return SecurityMetadataAssertion.signed(context, "query-it", signer);
        }

        private RpcRequest request(final byte[] bytes, final SecurityMetadataSnapshot metadata) {
            return new RpcRequest(UUID.randomUUID().toString(), settings.replyTopic(), "prototype.query:v1", "1",
                    "query-it", Instant.now().plusSeconds(3), RpcMode.REQUEST_RESPONSE, "", "", "", metadata, bytes);
        }

        private RpcResponse invoke(final byte[] bytes, final SecurityMetadataSnapshot metadata) throws Exception {
            return adapter.request(request(bytes, metadata)).toCompletableFuture().get(5, TimeUnit.SECONDS);
        }

        private void warmup() throws Exception {
            // 显式验收准备阶段，最多三次独立只读调用；产品 runtime 不自动重试。
            RpcResponse response = null;
            for (int i = 0; i < 3; i++) {
                response = invoke(payload("ready"), validMetadata());
                if (response.errorCode().code().equals(SystemErrorCode.OK.code())) return;
            }
            assertEquals(SystemErrorCode.OK.code(), response.errorCode().code());
        }

        /** 关闭真实 transport 后关闭受管线程；失败继续执行第二步。 */
        @Override public void close() {
            try { adapter.close(); }
            finally { executors.close(); }
        }
    }
}
