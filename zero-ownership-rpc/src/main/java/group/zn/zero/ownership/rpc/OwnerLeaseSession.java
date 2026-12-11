package group.zn.zero.ownership.rpc;

import group.zn.zero.ownership.FencedStateStore;
import group.zn.zero.ownership.OwnershipLease;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.OwnershipRouter;
import group.zn.zero.ownership.OwnershipStore;
import group.zn.zero.ownership.ProcessIncarnation;
import group.zn.zero.ownership.StateSnapshot;
import java.time.Duration;
import java.util.Objects;
import java.util.Optional;

/** 单资源租约生命周期；同步方法只供受管 IO/组合根调用，不创建续约线程。 @author zn */
public final class OwnerLeaseSession<T> implements AutoCloseable {
    /** 权威租约端口。 */
    private final OwnershipStore store;
    /** 权威路由端口。 */
    private final OwnershipRouter router;
    /** 与租约原子配套的状态端口。 */
    private final FencedStateStore<T> states;
    /** 服务资源。 */
    private final OwnershipResource resource;
    /** 此次进程身份。 */
    private final ProcessIncarnation process;
    /** 实例独占 topic。 */
    private final String endpoint;
    /** 正租约时长。 */
    private final Duration duration;
    /** 失租或关闭时立即停止业务准入的非阻塞回调。 */
    private final Runnable stopAdmission;
    /** 最后获得的租约，受本对象监视器保护。 */
    private OwnershipLease lease;
    /** 完成接收入口装配后才发布；准备期续约不能意外使路由可见。 */
    private boolean published;
    /** 一次生命周期，不允许失败后隐式恢复。 */
    private boolean stopped;

    /** 创建单一生命周期 owner；无 IO、不启动任务，依赖不可空。 */
    public OwnerLeaseSession(final OwnershipStore store, final OwnershipRouter router,
            final FencedStateStore<T> states, final OwnershipResource resource,
            final ProcessIncarnation process, final String endpoint, final Duration duration,
            final Runnable stopAdmission) {
        this.store = Objects.requireNonNull(store); this.router = Objects.requireNonNull(router);
        this.states = Objects.requireNonNull(states); this.resource = Objects.requireNonNull(resource);
        this.process = Objects.requireNonNull(process); this.endpoint = OwnedStateCommand.text(endpoint, 249);
        this.duration = Objects.requireNonNull(duration); this.stopAdmission = Objects.requireNonNull(stopAdmission);
        if (duration.isNegative() || duration.toMillis() < 1) throw new IllegalArgumentException("invalid lease duration");
    }

    /**
     * 取得租约或显式接管，读取耐久状态后发布路由；失败清理所获资源。
     * @param claim 是否显式使用过期接管，均不能抢占有效 owner。
     * @return 已恢复快照或空，线程安全；不修改业务快照。
     * @throws RuntimeException 存储/租约/发布失败；清理失败附原异常。
     */
    public synchronized Optional<StateSnapshot<T>> start(final boolean claim) {
        var restored = prepare(claim);
        publish();
        return restored;
    }

    /**
     * 取得租约并恢复状态，不发布路由、不开放 currentLease；允许在准备阶段续约。
     * 组合根应在业务工厂、接收入口和执行域全部装配后调用 publish；任一步失败须 close。
     * @param claim 是否显式接管过期租约；不抢占有效 owner。
     * @return 原持久快照或空；不会调用业务变更，也不会生成新状态。
     * @throws RuntimeException 取得或恢复失败，已取得的租约精确释放；不隐式重试。
     */
    public synchronized Optional<StateSnapshot<T>> prepare(final boolean claim) {
        if (stopped || lease != null) throw new IllegalStateException("lease session already used");
        try {
            lease = claim ? store.claim(resource, process, duration) : store.acquire(resource, process, duration);
            return states.read(resource);
        } catch (RuntimeException failure) {
            try { close(); } catch (RuntimeException cleanup) { if (cleanup != failure) failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    /**
     * 发布已准备资源的路由；调用方保证接收入口此时就绪。同步且仅允许成功调用一次。
     * 发布失败或结果未知时停止准入并尝试精确撤销/释放，不保留可继续运行的半就绪会话。
     * @throws RuntimeException 未准备、已发布、已失租、关闭或 provider 发布失败。
     */
    public synchronized void publish() {
        if (stopped || lease == null || published) throw new IllegalStateException("lease session cannot publish");
        try {
            // 路由存储还须原子验证租约；不能只依赖本地快照或准备时的有效性。
            store.assertCurrent(lease);
            router.publish(lease, endpoint);
            published = true;
        } catch (RuntimeException failure) {
            try { close(); } catch (RuntimeException cleanup) { if (cleanup != failure) failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    /**
     * 返回当前不可变租约快照；未启动、失租或关闭明确拒绝，不重新取得租约。
     * 快照可能随后过期，调用者仍须执行权威接收和事务提交fence；不能将本方法视为有效性证明。
     * @return 属于本次进程/资源的租约快照；线程安全，不执行IO。
     */
    public synchronized OwnershipLease currentLease() {
        if (stopped || lease == null || !published) throw new IllegalStateException("lease session inactive");
        return lease;
    }

    /** 续约；已发布时刷新同 epoch 路由，准备期仍不可见。任何失败停止准入，不自动重抢。 */
    public synchronized void renew() {
        if (stopped || lease == null) throw new IllegalStateException("lease session inactive");
        try { lease = store.renew(lease, duration); if (published) router.publish(lease, endpoint); }
        catch (RuntimeException failure) {
            stopped = true;
            try { stopAdmission.run(); }
            catch (RuntimeException cleanup) { if (cleanup != failure) failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    /**
     * 停准入后精确撤销和释放；组合根须先排空实际写入。线程安全、幂等，尝试全部清理。
     * @throws RuntimeException 任一步清理失败，其他失败附加到首个异常；不声称远端回滚。
     */
    @Override public synchronized void close() {
        stopped = true;
        RuntimeException failure = null;
        try { stopAdmission.run(); } catch (RuntimeException problem) { failure = problem; }
        var owned = lease;
        lease = null;
        if (owned != null) {
            try { router.withdraw(owned); } catch (RuntimeException problem) { failure = merge(failure, problem); }
            try { store.release(owned); } catch (RuntimeException problem) { failure = merge(failure, problem); }
        }
        if (failure != null) throw failure;
    }

    private static RuntimeException merge(final RuntimeException first, final RuntimeException next) {
        if (first == null) return next;
        if (first != next) first.addSuppressed(next);
        return first;
    }
}
