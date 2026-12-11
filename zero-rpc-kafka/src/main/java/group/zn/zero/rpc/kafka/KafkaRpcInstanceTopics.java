package group.zn.zero.rpc.kafka;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.error.RpcErrorCode;
import java.time.Duration;
import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.function.Function;
import org.apache.kafka.clients.admin.Admin;
import org.apache.kafka.clients.admin.CreateTopicsOptions;
import org.apache.kafka.clients.admin.DeleteTopicsOptions;
import org.apache.kafka.clients.admin.DescribeTopicsOptions;
import org.apache.kafka.clients.admin.NewTopic;
import org.apache.kafka.common.KafkaFuture;

/**
 * 一次启动独占的请求/回复主题资源；只删除已确认由本句柄创建的主题，不删除共享主题。
 * 先关闭adapter/消费者再关闭本句柄。未知创建结果不能当作未创建，须按实例前缀人工核对。
 * 无自动重试，不修改broker全局设置；只短期使用Admin，运行期不持有其线程。
 * @author zn
 */
public final class KafkaRpcInstanceTopics implements AutoCloseable {
    private final Map<String, Object> properties;
    private final Function<Map<String, Object>, Admin> factory;
    private final int closeMillis;
    private final Set<String> created = new LinkedHashSet<>();
    private boolean closed;
    private RuntimeException closeFailure;

    private KafkaRpcInstanceTopics(final Map<String, Object> properties, final int closeMillis,
            final Function<Map<String, Object>, Admin> factory) {
        this.properties = Map.copyOf(properties); this.closeMillis = closeMillis;
        this.factory = java.util.Objects.requireNonNull(factory);
    }

    /**
     * 共用一个启动期限，先验证共享主题，再创建本次启动主题；材料须授权有限实例前缀的Create/Delete。
     * @param properties 预检后的客户端属性；复制且不输出，含秘密。
     * @param shared 只验证的固定请求主题，允许空；重复或与owned重叠时拒绝。
     * @param owned 本次随机启动代际独占的owner/reply主题，1..128；不能传入共享业务主题。
     * @param startupMillis 整体启动预算，1..300000毫秒。
     * @param closeMillis 删除及每个临时Admin关闭预算，1..300000毫秒。
     * @param envelopeBytes 消息边界，16384..1048576。
     * @return 独占句柄；幂等关闭，失败会保留并重抛。无业务资源转移。
     */
    public static KafkaRpcInstanceTopics open(final Map<String, Object> properties, final List<String> shared,
            final List<String> owned, final int startupMillis, final int closeMillis, final int envelopeBytes) {
        return open(properties, shared, owned, startupMillis, closeMillis, envelopeBytes, Admin::create);
    }

    /**
     * 校验部署者预建的主题，只描述主题并关闭临时Admin。
     * @param properties Kafka部署参数，不可为空。
     * @param shared 已预建的共享主题，至少一个。
     * @param startupMillis 整体校验预算，1..300000毫秒。
     * @param closeMillis 临时Admin关闭预算，1..300000毫秒。
     */
    public static void verifyShared(final Map<String, Object> properties, final List<String> shared,
            final int startupMillis, final int closeMillis) {
        openTopics(properties, shared, List.of(), startupMillis, closeMillis, 16384, Admin::create).close();
    }

    /** 包内工厂只用于确定性provider故障验证。 */
    static KafkaRpcInstanceTopics open(final Map<String, Object> properties, final List<String> shared,
            final List<String> owned, final int startupMillis, final int closeMillis, final int envelopeBytes,
            final Function<Map<String, Object>, Admin> factory) {
        if (owned.isEmpty()) throw new IllegalArgumentException("invalid RPC instance topic configuration");
        return openTopics(properties, shared, owned, startupMillis, closeMillis, envelopeBytes, factory);
    }

    private static KafkaRpcInstanceTopics openTopics(final Map<String, Object> properties, final List<String> shared,
            final List<String> owned, final int startupMillis, final int closeMillis, final int envelopeBytes,
            final Function<Map<String, Object>, Admin> factory) {
        var stable = List.copyOf(shared); var exclusive = List.copyOf(owned);
        var all = new ArrayList<>(stable); all.addAll(exclusive);
        if (all.isEmpty() || exclusive.size() > 128 || Set.copyOf(all).size() != all.size()
                || startupMillis < 1 || startupMillis > 300000 || closeMillis < 1 || closeMillis > 300000
                || envelopeBytes < 16384 || envelopeBytes > 1048576
                || all.stream().anyMatch(name -> !name.matches("[a-zA-Z0-9._-]{1,249}") || name.equals(".") || name.equals(".."))) {
            throw new IllegalArgumentException("invalid RPC instance topic configuration");
        }
        var owner = new KafkaRpcInstanceTopics(properties, closeMillis, factory);
        try { owner.start(stable, exclusive, startupMillis, envelopeBytes); return owner; }
        catch (RuntimeException | Error failure) {
            try { owner.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    private void start(final List<String> shared, final List<String> owned, final int startupMillis, final int envelopeBytes) {
        long deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(startupMillis);
        Admin admin = null;
        Map<String, ? extends KafkaFuture<?>> futures = Map.of();
        Throwable failure = null;
        try {
            admin = factory.apply(properties);
            if (!shared.isEmpty()) admin.describeTopics(shared, new DescribeTopicsOptions().timeoutMs(millis(deadline)))
                    .allTopicNames().get(remaining(deadline), TimeUnit.NANOSECONDS);
            if (!owned.isEmpty()) {
                var topics = owned.stream().map(name -> new NewTopic(name, 1, (short) 1).configs(
                        Map.of("retention.ms", "600000", "max.message.bytes", Integer.toString(envelopeBytes)))).toList();
                var result = admin.createTopics(topics, new CreateTopicsOptions().timeoutMs(millis(deadline)));
                futures = result.values();
                result.all().get(remaining(deadline), TimeUnit.NANOSECONDS);
            }
        } catch (InterruptedException interrupted) {
            Thread.currentThread().interrupt(); failure = unavailable("RPC instance topic startup interrupted; creation may be unknown");
        } catch (java.util.concurrent.ExecutionException | TimeoutException | RuntimeException invalid) {
            failure = unavailable("RPC instance topic startup failed; creation may be unknown");
        } catch (Error invalid) { failure = invalid; }
        finally {
            if (admin != null) {
                try { admin.close(Duration.ofMillis(closeMillis)); }
                catch (RuntimeException | Error cleanup) {
                    var safe = unavailable("RPC instance topic admin close failed");
                    if (failure == null) failure = safe; else failure.addSuppressed(safe);
                }
            }
            for (var entry : futures.entrySet()) if (entry.getValue().isDone() && !entry.getValue().isCompletedExceptionally()
                    && !entry.getValue().isCancelled()) created.add(entry.getKey());
        }
        rethrow(failure);
    }

    /** 同步有界释放，仅删除已确认创建的精确名称；从未创建、碰撞和共享主题均不删除。 */
    @Override public synchronized void close() {
        if (closed) { if (closeFailure != null) throw closeFailure; return; }
        closed = true;
        if (created.isEmpty()) return;
        Admin admin = null; Throwable failure = null;
        long deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(closeMillis);
        try {
            admin = factory.apply(properties);
            admin.deleteTopics(List.copyOf(created), new DeleteTopicsOptions().timeoutMs(millis(deadline)))
                    .all().get(remaining(deadline), TimeUnit.NANOSECONDS);
        } catch (InterruptedException interrupted) {
            Thread.currentThread().interrupt(); failure = unavailable("RPC instance topic removal interrupted");
        } catch (java.util.concurrent.ExecutionException | TimeoutException | RuntimeException invalid) {
            failure = unavailable("RPC instance topic removal failed; inspect owned instance topics");
        } catch (Error invalid) { failure = invalid; }
        finally {
            if (admin != null) {
                try { admin.close(Duration.ofMillis(closeMillis)); }
                catch (RuntimeException | Error cleanup) {
                    var safe = unavailable("RPC instance topic admin close failed");
                    if (failure == null) failure = safe; else failure.addSuppressed(safe);
                }
            }
        }
        if (failure != null) closeFailure = failure instanceof RuntimeException runtime ? runtime : unavailable("RPC instance topic removal failed");
        rethrow(failure);
    }

    private static long remaining(final long deadline) throws TimeoutException {
        long remaining = deadline - System.nanoTime();
        if (remaining <= 0) throw new TimeoutException("RPC instance topic budget exhausted");
        return remaining;
    }
    private static int millis(final long deadline) throws TimeoutException {
        return (int) Math.max(1, (remaining(deadline) + 999999) / 1000000);
    }
    private static void rethrow(final Throwable failure) {
        if (failure instanceof Error error) throw error;
        if (failure instanceof RuntimeException runtime) throw runtime;
    }
    private static ZeroException unavailable(final String message) { return ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE, message, null); }
}
