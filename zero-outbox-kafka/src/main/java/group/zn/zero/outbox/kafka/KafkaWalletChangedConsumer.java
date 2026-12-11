package group.zn.zero.outbox.kafka;

import group.zn.zero.game.persistence.WalletChangeProjectionPort;
import group.zn.zero.game.persistence.WalletConsumerFailure;
import group.zn.zero.game.persistence.WalletConsumerFailurePort;
import group.zn.zero.game.persistence.WalletProjectionResult;
import group.zn.zero.game.persistence.WalletConsumerConflictException;
import group.zn.zero.game.persistence.OutboxObserver;
import group.zn.zero.game.persistence.OutboxErrorCode;
import java.time.Duration;
import java.util.HashMap;
import java.util.Map;
import java.util.Objects;
import java.util.function.BooleanSupplier;
import java.util.concurrent.atomic.AtomicReference;
import java.util.concurrent.atomic.AtomicBoolean;
import java.security.MessageDigest;
import java.util.HexFormat;
import java.util.Base64;
import java.util.Properties;
import java.util.Set;
import org.apache.kafka.clients.consumer.ConsumerConfig;
import org.apache.kafka.clients.consumer.Consumer;
import org.apache.kafka.clients.consumer.ConsumerRecord;
import org.apache.kafka.clients.consumer.ConsumerRecords;
import org.apache.kafka.clients.consumer.KafkaConsumer;
import org.apache.kafka.clients.consumer.OffsetAndMetadata;
import org.apache.kafka.common.TopicPartition;
import org.apache.kafka.common.serialization.ByteArrayDeserializer;
import org.apache.kafka.common.serialization.StringDeserializer;

/** Kafka WalletChanged consumer；Mongo 投影成功前不提交 offset。 @author zn */
public final class KafkaWalletChangedConsumer implements AutoCloseable {
    /** Kafka consumer 仅由本对象所属线程调用。 */
    private final Consumer<String, byte[]> consumer;
    /** 投影与 inbox 事务端口。 */
    private final WalletChangeProjectionPort projection;
    /** 永久失败隔离端口。 */
    private final WalletConsumerFailurePort failures;
    /** KafkaConsumer 所属线程，禁止跨线程调用。 */
    private final AtomicReference<Thread> ownerThread = new AtomicReference<>();
    /** close 可从组合根线程触发，wakeup 后仅 owner 执行 KafkaConsumer.close。 */
    private final AtomicBoolean closing = new AtomicBoolean();
    /** 底层资源只允许关闭一次。 */
    private boolean closed;
    /** 异步模式下的分区工作；只由 poll owner 访问。 */
    private KafkaWalletConsumerPump pump;
    /** 本 owner 保留的分区；协作式重平衡不能将仍在处理的无提交分区重置到起点。 */
    private final Set<TopicPartition> ownedPartitions = new java.util.HashSet<>();
    /** 订阅 topic 与可信 source 命名空间。 */
    private final String topic;
    private final String expectedSourceId;
    /** 外部事件编解码器。 */
    private final WalletChangedEventCodec codec = new WalletChangedEventCodec();

    /** 创建稳定消费组的手动 offset consumer。 */
    public KafkaWalletChangedConsumer(KafkaOutboxSettings settings, WalletChangeProjectionPort projection,
            WalletConsumerFailurePort failures) {
        this(settings, projection, failures, createConsumer(settings));
    }

    /** 包内注入 Kafka consumer，用于验证真实位点协议。 */
    KafkaWalletChangedConsumer(KafkaOutboxSettings settings, WalletChangeProjectionPort projection,
            WalletConsumerFailurePort failures, Consumer<String, byte[]> consumer) {
        this.projection = Objects.requireNonNull(projection, "projection");
        this.failures = Objects.requireNonNull(failures, "failures");
        settings = Objects.requireNonNull(settings, "settings");
        topic = settings.topic(); expectedSourceId = settings.expectedSourceId();
        this.consumer = Objects.requireNonNull(consumer, "consumer");
        consumer.subscribe(java.util.List.of(settings.topic()), new org.apache.kafka.clients.consumer.ConsumerRebalanceListener() {
            @Override public void onPartitionsRevoked(java.util.Collection<TopicPartition> partitions) {
                if (pump != null) pump.revoke(partitions);
                ownedPartitions.removeAll(partitions);
            }
            @Override public void onPartitionsAssigned(java.util.Collection<TopicPartition> partitions) {
                var committed = consumer.committed(Set.copyOf(partitions));
                var fresh = partitions.stream().filter(partition -> !ownedPartitions.contains(partition) && committed.get(partition) == null).toList();
                // 仅首次加入的分区从当前保留起点初始化；已有提交位点越界仍由 reset=none 报错。
                if (!fresh.isEmpty()) consumer.seekToBeginning(fresh);
                ownedPartitions.addAll(partitions);
            }
        });
    }

    /**
     * 轮询并处理一个批次；全部记录成功后一次性提交各分区连续 offset。
     * @return 首次应用的事件数；重复事件不计为新副作用。
     */
    public int pollOnce(Duration timeout) {
        claimOwnerThread();
        Objects.requireNonNull(timeout, "timeout");
        if (timeout.isNegative() || timeout.isZero()) throw new IllegalArgumentException("timeout must be positive");
        ConsumerRecords<String, byte[]> records = consumer.poll(timeout);
        Map<TopicPartition, Long> starts = new HashMap<>();
        for (TopicPartition partition : records.partitions()) {
            starts.put(partition, records.records(partition).getFirst().offset());
        }
        try {
            return applyBatch(records);
        } catch (RuntimeException failure) {
            // poll 已推进本批全部 position；任何未确认结果都必须回退，不能在下次 poll 越过。
            for (var start : starts.entrySet()) {
                if (consumer.assignment().contains(start.getKey())) consumer.seek(start.getKey(), start.getValue());
            }
            throw failure;
        }
    }

    private int applyBatch(ConsumerRecords<String, byte[]> records) {
        Map<TopicPartition, OffsetAndMetadata> offsets = new HashMap<>();
        int applied = 0;
        for (ConsumerRecord<String, byte[]> record : records) {
            applied += applyRecord(record);
            offsets.put(new TopicPartition(record.topic(), record.partition()), new OffsetAndMetadata(record.offset() + 1));
        }
        if (!offsets.isEmpty()) consumer.commitSync(offsets);
        return applied;
    }

    private int applyRecord(ConsumerRecord<String, byte[]> record) {
        var attemptRecord = failure(record, "CONSUMER_PROCESSING", new IllegalStateException("attempt"));
        int attempt = failures.beginAttempt(attemptRecord);
        if (attempt > 10) {
            failures.record(failure(record, "CONSUMER_APPLY_UNKNOWN", new IllegalStateException("retry budget exhausted")));
            KafkaOutboxDiagnostics.INSTANCE.record(OutboxObserver.Signal.QUARANTINE, null, 0, OutboxErrorCode.CONSUMER_APPLY_UNKNOWN);
            return 0;
        }
        group.zn.zero.game.persistence.WalletChangedEvent event;
        try {
                if (!topic.equals(record.topic())) throw new IllegalArgumentException("record topic is not configured topic");
                event = codec.decode(record.value());
                if (!expectedSourceId.equals(event.sourceId())) throw new IllegalArgumentException("event source is not trusted");
                if (!settingsKey(record).equals(event.kafkaKey())) {
                    throw new IllegalArgumentException("Kafka record key does not match event identity");
                }
            } catch (IllegalArgumentException permanent) {
                failures.record(failure(record, "OUTBOX_SCHEMA_INVALID", permanent));
                KafkaOutboxDiagnostics.INSTANCE.record(OutboxObserver.Signal.QUARANTINE, null, 0, OutboxErrorCode.OUTBOX_SCHEMA_INVALID);
                return 0;
            }
            try {
                int applied = projection.apply(event) == WalletProjectionResult.APPLIED ? 1 : 0;
                failures.applied(attemptRecord);
                KafkaOutboxDiagnostics.INSTANCE.record(applied == 1 ? OutboxObserver.Signal.APPLIED : OutboxObserver.Signal.DUPLICATE, event, 0, null);
                return applied;
            } catch (WalletConsumerConflictException conflict) {
                failures.record(failure(record, "EVENT_IDEMPOTENCY_CONFLICT", conflict));
                KafkaOutboxDiagnostics.INSTANCE.record(OutboxObserver.Signal.QUARANTINE, event, 0, OutboxErrorCode.EVENT_IDEMPOTENCY_CONFLICT);
                return 0;
            } catch (RuntimeException transientFailure) {
                var failure = failure(record, "CONSUMER_APPLY_UNKNOWN", transientFailure);
                if (attempt >= 10) {
                    failures.record(failure);
                    KafkaOutboxDiagnostics.INSTANCE.record(OutboxObserver.Signal.QUARANTINE, event, 0, OutboxErrorCode.CONSUMER_APPLY_UNKNOWN);
                    return 0;
                }
                long ceiling = Math.min(60000, 1000L << Math.min(6, attempt - 1));
                Duration delay = Duration.ofMillis(java.util.concurrent.ThreadLocalRandom.current().nextLong(ceiling + 1));
                failures.retry(failure, delay);
                KafkaOutboxDiagnostics.INSTANCE.record(OutboxObserver.Signal.CONSUMER_RETRY, event, 0, OutboxErrorCode.CONSUMER_APPLY_UNKNOWN);
                throw new group.zn.zero.game.persistence.WalletConsumerRetryException(delay);
            }
    }

    /** 使用组合根受管 IO 执行域处理分区；poll owner 持续心跳，重平衡后的旧工作不提交位点。
     * @param running 停止条件；必须线程安全。
     * @param pollTimeout 心跳轮询预算。
     * @param executor 有界受管执行域；本对象不拥有它，关闭后组合根必须排空。
     */
    public void runUntil(BooleanSupplier running, Duration pollTimeout, java.util.concurrent.Executor executor) {
        Objects.requireNonNull(running, "running");
        claimOwnerThread();
        pump = new KafkaWalletConsumerPump(consumer, this::applyRecord, executor);
        try {
            while (!closing.get() && running.getAsBoolean()) pump.tick(pollTimeout);
        } catch (org.apache.kafka.common.errors.WakeupException interrupted) {
            if (!closing.get()) throw interrupted;
        } finally {
            closeOwned();
        }
    }

    /** 在受管 IO 线程中持续 poll；停止条件由组合根提供，关闭由 close 完成。 */
    public void runUntil(BooleanSupplier running, Duration pollTimeout) {
        Objects.requireNonNull(running, "running");
        claimOwnerThread();
        try {
            while (!closing.get() && running.getAsBoolean()) pollOnce(pollTimeout);
        } catch (org.apache.kafka.common.errors.WakeupException interrupted) {
            if (!closing.get()) throw interrupted;
        } finally {
            closeOwned();
        }
    }

    /** 关闭 consumer，未提交记录会由 Kafka 重新投递。 */
    @Override
    public synchronized void close() {
        closing.set(true);
        Thread owner = ownerThread.get();
        if (owner == null || owner == Thread.currentThread()) closeOwned();
        else if (!closed) consumer.wakeup();
    }

    private synchronized void closeOwned() {
        if (!closed) {
            closed = true;
            consumer.close(Duration.ofSeconds(10));
        }
    }

    private static Properties consumerProperties(KafkaOutboxSettings settings) {
        Properties properties = new Properties();
        properties.putAll(settings.consumerProperties());
        properties.put(ConsumerConfig.BOOTSTRAP_SERVERS_CONFIG, settings.bootstrapServers());
        properties.put(ConsumerConfig.GROUP_ID_CONFIG, settings.consumerGroupId());
        properties.put(ConsumerConfig.CLIENT_ID_CONFIG, settings.consumerGroupId() + "-consumer");
        properties.put(ConsumerConfig.KEY_DESERIALIZER_CLASS_CONFIG, StringDeserializer.class.getName());
        properties.put(ConsumerConfig.VALUE_DESERIALIZER_CLASS_CONFIG, ByteArrayDeserializer.class.getName());
        properties.put(ConsumerConfig.ENABLE_AUTO_COMMIT_CONFIG, "false");
        properties.put(ConsumerConfig.AUTO_OFFSET_RESET_CONFIG, "none");
        properties.put(ConsumerConfig.MAX_POLL_RECORDS_CONFIG, 16);
        properties.put(ConsumerConfig.ALLOW_AUTO_CREATE_TOPICS_CONFIG, false);
        properties.put(ConsumerConfig.DEFAULT_API_TIMEOUT_MS_CONFIG, Math.toIntExact(settings.requestTimeout().toMillis() * 2));
        properties.put(ConsumerConfig.REQUEST_TIMEOUT_MS_CONFIG, Math.toIntExact(settings.requestTimeout().toMillis()));
        properties.put(ConsumerConfig.ENABLE_AUTO_COMMIT_CONFIG, "false");
        return properties;
    }

    private static Consumer<String, byte[]> createConsumer(KafkaOutboxSettings settings) {
        KafkaOutboxMetadata.verifyTopic(settings, settings.consumerProperties());
        return new KafkaConsumer<>(consumerProperties(settings));
    }

    private String settingsKey(ConsumerRecord<String, byte[]> record) {
        return record.key() == null ? "" : record.key();
    }

    private WalletConsumerFailure failure(ConsumerRecord<String, byte[]> record, String errorCode,
            RuntimeException cause) {
        byte[] raw = record.value();
        byte[] evidence = raw == null ? new byte[0] : java.util.Arrays.copyOf(raw, Math.min(raw.length, 64 * 1024));
        String source = null;
        String eventId = null;
        try {
            var event = codec.decode(raw);
            source = event.sourceId(); eventId = event.eventId();
        } catch (IllegalArgumentException invalid) {
            // 非法原文没有可信事件身份，只按 Kafka record 位置隔离并保留证据。
            source = null;
        }
        String keyEvidence = record.key();
        if (keyEvidence != null && keyEvidence.length() > 2048) {
            keyEvidence = "oversize-key-sha256:" + sha256(keyEvidence.getBytes(java.nio.charset.StandardCharsets.UTF_8));
        }
        return new WalletConsumerFailure("wallet-change-projection-v1", record.topic(), record.partition(),
                record.offset(), raw == null ? "null" : sha256(raw), errorCode, cause.getClass().getSimpleName(),
                (raw == null ? "null:" : "bytes:" + raw.length + ":") + Base64.getEncoder().encodeToString(evidence), keyEvidence,
                source, eventId);
    }

    private synchronized void claimOwnerThread() {
        if (closing.get() || closed) throw new IllegalStateException("Kafka consumer is closed");
        Thread current = Thread.currentThread();
        Thread owner = ownerThread.get();
        if (owner == null) ownerThread.set(current);
        else if (owner != current) throw new IllegalStateException("Kafka consumer must be used by one poll thread");
    }

    private String sha256(byte[] value) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(value));
        } catch (java.security.NoSuchAlgorithmException impossible) {
            throw new IllegalStateException("SHA-256 is unavailable", impossible);
        }
    }
}
