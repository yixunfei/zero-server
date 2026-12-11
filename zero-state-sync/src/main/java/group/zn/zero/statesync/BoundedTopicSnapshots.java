package group.zn.zero.statesync;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.CancellationException;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;

/**
 * 固定主题的有界全量快照与订阅；所有公开方法线程安全，不创建线程或定时器。
 * 身份、主题授权和网络连接由组合根负责。本组件不接受客户端声称的身份。
 * 订阅注册与首个快照在同一临界区完成；每订阅串行发送，已投递版本严格递增。
 * 每主题选择CAS或外部来源版本，不能混用；来源全量快照允许合法跳过中间版本。
 * 回调在发起者或实际完成线程上执行，必须快速返回，不能阻塞等待本组件。
 * 关闭是非阻塞的封准入/丢弃未发送项；实际在途完成前仍占预算，见 drained。
 * @author zn
 */
public final class BoundedTopicSnapshots implements AutoCloseable {
    /** 状态与预算的唯一锁；从不在锁内调用外部回调或完成可观察 Future。 */
    private final Object lock = new Object();
    /** 启动前已校验的固定预算。 */
    private final Config config;
    /** 固定主题集合；每主题写入由 lock 串行。 */
    private final Map<String, Topic> topics = new LinkedHashMap<>();
    /** 包含关闭但实际发送未结束的订阅。 */
    private final Set<Subscription> retained = new LinkedHashSet<>();
    /** 组件封准入标识。 */
    private boolean closed;
    /** 组件已关闭且无真实在途时完成。 */
    private final CompletableFuture<Void> drained = new CompletableFuture<>();

    /**
     * 创建固定主题；校验全部配置、主题名和字节上限后才复制快照，不取得外部资源。
     * @param config 正数预算；每主题订阅上限不得超过总上限。
     * @param initialSnapshots 启动全量快照，允许空集合；主题名为1–128位ASCII标识。
     *                       输入集合和数组在构造期间不得并发修改，构造后可自由修改。
     *                       必须是真实版本0状态；外部来源不能以同版本不同内容替换占位符。
     * @throws IllegalArgumentException 主题超限、名称或载荷不合法。
     */
    public BoundedTopicSnapshots(final Config config, final Map<String, byte[]> initialSnapshots) {
        this.config = Objects.requireNonNull(config, "config");
        Objects.requireNonNull(initialSnapshots, "initialSnapshots");
        if (initialSnapshots.size() > config.maxTopics()) {
            throw new IllegalArgumentException("topic capacity exceeded");
        }
        initialSnapshots.forEach((name, bytes) -> {
            validateTopic(name);
            validatePayload(bytes);
        });
        initialSnapshots.forEach((name, bytes) -> topics.put(name, new Topic(new TopicSnapshot(name, 0, bytes))));
    }

    /**
     * 读取当前不可变快照；返回对象可共享，payload()每次独立复制。
     * @param topic 已授权且启动时声明的主题。
     * @return 当前全量状态，非空。
     * @throws TopicSnapshotException 组件已关闭或主题不存在。
     */
    public TopicSnapshot snapshot(final String topic) {
        synchronized (lock) { return requireTopic(topic).snapshot; }
    }

    /**
     * 原子比较版本并发布新全量状态。成功代表权威状态已更新及通知已准入，非远端收到。
     * 慢消费者被显式关闭，返回断开数量；其他回调后续失败通过 Subscription.closed 观察。
     * 首次成功CAS固定该主题为CAS模式，不能随后使用publishAtVersion；失败CAS不选择模式。
     * @param topic 已授权主题。
     * @param expectedVersion 调用方读取的版本，必须非负；冲突不改变状态或触发回调。
     * @param payload 新全量字节，长度先校验再复制；调用期间不得并发修改输入。
     * @return 不可变CAS结果与本次准入/慢消费者数量。
     */
    public PublishResult publish(final String topic, final long expectedVersion, final byte[] payload) {
        if (expectedVersion < 0) { throw new IllegalArgumentException("negative expected version"); }
        validatePayload(payload);
        List<Subscription> accepted = new ArrayList<>();
        List<Subscription> disconnected = new ArrayList<>();
        long version;
        synchronized (lock) {
            Topic state = requireTopic(topic);
            requireMode(state, PublishMode.CAS);
            if (state.snapshot.version() != expectedVersion) {
                return new PublishResult(false, state.snapshot.version(), 0, 0);
            }
            version = nextVersion(expectedVersion);
            TopicSnapshot next = new TopicSnapshot(topic, version, payload);
            state.mode = PublishMode.CAS;
            enqueueLocked(state, next, accepted, disconnected);
        }
        disconnected.forEach(this::signal);
        accepted.forEach(this::dispatch);
        return new PublishResult(true, version, accepted.size(), disconnected.size());
    }

    /**
     * 发布业务owner已经提交的全量快照，使用来源版本防止锁外并发通知把新状态覆盖成旧状态。
     * 高版本可跳跃；本组件不回放被合并的中间状态，不提供可靠事件流或跨组件原子提交。
     * 首次成功发布或版本0同字节核验固定为来源模式，之后CAS发布明确拒绝。
     * 同版本同字节幂等，不再次通知；同版本不同字节拒绝，不能掩盖来源状态分叉。
     * @param topic 已授权且预声明的主题，初始版本0必须是真实来源初态。
     * @param sourceVersion 非负来源版本；Long.MAX_VALUE可作为末版本，不允许回绕。
     * @param payload 对应该版本的完整状态，先验长度后复制；调用期间不得并发修改。
     * @return applied=true表示新快照/通知准入；false且version大于来源值表示旧快照未应用，
     *         false且相等表示同字节幂等；这两种情况都没有投递或慢端断开副作用。
     * @throws TopicSnapshotException 模式冲突、同版本异内容、未知主题或已关闭。
     */
    public PublishResult publishAtVersion(final String topic, final long sourceVersion, final byte[] payload) {
        if (sourceVersion < 0) { throw new IllegalArgumentException("negative source version"); }
        validatePayload(payload);
        List<Subscription> accepted = new ArrayList<>();
        List<Subscription> disconnected = new ArrayList<>();
        synchronized (lock) {
            Topic state = requireTopic(topic);
            requireMode(state, PublishMode.SOURCE);
            long current = state.snapshot.version();
            if (sourceVersion < current) { return new PublishResult(false, current, 0, 0); }
            if (sourceVersion == current) {
                if (!Arrays.equals(state.snapshot.payload(), payload)) {
                    throw new TopicSnapshotException(TopicSnapshotException.Code.VERSION_CONTENT_CONFLICT);
                }
                state.mode = PublishMode.SOURCE;
                return new PublishResult(false, current, 0, 0);
            }
            TopicSnapshot next = new TopicSnapshot(topic, sourceVersion, payload);
            state.mode = PublishMode.SOURCE;
            enqueueLocked(state, next, accepted, disconnected);
        }
        disconnected.forEach(this::signal);
        accepted.forEach(this::dispatch);
        return new PublishResult(true, sourceVersion, accepted.size(), disconnected.size());
    }

    /**
     * 注册订阅并投递原子捕获的当前快照；首个回调可能在方法返回前发生。
     * @param topic 已授权主题；不会创建不存在的主题。
     * @param delivery 快速非阻塞投递器，返回真实发送完成，不得用请求取消代替实际IO完成。
     * @return 订阅句柄；调用方必须观察closed并关闭实际连接，重连重新订阅得到最新快照。
     * @throws TopicSnapshotException 已关闭、未知主题或包括退役在途的订阅容量不足。
     */
    public Subscription subscribe(final String topic, final Delivery delivery) {
        Objects.requireNonNull(delivery, "delivery");
        Subscription subscription;
        synchronized (lock) {
            Topic state = requireTopic(topic);
            if (retained.size() >= config.maxSubscriptionsTotal()
                    || state.retained >= config.maxSubscriptionsPerTopic()) {
                throw new TopicSnapshotException(TopicSnapshotException.Code.SUBSCRIPTION_LIMIT);
            }
            subscription = new Subscription(state, delivery);
            subscription.pending.addLast(state.snapshot);
            state.active.add(subscription);
            state.retained++;
            retained.add(subscription);
        }
        dispatch(subscription);
        return subscription;
    }

    /**
     * 幂等封准入，关闭所有订阅并清除尚未发出的快照；已认领的发送允许完成。
     * 不等待用户回调；drained成功表示全部保留的真实在途预算已释放。
     */
    @Override
    public void close() {
        List<Subscription> subscriptions;
        synchronized (lock) {
            if (closed) { return; }
            closed = true;
            subscriptions = List.copyOf(retained);
            subscriptions.forEach(subscription -> closeLocked(subscription, CloseReason.HUB_CLOSED));
        }
        subscriptions.forEach(this::signal);
        signalDrained();
    }

    /** @return 关闭且无保留在途时成功完成的只读观察阶段；取消其副本不取消真实任务。 */
    public CompletionStage<Void> drained() { return drained.minimalCompletionStage(); }

    /** @return 当前占用的订阅槽位，包含关闭但发送尚未结束/被取消隔离的订阅。 */
    public int retainedSubscriptions() { synchronized (lock) { return retained.size(); } }

    /** 查找先验关闭状态，未知名称不回显输入。调用时持有lock。 */
    private Topic requireTopic(final String topic) {
        if (closed) { throw new TopicSnapshotException(TopicSnapshotException.Code.CLOSED); }
        Topic found = topics.get(topic);
        if (found == null) { throw new TopicSnapshotException(TopicSnapshotException.Code.UNKNOWN_TOPIC); }
        return found;
    }

    /** 首次成功写意图固定模式；检查本身不改变状态，必须持有lock。 */
    private static void requireMode(final Topic state, final PublishMode desired) {
        if (state.mode != PublishMode.UNSELECTED && state.mode != desired) {
            throw new TopicSnapshotException(TopicSnapshotException.Code.PUBLISH_MODE_CONFLICT);
        }
    }

    /** 两种版本入口复用同一状态提交、在途预算与串行队列；只能在lock内调用，不执行外部代码。 */
    private void enqueueLocked(final Topic state, final TopicSnapshot next,
            final List<Subscription> accepted, final List<Subscription> disconnected) {
        state.snapshot = next;
        for (Subscription subscription : List.copyOf(state.active)) {
            if (subscription.pending.size() + (subscription.sending == null ? 0 : 1)
                    >= config.maxPendingPerSubscription()) {
                closeLocked(subscription, CloseReason.SLOW_CONSUMER);
                disconnected.add(subscription);
            } else {
                subscription.pending.addLast(next);
                accepted.add(subscription);
            }
        }
    }

    /** 在创建副本前拒绝过大载荷。 */
    private void validatePayload(final byte[] payload) {
        Objects.requireNonNull(payload, "payload");
        if (payload.length > config.maxPayloadBytes()) { throw new IllegalArgumentException("snapshot payload too large"); }
    }

    /** 只允许有界ASCII标识，不接受路径、空白或控制字符。 */
    private static void validateTopic(final String topic) {
        if (topic == null || !topic.matches("[A-Za-z0-9][A-Za-z0-9._:-]{0,127}")) {
            throw new IllegalArgumentException("invalid topic name");
        }
    }

    /** 拒绝版本回绕；包级方法便于与Long边界一起验证。 */
    static long nextVersion(final long current) {
        if (current == Long.MAX_VALUE) { throw new TopicSnapshotException(TopicSnapshotException.Code.VERSION_EXHAUSTED); }
        return current + 1;
    }

    /** 每订阅只有一个泵；同步完成采用循环，避免重入和连续完成递归增长。 */
    private void dispatch(final Subscription subscription) {
        synchronized (lock) {
            if (subscription.pumping) { return; }
            subscription.pumping = true;
        }
        while (true) {
            TopicSnapshot snapshot;
            synchronized (lock) {
                if (subscription.reason != null || subscription.sending != null || subscription.pending.isEmpty()) {
                    subscription.pumping = false;
                    return;
                }
                snapshot = subscription.pending.removeFirst();
                subscription.sending = snapshot;
            }
            try {
                CompletionStage<Void> completion = Objects.requireNonNull(subscription.delivery.send(snapshot), "delivery completion");
                completion.whenComplete((ignored, error) -> delivered(subscription, snapshot, error));
            } catch (RuntimeException | Error error) {
                delivered(subscription, snapshot, error);
            }
        }
    }

    /** 实际完成才释放在途；取消不能证明底层发送结束，隔离该槽位直到真实连接关闭确认。 */
    private void delivered(final Subscription subscription, final TopicSnapshot snapshot, final Throwable error) {
        synchronized (lock) {
            if (subscription.sending != snapshot) { return; }
            if (cancelled(error)) {
                subscription.quarantined = true;
                closeLocked(subscription, CloseReason.DELIVERY_CANCELLED);
            } else {
                subscription.sending = null;
                if (error != null) { closeLocked(subscription, CloseReason.DELIVERY_FAILED); }
                releaseLocked(subscription);
            }
        }
        signal(subscription);
        dispatch(subscription);
    }

    /** 识别完成包装的取消，不记录外部异常/敏感业务内容。 */
    private static boolean cancelled(final Throwable error) {
        Throwable cause = error;
        while (cause instanceof CompletionException && cause.getCause() != null) { cause = cause.getCause(); }
        return cause instanceof CancellationException;
    }

    /** 仅改内部状态；由调用方在锁外signal。 */
    private void closeLocked(final Subscription subscription, final CloseReason reason) {
        if (subscription.reason == null) {
            subscription.reason = reason;
            subscription.topic.active.remove(subscription);
            subscription.pending.clear();
        }
        releaseLocked(subscription);
    }

    /** 已关闭且无真实在途/隔离时，一次释放主题和全局槽位。 */
    private void releaseLocked(final Subscription subscription) {
        if (subscription.reason != null && subscription.sending == null && !subscription.quarantined
                && retained.remove(subscription)) { subscription.topic.retained--; }
    }

    /** 所有可触发用户续段的Future完成都在全局锁外。 */
    private void signal(final Subscription subscription) {
        CloseReason reason;
        boolean released;
        synchronized (lock) {
            reason = subscription.reason;
            released = reason != null && !retained.contains(subscription);
        }
        if (reason != null) { subscription.closedSignal.complete(reason); }
        if (released) { subscription.drainedSignal.complete(null); }
        signalDrained();
    }

    /** 组件关闭完成信号也不得在锁内触发。 */
    private void signalDrained() {
        boolean ready;
        synchronized (lock) { ready = closed && retained.isEmpty(); }
        if (ready) { drained.complete(null); }
    }

    /**
     * 预算定义，所有值严格正数；pending包含一个真实发送及其后排队项。
     * 配置不使用0表示无限/关闭，不预分配与上限同等大小的数组。
     */
    public record Config(int maxTopics, int maxSubscriptionsPerTopic, int maxSubscriptionsTotal,
                         int maxPendingPerSubscription, int maxPayloadBytes) {
        /** 在创建主题或接触回调前拒绝非法配置。 */
        public Config {
            if (maxTopics <= 0 || maxSubscriptionsPerTopic <= 0 || maxSubscriptionsTotal <= 0
                    || maxPendingPerSubscription <= 0 || maxPayloadBytes <= 0
                    || maxSubscriptionsPerTopic > maxSubscriptionsTotal) {
                throw new IllegalArgumentException("invalid topic snapshot budgets");
            }
        }
    }

    /** 主题状态发布结果；accepted仅表示有界队列已准入，后续网络失败看各订阅closed。 */
    public record PublishResult(boolean applied, long version, int acceptedSubscribers, int disconnectedSubscribers) { }

    /**
     * 调用方提供的真实异步发送；必须快速返回、允许并发用于不同订阅，输入快照不可变。
     * 正常或异常完成必须表示本次真实IO已经结束；同步抛错/返回null必须没有遗留IO。
     * 不得返回与真实资源脱离的超时或取消包装器；组件不能验证provider隐藏的后台行为。
     */
    @FunctionalInterface
    public interface Delivery {
        /** @return 实际发送结束的非空阶段；取消不构成底层IO已停止证明。 */
        CompletionStage<Void> send(TopicSnapshot snapshot);
    }

    /** 确切断开原因；不自动重试或静默丢弃更新。 */
    public enum CloseReason { SUBSCRIBER_CLOSED, HUB_CLOSED, SLOW_CONSUMER, DELIVERY_FAILED, DELIVERY_CANCELLED }

    /** 一个主题固定一个版本权威；UNSELECTED仅存在于尚未成功选择发布模式时。 */
    private enum PublishMode { UNSELECTED, CAS, SOURCE }

    /** 固定主题的内部权威快照和预算。 */
    private static final class Topic {
        /** 当前不可变快照。 */
        private TopicSnapshot snapshot;
        /** 首次成功写意图选定的版本来源。 */
        private PublishMode mode = PublishMode.UNSELECTED;
        /** 只含仍接收新更新的订阅。 */
        private final Set<Subscription> active = new LinkedHashSet<>();
        /** 包含退役在途的主题槽位数。 */
        private int retained;
        /** 初值属于本主题。 */
        private Topic(final TopicSnapshot snapshot) { this.snapshot = snapshot; }
    }

    /** 一个订阅的生命周期句柄；同一句柄可并发关闭和观察。 */
    public final class Subscription implements AutoCloseable {
        /** 所属固定主题。 */
        private final Topic topic;
        /** 借用的发送接口，不取得其连接所有权。 */
        private final Delivery delivery;
        /** 尚未发送的有界全量快照引用。 */
        private final ArrayDeque<TopicSnapshot> pending = new ArrayDeque<>();
        /** 正在发送/取消隔离的唯一快照。 */
        private TopicSnapshot sending;
        /** 防止同步完成造成递归投递。 */
        private boolean pumping;
        /** 取消未证明真实IO终止，继续占用预算。 */
        private boolean quarantined;
        /** 只允许一个连接关闭确认在途。 */
        private boolean confirming;
        /** 第一项关闭原因，后续失败不会覆盖。 */
        private CloseReason reason;
        /** 关闭请求与实际排空分别可观察。 */
        private final CompletableFuture<CloseReason> closedSignal = new CompletableFuture<>();
        /** 真正在途释放后完成。 */
        private final CompletableFuture<Void> drainedSignal = new CompletableFuture<>();

        /** 由原子注册构造。 */
        private Subscription(final Topic topic, final Delivery delivery) { this.topic = topic; this.delivery = delivery; }

        /** 手动断开：清队列、封准入，实际发送完成前仍占预算；重复调用无副作用。 */
        @Override
        public void close() {
            synchronized (lock) { closeLocked(this, CloseReason.SUBSCRIBER_CLOSED); }
            signal(this);
        }

        /** @return 首次关闭原因的只读阶段；网络owner应观察并主动关闭相应连接。 */
        public CompletionStage<CloseReason> closed() { return closedSignal.minimalCompletionStage(); }

        /** @return 全部实际发送已结束的只读阶段；取消观察副本不提前释放预算。 */
        public CompletionStage<Void> drained() { return drainedSignal.minimalCompletionStage(); }

        /** @return 第一项关闭原因；仍活跃时为null。 */
        public CloseReason closeReason() { synchronized (lock) { return reason; } }

        /**
         * 绑定实际连接完全关闭的确认，解除退役/取消隔离；本组件不能验证传入证明的真实性。
         * 组合根必须保证成功意味着该订阅所有真实IO已停止，禁止传入仅请求取消的成功阶段。
         * 阶段取消或失败不释放预算，允许完成后提供新的真实关闭确认。
         * 已关闭且槽位已释放时幂等返回，不再注册阶段回调；允许发送完成与确认并发或重复到达。
         * 仍占槽位时最多绑定一个确认；本方法不负责关闭连接，资源owner仍须实际关闭传输。
         * @param actualTransportClosed 真实资源owner提供的非空完成阶段。
         * @throws IllegalStateException 订阅尚未关闭，或仍占槽位且已有确认在途。
         */
        public void releaseAfterTransportClosed(final CompletionStage<Void> actualTransportClosed) {
            Objects.requireNonNull(actualTransportClosed, "actualTransportClosed");
            synchronized (lock) {
                if (reason == null) {
                    throw new IllegalStateException("transport confirmation requires a closed subscription");
                }
                if (!retained.contains(this)) { return; }
                if (confirming) { throw new IllegalStateException("transport confirmation already in progress"); }
                confirming = true;
            }
            try {
                actualTransportClosed.whenComplete((ignored, error) -> transportClosed(error));
            } catch (RuntimeException | Error error) {
                synchronized (lock) { confirming = false; }
                throw error;
            }
        }

        /** 只有成功的资源终止确认才允许释放真正仍占用的预算。 */
        private void transportClosed(final Throwable error) {
            synchronized (lock) {
                confirming = false;
                if (error == null) {
                    sending = null;
                    quarantined = false;
                    releaseLocked(this);
                }
            }
            signal(this);
        }
    }
}
