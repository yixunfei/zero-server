package group.zn.zero.social.friends;

import group.zn.zero.social.ReceiptStatus;
import group.zn.zero.social.SocialError;
import group.zn.zero.social.internal.SocialInputs;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.TreeMap;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;

/**
 * 单owner内存好友关系；线程安全、同步、无线程；pair、双方索引、版本及精确收据同锁提交。
 * 墓碑保留版本，不把双方列表分开写成伪事务。无持久化、通知或外部资源所有权。
 * 入口验证subject身份；借用ACL在锁外运行，命令先预留有界意图，关闭重核阻止迟到提交。
 * @author zn
 */
public final class FriendshipService implements AutoCloseable {
    /** 关系、索引和收据的原子边界，不持锁调用外部代码。 */
    private final Object lock = new Object();
    /** 已校验不可变限额。 */
    private final FriendshipLimits limits;
    /** 由组合根借用的权限判断，不负责认证token。 */
    private final FriendshipAccess access;
    /** 本次内存owner代际。 */
    private final String epoch = UUID.randomUUID().toString();
    /** 唯一pair事实源，包含保留版本的墓碑。 */
    private final Map<Pair, Friendship> pairs = new HashMap<>();
    /** 双方有界索引，引用同一pair而非复制两份状态。 */
    private final Map<String, SubjectState> subjects = new HashMap<>();
    /** 最终和真实在途意图共用同一预算。 */
    private final Map<Request, Reservation> receipts = new HashMap<>();
    /** 包含真实在途的主体收据计数，拒绝后归还。 */
    private final Map<String, Integer> receiptsPerSubject = new HashMap<>();
    /** close且真实写预留全部退出后的内部信号。 */
    private final CompletableFuture<Void> drained = new CompletableFuture<>();
    /** 包括锁外权限回调的写预留计数。 */
    private int inFlight;
    /** 只封写准入，不提前清除查询证据。 */
    private boolean closed;

    /** @param limits 所有限额已在record构造时验证。 @param access 线程安全借用ACL；不由本组件关闭。 */
    public FriendshipService(final FriendshipLimits limits, final FriendshipAccess access) {
        this.limits = Objects.requireNonNull(limits, "limits");
        this.access = Objects.requireNonNull(access, "access");
    }

    /** 发起新申请，不自动接受对方反向申请。
     * @param subject 可信申请者。 @param target 对方。 @param expectedVersion 首次0，否则墓碑版本。
     * @param operationId 主体内唯一意图键。 @return 原子提交的PENDING状态，或原键原结果。 */
    public Friendship request(final String subject, final String target, final long expectedVersion, final String operationId) {
        return execute(subject, target, expectedVersion, operationId, FriendshipAccess.Action.REQUEST);
    }

    /** 仅被邀请方可接受；即使ACL允许也不能由申请者自我接受。
     * @param subject 可信接受者。 @param target 原申请者。 @param expectedVersion 当前关系版本。
     * @param operationId 主体内唯一意图键。 @return 原子提交的ACCEPTED状态或原结果。 */
    public Friendship accept(final String subject, final String target, final long expectedVersion, final String operationId) {
        return execute(subject, target, expectedVersion, operationId, FriendshipAccess.Action.ACCEPT);
    }

    /** 取消本人发起的待处理申请，或删除本人已接受关系；保存墓碑版本。
     * @param subject 可信操作者。 @param target 对方。 @param expectedVersion 当前版本。
     * @param operationId 主体内唯一意图键。 @return 同时对双方可见的REMOVED状态或原结果。 */
    public Friendship remove(final String subject, final String target, final long expectedVersion, final String operationId) {
        return execute(subject, target, expectedVersion, operationId, FriendshipAccess.Action.REMOVE);
    }

    /** 本人查询，按对方标识字典序分页，含墓碑；每次原子快照，跨页不提供事务隔离。
     * @param subject 可信主体。 @param afterTarget 空字符串从头，否则上页游标。
     * @param limit 1..maxPageSize。 @return 独立不可变页；关闭后仍可读取最终关系。 */
    public FriendshipPage list(final String subject, final String afterTarget, final int limit) {
        SocialInputs.identifier(subject);
        if (afterTarget == null || limit < 1 || limit > limits.maxPageSize()) throw SocialError.SOCIAL_INVALID_INPUT.failure();
        if (!afterTarget.isEmpty()) SocialInputs.identifier(afterTarget);
        authorize(subject, subject, FriendshipAccess.Action.READ);
        synchronized (lock) {
            SubjectState state = subjects.get(subject);
            if (state == null) return new FriendshipPage(epoch, List.of(), "");
            var remaining = state.index.tailMap(afterTarget, false).entrySet().iterator();
            List<Friendship> selected = new ArrayList<>();
            String last = "";
            while (remaining.hasNext() && selected.size() < limit) {
                var entry = remaining.next();
                selected.add(pairs.get(entry.getValue()));
                last = entry.getKey();
            }
            return new FriendshipPage(epoch, selected, remaining.hasNext() ? last : "");
        }
    }

    /** 查询本人意图，不能传另一个操作者读取其收据。
     * @param subject 可信主体。 @param requestEpoch 请求时的epoch。 @param operationId 原请求键。
     * @return 当前查询点结果；预留期间IN_PROGRESS，异代际UNKNOWN_EPOCH；关闭后仍可查。
     * NOT_RECORDED不是尚未到达此owner的网络请求不会稍后执行的证明。 */
    public FriendshipReceipt receipt(final String subject, final String requestEpoch, final String operationId) {
        SocialInputs.identifier(subject);
        SocialInputs.identifier(requestEpoch);
        SocialInputs.identifier(operationId);
        authorize(subject, subject, FriendshipAccess.Action.RECEIPT);
        synchronized (lock) {
            if (!epoch.equals(requestEpoch)) return new FriendshipReceipt(epoch, ReceiptStatus.UNKNOWN_EPOCH, Optional.empty());
            Reservation found = receipts.get(new Request(subject, operationId));
            ReceiptStatus status = found == null ? ReceiptStatus.NOT_RECORDED
                    : found.result == null ? ReceiptStatus.IN_PROGRESS : ReceiptStatus.COMMITTED;
            return new FriendshipReceipt(epoch, status, Optional.ofNullable(found == null ? null : found.result));
        }
    }

    /** @return 当前内存owner代际，不是可恢复状态或身份凭据。 */
    public String epoch() { return epoch; }
    /** @return 包括锁外ACL调用的真实写预留数。 */
    public int inFlightCount() { synchronized (lock) { return inFlight; } }
    /** @return close且真实写预留全部结束后才完成的只读观察stage。 */
    public CompletionStage<Void> drained() { return drained.minimalCompletionStage(); }
    /** 非阻塞封写，不取消借用ACL；晚返回命令重核closed并拒绝。
     * 保留最终关系与收据；drained不代表外部连接、只读调用或借用ACL已经关闭。 */
    @Override public void close() {
        synchronized (lock) { closed = true; }
        signalDrained();
    }

    private Friendship execute(final String subject, final String target, final long version,
            final String operationId, final FriendshipAccess.Action action) {
        SocialInputs.identifier(subject);
        SocialInputs.identifier(target);
        SocialInputs.identifier(operationId);
        if (subject.equals(target) || version < 0 || version == Long.MAX_VALUE) throw SocialError.SOCIAL_INVALID_INPUT.failure();
        Request key = new Request(subject, operationId);
        Intent intent = new Intent(target, version, action);
        Reservation request;
        boolean owner;
        synchronized (lock) {
            requireOpen();
            request = receipts.get(key);
            owner = request == null;
            if (owner) {
                int count = receiptsPerSubject.getOrDefault(subject, 0);
                if (count >= limits.maxReceiptsPerSubject() || receipts.size() >= limits.maxReceiptsTotal()) {
                    throw SocialError.SOCIAL_CAPACITY.failure();
                }
                request = new Reservation(intent);
                receipts.put(key, request);
                receiptsPerSubject.put(subject, count + 1);
                inFlight++;
            } else {
                if (!request.intent.equals(intent)) throw SocialError.SOCIAL_IDEMPOTENCY_CONFLICT.failure();
                if (request.result == null) throw SocialError.SOCIAL_IN_PROGRESS.failure();
            }
        }
        try {
            authorize(subject, target, action);
            if (!owner) return request.result;
            synchronized (lock) {
                requireOpen();
                request.result = commit(subject, target, version, action);
                return request.result;
            }
        } finally {
            if (owner) release(key, request);
        }
    }

    private Friendship commit(final String subject, final String target, final long version, final FriendshipAccess.Action action) {
        Pair key = Pair.of(subject, target);
        Friendship previous = pairs.get(key);
        long current = previous == null ? 0 : previous.version();
        if (version != current) throw SocialError.SOCIAL_VERSION_CONFLICT.failure();
        if (current == Long.MAX_VALUE) throw SocialError.SOCIAL_SEQUENCE_EXHAUSTED.failure();
        Friendship.State next = transition(subject, previous, action);
        SubjectState left = subjects.get(key.first);
        SubjectState right = subjects.get(key.second);
        checkCapacity(previous, left, right, next);
        Friendship result = new Friendship(key.first, key.second,
                action == FriendshipAccess.Action.REQUEST ? subject : previous.requester(), current + 1, next);
        if (left == null) left = new SubjectState();
        if (right == null) right = new SubjectState();
        adjust(left, previous, next);
        adjust(right, previous, next);
        left.index.put(key.second, key);
        right.index.put(key.first, key);
        subjects.put(key.first, left);
        subjects.put(key.second, right);
        pairs.put(key, result);
        return result;
    }

    private void checkCapacity(final Friendship previous, final SubjectState left,
            final SubjectState right, final Friendship.State next) {
        if (previous == null && (pairs.size() >= limits.maxPairs()
                || subjects.size() + (left == null ? 1 : 0) + (right == null ? 1 : 0) > limits.maxSubjects()
                || left != null && left.index.size() >= limits.maxPairsPerSubject()
                || right != null && right.index.size() >= limits.maxPairsPerSubject())) throw SocialError.SOCIAL_CAPACITY.failure();
        for (SubjectState state : new SubjectState[] {left, right}) {
            int pending = state == null ? 0 : state.pending;
            int friends = state == null ? 0 : state.friends;
            pending += delta(previous, next, Friendship.State.PENDING);
            friends += delta(previous, next, Friendship.State.ACCEPTED);
            if (pending > limits.maxPendingPerSubject() || friends > limits.maxFriendsPerSubject()) {
                throw SocialError.SOCIAL_CAPACITY.failure();
            }
        }
    }
    private static Friendship.State transition(final String subject, final Friendship previous, final FriendshipAccess.Action action) {
        if (action == FriendshipAccess.Action.REQUEST && (previous == null || previous.state() == Friendship.State.REMOVED)) {
            return Friendship.State.PENDING;
        }
        if (previous != null && previous.state() == Friendship.State.PENDING) {
            if (action == FriendshipAccess.Action.ACCEPT && !previous.requester().equals(subject)) return Friendship.State.ACCEPTED;
            if (action == FriendshipAccess.Action.REMOVE && previous.requester().equals(subject)) return Friendship.State.REMOVED;
        }
        if (action == FriendshipAccess.Action.REMOVE && previous != null && previous.state() == Friendship.State.ACCEPTED) {
            return Friendship.State.REMOVED;
        }
        throw SocialError.SOCIAL_RELATION_STATE.failure();
    }
    private static int delta(final Friendship previous, final Friendship.State next, final Friendship.State state) {
        return (next == state ? 1 : 0) - (previous != null && previous.state() == state ? 1 : 0);
    }
    private static void adjust(final SubjectState subject, final Friendship previous, final Friendship.State next) {
        subject.pending += delta(previous, next, Friendship.State.PENDING);
        subject.friends += delta(previous, next, Friendship.State.ACCEPTED);
    }
    private void release(final Request key, final Reservation reservation) {
        synchronized (lock) {
            if (reservation.result == null) {
                receipts.remove(key);
                int count = receiptsPerSubject.get(key.subject) - 1;
                if (count == 0) receiptsPerSubject.remove(key.subject); else receiptsPerSubject.put(key.subject, count);
            }
            inFlight--;
        }
        signalDrained();
    }
    private void signalDrained() {
        boolean complete;
        synchronized (lock) { complete = closed && inFlight == 0; }
        if (complete) drained.complete(null);
    }
    private void requireOpen() { if (closed) throw SocialError.SOCIAL_CLOSED.failure(); }
    private void authorize(final String subject, final String target, final FriendshipAccess.Action action) {
        if (!access.allowed(subject, target, action)) throw SocialError.SOCIAL_FORBIDDEN.failure();
    }
    /** canonical key不会因请求方向变化。 */
    private record Pair(String first, String second) {
        private static Pair of(final String first, final String second) {
            return first.compareTo(second) < 0 ? new Pair(first, second) : new Pair(second, first);
        }
    }
    /** 索引含墓碑，仅引用唯一pair，计数与关系同锁改变。 */
    private static final class SubjectState {
        private final TreeMap<String, Pair> index = new TreeMap<>();
        private int pending;
        private int friends;
    }
    /** 在途与最终收据使用同一预算槽。 */
    private static final class Reservation {
        private final Intent intent;
        private Friendship result;
        private Reservation(final Intent intent) { this.intent = intent; }
    }
    private record Request(String subject, String operationId) { }
    private record Intent(String target, long version, FriendshipAccess.Action action) { }
}
