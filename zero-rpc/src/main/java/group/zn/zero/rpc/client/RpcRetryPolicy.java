package group.zn.zero.rpc.client;

import java.util.concurrent.ThreadLocalRandom;

/**
 * 显式安全重试预算；不证明业务幂等，不创建资源。未装配此策略时维持单次调用。
 * @param maxAttempts 总尝试数（包括首次），2..8。
 * @param attemptTimeoutMillis 每次传输期限上限，1..300000 毫秒，仍受调用总期限约束。
 * @param initialBackoffMillis 首次退避，1..60000 毫秒。
 * @param maxBackoffMillis 退避上限，不能小于首次退避，最多60000毫秒。
 * @param jitterPercent 在退避上限以内向下随机扰动的比例，0..100；0仅表示无抖动。
 * @author zn
 */
public record RpcRetryPolicy(int maxAttempts, int attemptTimeoutMillis, int initialBackoffMillis,
        int maxBackoffMillis, int jitterPercent) {
    /** 在取得资源前校验有限预算。 */
    public RpcRetryPolicy {
        if (maxAttempts < 2 || maxAttempts > 8 || attemptTimeoutMillis < 1 || attemptTimeoutMillis > 300_000
                || initialBackoffMillis < 1 || initialBackoffMillis > 60_000
                || maxBackoffMillis < initialBackoffMillis || maxBackoffMillis > 60_000
                || jitterPercent < 0 || jitterPercent > 100) {
            throw new IllegalArgumentException("invalid rpc retry policy");
        }
    }

    /** 返回第 completedAttempts 次结束后的退避；始终有界且至少1毫秒。 */
    long delayMillis(final int completedAttempts) {
        long cap = Math.min(maxBackoffMillis, (long) initialBackoffMillis << (completedAttempts - 1));
        long lower = Math.max(1, cap - cap * jitterPercent / 100);
        return lower == cap ? cap : ThreadLocalRandom.current().nextLong(lower, cap + 1);
    }
}
