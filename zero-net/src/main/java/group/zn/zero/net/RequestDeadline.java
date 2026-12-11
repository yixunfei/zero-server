package group.zn.zero.net;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.error.NetErrorCode;
import java.time.Duration;
import java.util.Objects;
import java.util.function.LongSupplier;

/**
 * 单个请求的不可变单调期限；沿显式参数跨执行域传递，不重新起算。
 * 不取得线程、不调度、不取消业务；超时不证明此前操作未执行，不能自动重发。
 * @author zn
 */
public final class RequestDeadline {
    /** 单调时钟域的截止点；减法允许nanoTime自然回绕。 */
    private final long deadlineNanos;
    /** 同一单调时钟；生产实例只使用System.nanoTime。 */
    private final LongSupplier clock;

    /**
     * 从当前时刻固定期限；调用方须在完整帧准入时创建一次并持续传递。
     * @param timeout 整毫秒1..300000，零不表示默认、关闭或无限。
     * @return 无资源副作用的不可变期限，线程安全。
     * @throws IllegalArgumentException 超出范围或不是整毫秒。
     * @throws NullPointerException 期限为空。
     */
    public static RequestDeadline after(final Duration timeout) {
        return new RequestDeadline(timeout, System::nanoTime);
    }

    /** 同包确定性边界验证使用的单调时钟入口，不向业务暴露时钟替换。 */
    RequestDeadline(final Duration timeout, final LongSupplier clock) {
        Objects.requireNonNull(timeout, "timeout");
        this.clock = Objects.requireNonNull(clock, "clock");
        if (timeout.compareTo(Duration.ofMillis(1)) < 0
                || timeout.compareTo(Duration.ofMillis(300000)) > 0
                || timeout.getNano() % 1000000 != 0) {
            throw new IllegalArgumentException("request timeout must be whole milliseconds in 1..300000");
        }
        deadlineNanos = clock.getAsLong() + timeout.toNanos();
    }

    /** @return 剩余纳秒，过期为零；无状态变更，不重新分配时间，线程安全。 */
    public long remainingNanos() { return Math.max(0, deadlineNanos - clock.getAsLong()); }

    /** @return 期限是否已耗尽；包括恰好截止时刻，线程安全。 */
    public boolean expired() { return remainingNanos() == 0; }

    /**
     * 在开始新阶段前检查原期限；不能替代实际执行/写入期间的观察和资源管理。
     * @throws ZeroException REQUEST_TIMEOUT；不据此推导此前业务没有提交。
     */
    public void requireRemaining() {
        if (expired()) throw ZeroException.of(NetErrorCode.REQUEST_TIMEOUT);
    }
}
