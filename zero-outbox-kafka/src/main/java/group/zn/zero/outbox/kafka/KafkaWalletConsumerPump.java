package group.zn.zero.outbox.kafka;

import java.time.Duration;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collection;
import java.util.HashMap;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.Executor;
import java.util.function.ToIntFunction;
import org.apache.kafka.clients.consumer.Consumer;
import org.apache.kafka.clients.consumer.ConsumerRecord;
import org.apache.kafka.clients.consumer.OffsetAndMetadata;
import org.apache.kafka.common.TopicPartition;

/** 单 poll owner 的有界分区泵；DB 工作期间暂停分区并继续 Kafka 心跳。 @author zn */
final class KafkaWalletConsumerPump {
    /** 所有 Kafka 操作只允许 poll 线程调用。 */
    private final Consumer<String, byte[]> consumer;
    /** 线程安全的业务事务与隔离端口。 */
    private final ToIntFunction<ConsumerRecord<String, byte[]>> handler;
    /** 组合根传入的有界执行域。 */
    private final Executor executor;
    /** 本代分区的顺序工作。 */
    private final Map<TopicPartition, PartitionWork> work = new HashMap<>();
    /** 已撤销 owner 的未完成工作仍占用发送槽；防止反复重平衡累积无界任务。 */
    private final Collection<CompletableFuture<Integer>> detached = new ArrayList<>();

    KafkaWalletConsumerPump(Consumer<String, byte[]> consumer,
            ToIntFunction<ConsumerRecord<String, byte[]>> handler, Executor executor) {
        this.consumer = consumer;
        this.handler = handler;
        this.executor = Objects.requireNonNull(executor, "executor");
    }

    /** 撤销分区后丢弃旧位点推进权，旧事务的幂等由 Mongo 保障。 */
    void revoke(Collection<TopicPartition> partitions) {
        for (var partition : partitions) {
            PartitionWork removed = work.remove(partition);
            if (removed != null && removed.future != null) detached.add(removed.future);
        }
    }

    /** 完成已确认工作后提交该分区连续位点；异常直接退出，由原位点恢复。 */
    void tick(Duration timeout) {
        detached.removeIf(CompletableFuture::isDone);
        for (var entry : new ArrayList<>(work.entrySet())) {
            PartitionWork current = entry.getValue();
            if (current.future != null && current.future.isDone()) {
                try {
                    current.future.join();
                } catch (java.util.concurrent.CompletionException failed) {
                    Duration delay;
                    if (failed.getCause() instanceof group.zn.zero.game.persistence.WalletConsumerRetryException retry) {
                        delay = retry.delay();
                    } else if (failed.getCause() instanceof RuntimeException) {
                        // 存储连尝试/隔离记录都不能确认时，保留原记录并暂停分区；不以进程重启代替心跳。
                        long ceiling = Math.min(60, 1L << Math.min(6, current.storageFailures++));
                        delay = Duration.ofSeconds(ceiling);
                        KafkaOutboxDiagnostics.INSTANCE.record(group.zn.zero.game.persistence.OutboxObserver.Signal.CONSUMER_RETRY,
                                null, 0, group.zn.zero.game.persistence.OutboxErrorCode.CONSUMER_APPLY_UNKNOWN);
                    } else throw failed;
                    current.nextAttemptNanos = System.nanoTime() + delay.toNanos();
                    current.future = null;
                    continue;
                }
                var record = current.records.getFirst();
                consumer.commitSync(Map.of(entry.getKey(), new OffsetAndMetadata(record.offset() + 1)));
                current.records.removeFirst();
                current.future = null;
                current.storageFailures = 0;
                if (current.records.isEmpty()) work.remove(entry.getKey());
            }
        }
        int active = detached.size() + (int) work.values().stream().filter(item -> item.future != null).count();
        for (var current : work.values()) {
            if (current.future == null && active < 4 && System.nanoTime() >= current.nextAttemptNanos) {
                var record = current.records.getFirst();
                current.future = CompletableFuture.supplyAsync(() -> handler.applyAsInt(record), executor);
                active++;
            }
        }
        int buffered = work.values().stream().mapToInt(item -> item.records.size()).sum();
        for (var partition : consumer.assignment()) {
            if (work.containsKey(partition) || buffered >= 16 || detached.size() >= 4) consumer.pause(java.util.List.of(partition));
            else consumer.resume(java.util.List.of(partition));
        }
        var records = consumer.poll(timeout);
        consumer.metrics().forEach((name, metric) -> {
            if ("records-lag-max".equals(name.name()) && metric.metricValue() instanceof Number value) {
                KafkaOutboxDiagnostics.INSTANCE.lag(value.doubleValue());
            }
        });
        for (var partition : records.partitions()) {
            var current = work.computeIfAbsent(partition, ignored -> new PartitionWork());
            current.records.addAll(records.records(partition));
            consumer.pause(java.util.List.of(partition));
        }
    }

    /** 单分区顺序记录；同一时刻最多一个事务执行。 */
    private static final class PartitionWork {
        /** 由 max.poll.records 限制的内存缓冲。 */
        private final ArrayDeque<ConsumerRecord<String, byte[]>> records = new ArrayDeque<>();
        /** 当前在 IO 执行域中的事务。 */
        private CompletableFuture<Integer> future;
        /** 仅进程内调度提示；重启后的实际预算由持久失败端口核验。 */
        private long nextAttemptNanos = Long.MIN_VALUE;
        /** Mongo 完全不可用时的本地有界退避；不冒充已持久的尝试预算。 */
        private int storageFailures;
    }
}
