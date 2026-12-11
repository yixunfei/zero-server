package group.zn.zero.net.netty;

import java.time.Duration;
import java.util.Objects;

/**
 * 一个逻辑服务的写期限与共享出站额度；TCP/WebSocket显式借用同一实例。
 * 不取得线程或连接。额度持续到真实写完成，不由观察取消或关闭请求释放；线程安全。
 * @author zn
 */
public final class NettyOutboundPolicy {
    /** 每批发送从准入到真实写完成的固定期限。 */
    private final Duration writeTimeout;
    /** 被所有借用者共享的精确计数。 */
    private final OutboundBudget budget;

    /**
     * 构造无IO副作用的服务预算。
     * @param writeTimeout 整毫秒1..300000；零不表示默认、禁用或无限。
     * @param maximumBytes 服务全部入口合计预算，至少128字节；含输入、编码上界及固定开销。
     * @throws IllegalArgumentException 期限或额度非法。
     * @throws NullPointerException 期限为空。
     */
    public NettyOutboundPolicy(final Duration writeTimeout, final long maximumBytes) {
        this(writeTimeout, new OutboundBudget(maximumBytes));
    }

    /** 内部既有连接构造可借用原计数器；不复制或重置在途额度。 */
    NettyOutboundPolicy(final Duration writeTimeout, final OutboundBudget budget) {
        validateTimeout(writeTimeout);
        Objects.requireNonNull(budget, "budget");
        if (budget.maximum() < 128) throw new IllegalArgumentException("outbound budget must be at least 128 bytes");
        this.writeTimeout = writeTimeout;
        this.budget = budget;
    }

    /** @return 不可变写期限；调度阻塞不会重置期限，不承诺强制终止阻塞代码。 */
    public Duration writeTimeout() { return writeTimeout; }
    /** @return 所有借用入口的合计容量，字节。 */
    public long maximumBytes() { return budget.maximum(); }
    /** @return 真实尚未结束的发送占用快照；不可用近似统计代替准入。 */
    public long pendingBytes() { return budget.used(); }
    /** 仅provider接线借用；调用方不能自行释放其他发送的额度。 */
    OutboundBudget budget() { return budget; }
    /** provider在取得IO之前核对共享服务额度；不延迟到首个连接。 */
    void validate(final group.zn.zero.net.ServerOptions options) {
        if (options.tuning().maxPendingBytesTotal() != maximumBytes()) {
            throw new IllegalArgumentException("outbound shared budget does not match server options");
        }
    }
    /** 共享验证，取得资源之前调用。 */
    static void validateTimeout(final Duration timeout) {
        Objects.requireNonNull(timeout, "writeTimeout");
        if (timeout.compareTo(Duration.ofMillis(1)) < 0
                || timeout.compareTo(Duration.ofMillis(300000)) > 0
                || timeout.getNano() % 1000000 != 0) {
            throw new IllegalArgumentException("write timeout must be whole milliseconds in 1..300000");
        }
    }
}
