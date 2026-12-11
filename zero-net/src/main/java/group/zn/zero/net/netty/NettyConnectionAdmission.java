package group.zn.zero.net.netty;

/**
 * 一个服务共享的流连接预算；构造不创建线程或端口，线程安全。
 * 已准入连接（含半握手和关闭中）最多 N 个，每监听器另有一个接收/拒绝暂存槽，
 * 用户态已接受但未关闭的 socket 总数最多 N+L；不包含 OS backlog 和监听 socket。
 * 组合根拥有本对象；各服务器只借用，停止一个监听器不会封闭其他监听器。
 * @author zn
 */
public final class NettyConnectionAdmission {
    /** 已准入连接上限。 */
    private final int maxConnections;
    /** 可附加监听器上限。 */
    private final int maxListeners;
    /** 当前准入数，只有真实关闭才递减。 */
    private int admitted;
    /** 当前物理暂存数。 */
    private int temporary;
    /** 当前附加的生命周期数。 */
    private int listeners;
    /** 组合根已封闭未来准入。 */
    private boolean sealed;

    /**
     * 创建共享预算，两个上限均为正数；校验不取得资源。
     * @param maxConnections 准入上限，不用 0 表示默认或无限。
     * @param maxListeners 组合根按实际 listener 数量推导的有限上限。
     * @throws IllegalArgumentException 上限不是正数。
     */
    public NettyConnectionAdmission(final int maxConnections, final int maxListeners) {
        if (maxConnections < 1 || maxListeners < 1) throw new IllegalArgumentException("positive admission limits required");
        this.maxConnections = maxConnections;
        this.maxListeners = maxListeners;
    }

    /** @return 准入上限；不可变。 */
    public int maxConnections() { return maxConnections; }
    /** @return 监听器上限；不可变。 */
    public int maxListeners() { return maxListeners; }
    /** 封闭未来准入，不关闭 socket、不归还已有 lease；幂等，不可重新打开。 */
    public synchronized void seal() { sealed = true; }
    /** @return 无身份和地址信息的不可变计数快照；线程安全。 */
    public synchronized Snapshot snapshot() {
        return new Snapshot(admitted, temporary, listeners, sealed, (long) maxConnections + maxListeners);
    }

    /**
     * 诊断快照；physicalLimit 不等于内核 backlog 或客户端连接数。
     * @param admitted 已准入且未真实关闭数
     * @param temporary 正在交接/拒绝关闭的物理暂存数
     * @param listeners 尚未完成所属 channel 生命周期的监听器数
     * @param sealed 是否已封闭所有未来准入
     * @param physicalLimit 已 accept 未关闭 socket 的 N+L 上界
     */
    public record Snapshot(int admitted, int temporary, int listeners, boolean sealed, long physicalLimit) { }

    /** 在取得 IO/bind 前附加一个独占 epoch。 */
    synchronized Listener attach() {
        if (sealed || listeners >= maxListeners) throw new IllegalStateException("connection admission listener capacity unavailable");
        listeners++;
        return new Listener();
    }

    /** 一个监听器的唯一暂存槽；不执行外部回调，不创建等待队列。 */
    final class Listener {
        /** 停止接入标志。 */
        private boolean stopped;
        /** 已归还附加名额。 */
        private boolean detached;
        /** 当前暂存槽是否含真实 channel。 */
        private boolean occupied;

        /** 父级收到 child 时先取得临时槽，不能在 read 前扣服务准入数。 */
        void received() {
            synchronized (NettyConnectionAdmission.this) {
                if (detached || occupied) throw new IllegalStateException("accepted channel exceeds listener temporary slot");
                occupied = true;
                temporary++;
            }
        }
        /** 将当前临时槽原子转为服务准入槽；失败保留临时槽到真实关闭。 */
        boolean admit() {
            synchronized (NettyConnectionAdmission.this) {
                if (!occupied) throw new IllegalStateException("missing accepted channel reservation");
                if (sealed || stopped || admitted >= maxConnections) return false;
                occupied = false;
                temporary--;
                admitted++;
                return true;
            }
        }
        /** 已观察到真实关闭的记录恰好调用一次。 */
        void released(final boolean accepted) {
            synchronized (NettyConnectionAdmission.this) {
                if (accepted) admitted--;
                else { occupied = false; temporary--; }
            }
        }
        /** 本监听器停止；不改变其他监听器。 */
        void stop() { synchronized (NettyConnectionAdmission.this) { stopped = true; } }
        /** @return 本监听器是否禁止继续读；服务 seal 本身由组合根接着停止所有 listener。 */
        boolean stopped() { synchronized (NettyConnectionAdmission.this) { return stopped || sealed; } }
        /** 父级静止且所有 child 结束之后归还 listener 名额。 */
        void detach() {
            synchronized (NettyConnectionAdmission.this) {
                if (!detached) { detached = true; stopped = true; listeners--; }
            }
        }
    }
}
