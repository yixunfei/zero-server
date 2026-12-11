package group.zn.zero.rpc.kafka;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import java.lang.reflect.Proxy;

import java.time.Duration;

import java.util.List;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;
import org.apache.kafka.clients.admin.Admin;
import org.apache.kafka.clients.admin.CreateTopicsOptions;
import org.apache.kafka.clients.admin.CreateTopicsResult;
import org.apache.kafka.clients.admin.DescribeTopicsOptions;
import org.apache.kafka.clients.admin.DescribeTopicsResult;
import org.apache.kafka.clients.admin.TopicDescription;
import org.apache.kafka.common.KafkaFuture;
import org.junit.jupiter.api.Test;

/** 受控Admin/单调时钟验证共享启动期限和关闭责任，不冒充真实broker通信。 @author zn */
class KafkaRpcTopicsTest {

    /** 第二阶段只使用剩余预算，临时Admin确实按配置关闭。 */
    @Test void sharesAbsoluteDeadlineAndClosesOwner() throws Exception {

        var clock = new AtomicLong();
        var closed = new AtomicInteger();
        Admin admin = proxy((method, args) -> switch (method) {
            case "describeTopics" -> {
                assertEquals(400, ((DescribeTopicsOptions) args[1]).timeoutMs());
                clock.addAndGet(TimeUnit.MILLISECONDS.toNanos(150));
                yield new Described();
            }
            case "createTopics" -> {
                assertEquals(250, ((CreateTopicsOptions) args[1]).timeoutMs());
                clock.addAndGet(TimeUnit.MILLISECONDS.toNanos(50));
                yield new Created();
            }
            case "close" -> {
                assertEquals(Duration.ofMillis(17), args[0]);
                closed.incrementAndGet();
                yield null;
            }
            default -> throw new AssertionError(method);
        });
        KafkaRpcTopics.prepare(Map.of(), List.of("request"), "reply", 400, 17, 16384, ignored -> admin, clock::get);
        assertEquals(1, closed.get());
    }

    /** 工厂和第一阶段耗时均计入总期限，过期后不创建reply；关闭异常不能掩盖原失败。 */
    @Test void expiryPreventsNextAcquisitionAndPreservesFailure() throws Exception {

        for (boolean expireInFactory : new boolean[] {false, true}) {
            var clock = new AtomicLong();
            var described = new AtomicInteger();
            var closed = new AtomicInteger();
            Admin admin = proxy((method, args) -> {
                if (method.equals("describeTopics")) {
                    described.incrementAndGet();
                    clock.addAndGet(TimeUnit.MILLISECONDS.toNanos(401));
                    return new Described();
                }
                if (method.equals("close")) {
                    closed.incrementAndGet();
                    throw new IllegalStateException("sensitive-provider-message");
                }
                throw new AssertionError("must not create topic after deadline");
            });
            var failure = assertThrows(ZeroException.class, () -> KafkaRpcTopics.prepare(Map.of(), List.of("request"), "reply", 400, 17, 16384, ignored -> {
                if (expireInFactory) clock.addAndGet(TimeUnit.MILLISECONDS.toNanos(401));
                return admin;
            }, clock::get));
            assertEquals("rpc topic preparation failed", failure.getMessage());
            assertEquals(1, failure.getSuppressed().length);
            assertEquals("rpc topic cleanup failed", failure.getSuppressed()[0].getMessage());
            assertEquals(expireInFactory ? 0 : 1, described.get());
            assertEquals(1, closed.get());
        }
    }

    /** 启动成功但关闭失败也必须拒绝，不能报告资源已准备成功。 */
    @Test void closeFailureAndInterruptedWaitAreVisible() throws Exception {

        var closed = new AtomicInteger();
        Admin failingClose = proxy((method, args) -> switch (method) {
            case "describeTopics" -> new Described();
            case "createTopics" -> new Created();
            case "close" -> throw new IllegalStateException("private");
            default -> throw new AssertionError(method);
        });
        assertEquals("rpc topic cleanup failed", assertThrows(ZeroException.class,
                () -> KafkaRpcTopics.prepare(Map.of(), List.of("request"), "reply", 400, 17, 16384, ignored -> failingClose, () -> 0)).getMessage());
        Admin interrupted = proxy((method, args) -> {
            if (method.equals("close")) { closed.incrementAndGet(); return null; }
            if (method.equals("describeTopics")) {
                Thread.currentThread().interrupt();
                return new Described(new org.apache.kafka.common.internals.KafkaFutureImpl<>());
            }
            throw new AssertionError(method);
        });
        try {
            assertEquals("rpc topic preparation interrupted", assertThrows(ZeroException.class,
                    () -> KafkaRpcTopics.prepare(Map.of(), List.of("request"), "reply", 400, 17, 16384, ignored -> interrupted, () -> 0)).getMessage());
            assertTrue(Thread.currentThread().isInterrupted());
            assertEquals(1, closed.get());
        } finally { Thread.interrupted(); }
    }

    private Admin proxy(final Invocation call) {
        return (Admin) Proxy.newProxyInstance(Admin.class.getClassLoader(), new Class<?>[] {Admin.class},
                (ignored, method, args) -> call.invoke(method.getName(), args));
    }

    /** 极小Admin调用探针，不访问网络。 */
    private interface Invocation { Object invoke(String name, Object[] args); }

    /** Kafka公开受保护结果构造，避免反射访问SDK内部字段。 */
    private static final class Described extends DescribeTopicsResult {
        private Described() { this(KafkaFuture.completedFuture(new TopicDescription("request", false, List.of()))); }
        private Described(final KafkaFuture<TopicDescription> future) { super(null, Map.of("request", future)); }
    }

    /** create.all只观察完成，无需生成不相关的topic元数据。 */
    private static final class Created extends CreateTopicsResult {
        private Created() { super(Map.of()); }
    }
}
