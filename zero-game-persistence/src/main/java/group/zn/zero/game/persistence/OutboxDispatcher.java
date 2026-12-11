package group.zn.zero.game.persistence;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Objects;
import java.util.concurrent.CompletionException;

/**
 * 单轮有界 outbox dispatcher；生命周期由组合根的受管调度器控制。
 *
 * <p>由组合根周期调用 dispatchOnce 并限制每轮认领量。
 * 发布结果未知时，同一事件可能再次投递；消费端应以事件 ID 去重。</p>
 *
 * @author zn
 */
public final class OutboxDispatcher {
    private static final int MAX_ATTEMPTS = 10;
    private static final Duration BASE_BACKOFF = Duration.ofSeconds(1);
    private static final Duration MAX_BACKOFF = Duration.ofSeconds(60);
    private final OutboxStore store;
    private final OutboxPublisher publisher;
    private final Clock clock;
    private final String owner;
    private final Duration lease;
    private final int batchSize;
    /** 组合根提供的线程安全日志和指标桥。 */
    private final OutboxObserver observer;

    /** 创建有界 dispatcher；不创建线程、不拥有传入资源。 */
    public OutboxDispatcher(OutboxStore store, OutboxPublisher publisher, Clock clock,
            String owner, Duration lease, int batchSize) {
        this(store, publisher, clock, owner, lease, batchSize, (signal, event, elapsed, error) -> { });
    }

    /** 绑定可观察端口；资源仍由组合根拥有，实例只允许单调度 owner 调用。 */
    public OutboxDispatcher(OutboxStore store, OutboxPublisher publisher, Clock clock,
            String owner, Duration lease, int batchSize, OutboxObserver observer) {
        this.store = Objects.requireNonNull(store, "store");
        this.publisher = Objects.requireNonNull(publisher, "publisher");
        this.clock = Objects.requireNonNull(clock, "clock");
        if (owner == null || owner.isBlank() || lease == null || lease.isNegative()
                || lease.isZero() || batchSize <= 0 || batchSize > 4) {
            throw new IllegalArgumentException("outbox dispatcher budget is invalid");
        }
        this.owner = owner;
        this.lease = lease;
        this.batchSize = batchSize;
        this.observer = Objects.requireNonNull(observer, "observer");
    }

    /** 领取至多 batchSize 条并等待本批所有 provider 确认；返回已确认 broker 记录数。 */
    public int dispatchOnce() {
        int published = 0;
        for (int index = 0; index < batchSize; index++) {
            List<OutboxClaim> claims = store.claimDue(owner, clock.instant(), 1, lease);
            if (claims.isEmpty()) break;
            observer.record(OutboxObserver.Signal.CLAIM, claims.getFirst().event(), 0, null);
            if (publish(claims.getFirst())) published++;
        }
        return published;
    }

    private boolean publish(OutboxClaim claim) {
        long started = System.nanoTime();
        BrokerReceipt receipt;
        try {
            var published = publisher.publish(claim.event());
            receipt = published == null ? null : published.toCompletableFuture().join();
        } catch (RuntimeException failure) {
            Throwable cause = failure;
            while (cause instanceof CompletionException && cause.getCause() != null) cause = cause.getCause();
            if (cause instanceof Error error) throw error;
            if (cause instanceof ProviderUnavailableException unavailable) throw unavailable;
            if (cause instanceof PermanentPublishException) return recordFailure(claim, PublishOutcome.PERMANENT, started);
            if (cause instanceof UnknownPublishResultException || cause instanceof java.util.concurrent.CancellationException) {
                return recordFailure(claim, PublishOutcome.UNKNOWN, started);
            }
            return recordFailure(claim, PublishOutcome.RETRYABLE, started);
        }
        if (receipt == null) return recordFailure(claim, PublishOutcome.UNKNOWN, started);
        boolean confirmed;
        try {
            confirmed = store.markPublished(claim, receipt, clock.instant());
        } catch (RuntimeException unknown) {
            return recordFailure(claim, PublishOutcome.UNKNOWN, started);
        }
        if (!confirmed) {
            observer.record(OutboxObserver.Signal.LEASE_LOST, claim.event(), System.nanoTime() - started, OutboxErrorCode.OUTBOX_LEASE_LOST);
            throw group.zn.zero.core.error.ZeroException.of(OutboxErrorCode.OUTBOX_LEASE_LOST);
        }
        observer.record(OutboxObserver.Signal.PUBLISHED, claim.event(), System.nanoTime() - started, null);
        return true;
    }

    private boolean recordFailure(OutboxClaim claim, PublishOutcome outcome, long started) {
        OutboxErrorCode code = switch (outcome) {
            case UNKNOWN -> OutboxErrorCode.OUTBOX_PUBLISH_UNKNOWN;
            case PERMANENT -> OutboxErrorCode.OUTBOX_SCHEMA_INVALID;
            case RETRYABLE -> OutboxErrorCode.OUTBOX_PROVIDER_UNAVAILABLE;
            case CONFIRMED -> throw new IllegalArgumentException("successful outcome");
        };
        if (outcome == PublishOutcome.UNKNOWN) {
            observer.record(OutboxObserver.Signal.PUBLISH_UNKNOWN, claim.event(), System.nanoTime() - started, code);
        }
        int attempts = claim.attemptsInCycle();
        boolean dead = outcome == PublishOutcome.PERMANENT || attempts >= MAX_ATTEMPTS;
        boolean changed = dead ? store.markDead(claim, outcome, code.name(), clock.instant())
                : store.markRetry(claim, outcome, code.name(), backoff(attempts));
        var signal = dead ? OutboxObserver.Signal.DEAD : OutboxObserver.Signal.RETRY;
        observer.record(changed ? signal : OutboxObserver.Signal.LEASE_LOST, claim.event(), System.nanoTime() - started,
                changed ? code : OutboxErrorCode.OUTBOX_LEASE_LOST);
        return false;
    }

    private Duration backoff(int attempt) {
        long multiplier = 1L << Math.min(6, Math.max(0, attempt - 1));
        long ceiling = Math.min(MAX_BACKOFF.toMillis(), BASE_BACKOFF.toMillis() * multiplier);
        return Duration.ofMillis(java.util.concurrent.ThreadLocalRandom.current().nextLong(ceiling + 1));
    }

    /** 明确永久失败的事件不得自动重试。 @author zn */
    public static final class PermanentPublishException extends group.zn.zero.core.error.ZeroException {
        public PermanentPublishException(String safeMessage) { super(OutboxErrorCode.OUTBOX_SCHEMA_INVALID, safeMessage); }
    }

    /** provider 结果未知时保留原事件并按原键重试。 @author zn */
    public static final class UnknownPublishResultException extends group.zn.zero.core.error.ZeroException {
        public UnknownPublishResultException(String safeMessage) { super(OutboxErrorCode.OUTBOX_PUBLISH_UNKNOWN, safeMessage); }
    }

    /** 全局配置故障必须停止 dispatcher，不能耗尽整队列的事件预算。 @author zn */
    public static final class ProviderUnavailableException extends group.zn.zero.core.error.ZeroException {
        /** 创建供组合根终止进程的安全错误；不包含凭据。 */
        public ProviderUnavailableException(String safeMessage) { super(OutboxErrorCode.OUTBOX_PROVIDER_UNAVAILABLE, safeMessage); }
    }
}
