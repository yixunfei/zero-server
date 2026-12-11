package group.zn.zero.rpc.kafka;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.error.RpcErrorCode;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.function.Function;
import java.util.function.LongSupplier;
import org.apache.kafka.clients.admin.Admin;
import org.apache.kafka.clients.admin.CreateTopicsOptions;
import org.apache.kafka.clients.admin.DescribeTopicsOptions;
import org.apache.kafka.clients.admin.NewTopic;

/** 显式验证请求 topic 并创建本实例 reply；凭据需具备受控前缀权限。 @author zn */
public final class KafkaRpcTopics {
    private KafkaRpcTopics() { }

    /**
     * 验证已部署请求主题并创建独占实例回复主题，共用启动期限，Admin始终由本方法关闭。
     * @param properties 已预检客户端属性，含秘密，只用于工厂，不输出原值。
     * @param requests 非空请求主题清单，重复主题在调用方合并；不自动创建业务主题。
     * @param reply 本实例独占回复主题，不能复用已有实例主题。
     * @param startupMillis 总启动预算，1..300000毫秒。
     * @param closeMillis 临时Admin关闭预算，1..300000毫秒，另计。
     * @param envelopeBytes 所选消息字节边界，16384..1048576。
     */
    public static void prepare(final Map<String, Object> properties, final List<String> requests,
            final String reply, final int startupMillis, final int closeMillis, final int envelopeBytes) {
        prepare(properties, requests, reply, startupMillis, closeMillis, envelopeBytes, Admin::create, System::nanoTime);
    }

    /** 包内工厂/时钟用于确定性验证；生产入口仍使用真实Admin及单调时钟。 */
    static void prepare(final Map<String, Object> properties, final List<String> requests,
            final String reply, final int startupMillis, final int closeMillis, final int envelopeBytes,
            final Function<Map<String, Object>, Admin> factory, final LongSupplier clock) {
        var inputs = Map.copyOf(properties);
        var topics = List.copyOf(requests);
        if (topics.isEmpty() || startupMillis < 1 || startupMillis > 300000 || closeMillis < 1 || closeMillis > 300000
                || envelopeBytes < 16384 || envelopeBytes > 1048576 || reply == null || reply.isBlank()) {
            throw new IllegalArgumentException("invalid RPC topic startup configuration");
        }
        for (String topic : topics) if (topic.isBlank()) throw new IllegalArgumentException("empty RPC topic");
        long started = clock.getAsLong();
        long budget = TimeUnit.MILLISECONDS.toNanos(startupMillis);
        Admin admin = null;
        Throwable failed = null;
        try {
            admin = factory.apply(inputs);
            admin.describeTopics(topics, new DescribeTopicsOptions().timeoutMs(
                    remainingMillis(started, budget, clock))).allTopicNames()
                    .get(remaining(started, budget, clock), TimeUnit.NANOSECONDS);
            NewTopic replyTopic = new NewTopic(reply, 1, (short) 1)
                    .configs(Map.of("retention.ms", "600000", "max.message.bytes", Integer.toString(envelopeBytes)));
            admin.createTopics(List.of(replyTopic), new CreateTopicsOptions().timeoutMs(remainingMillis(started, budget, clock)))
                    .all().get(remaining(started, budget, clock), TimeUnit.NANOSECONDS);
            remaining(started, budget, clock);
        } catch (InterruptedException failure) {
            Thread.currentThread().interrupt();
            failed = unavailable("rpc topic preparation interrupted");
        } catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException | RuntimeException failure) {
            failed = unavailable("rpc topic preparation failed");
        } catch (Error failure) {
            failed = failure;
        } finally {
            if (admin != null) {
                try { admin.close(Duration.ofMillis(closeMillis)); }
                catch (RuntimeException | Error cleanup) {
                    var safe = unavailable("rpc topic cleanup failed");
                    if (failed == null) failed = safe;
                    else failed.addSuppressed(safe);
                }
            }
        }
        if (failed instanceof Error error) throw error;
        if (failed != null) throw (RuntimeException) failed;
    }

    private static long remaining(final long started, final long budget, final LongSupplier clock) throws TimeoutException {
        long left = budget - (clock.getAsLong() - started);
        if (left <= 0) throw new TimeoutException("rpc startup deadline exceeded");
        return left;
    }

    private static int remainingMillis(final long started, final long budget, final LongSupplier clock) throws TimeoutException {
        long nanos = remaining(started, budget, clock);
        return (int) Math.max(1, TimeUnit.NANOSECONDS.toMillis(nanos) + (nanos % 1_000_000 == 0 ? 0 : 1));
    }

    /** 不透出 broker 或认证异常原文。 */
    private static ZeroException unavailable(final String message) {
        return ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE, message, null);
    }
}
