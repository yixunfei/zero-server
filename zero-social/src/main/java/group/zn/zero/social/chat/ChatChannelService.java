package group.zn.zero.social.chat;

import group.zn.zero.social.ReceiptStatus;
import group.zn.zero.social.SocialError;
import group.zn.zero.social.internal.SocialInputs;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.function.LongSupplier;

/**
 * 固定ACL频道的有界内存聊天；线程安全、同步、无线程/定时器，不拥有网络或外部存储。
 * 接受不等于客户端收到。窗口滑出会报告gap，精确收据保留至owner销毁，满时拒绝新意图。
 * 入口须认证subject；借用ACL/ticker只在状态锁外调用，异常保持失败且不写消息。
 * 命令先预留收据再调用ACL，防止未知结果被说成未记录；相同在途意图不重复执行。
 * @author zn
 */
public final class ChatChannelService implements AutoCloseable {
    /** 唯一状态锁，不跨外部权限、时钟或Future完成回调。 */
    private final Object lock = new Object();
    /** 构造时验证的不可变预算。 */
    private final ChatLimits limits;
    /** 借用的权限决策。 */
    private final ChatAccess access;
    /** 借用的单调时钟。 */
    private final LongSupplier nanoTime;
    /** 内存代际，重启后旧收据未知。 */
    private final String epoch = UUID.randomUUID().toString();
    /** 固定频道；内部窗口与收据由lock保护。 */
    private final Map<String, Channel> channels = new LinkedHashMap<>();
    /** 已接受主体的有界速率状态，不因窗口清空而无界建立新主体。 */
    private final Map<String, Rate> rates = new HashMap<>();
    /** 非取消的内部实际结束信号，只对外暴露最小stage。 */
    private final CompletableFuture<Void> drained = new CompletableFuture<>();
    /** 所有频道窗口消息计数。 */
    private int messagesTotal;
    /** 所有频道窗口文本UTF-8字节，不声称是堆对象总大小。 */
    private int bytesTotal;
    /** 包含在途预留的总收据计数。 */
    private int receiptsTotal;
    /** 尚未实际退出的写预留。 */
    private int inFlight;
    /** 写准入关闭标志；历史与收据仍可查。 */
    private boolean closed;

    /** @param limits 有界配置。 @param channels 预声明频道，构造期间不得并发修改。
     * @param access 借用的线程安全ACL；组件不关闭它。 */
    public ChatChannelService(final ChatLimits limits, final Set<String> channels, final ChatAccess access) {
        this(limits, channels, access, System::nanoTime);
    }

    /** @param limits 有界配置。 @param channels 固定频道集合，复制后不再引用输入集合。
     * @param access 借用ACL。 @param nanoTime 借用的单调纳秒钟，回调在锁外；允许测试控制。
     * @throws IllegalArgumentException 频道数量超预算。 */
    public ChatChannelService(final ChatLimits limits, final Set<String> channels,
            final ChatAccess access, final LongSupplier nanoTime) {
        this.limits = Objects.requireNonNull(limits, "limits");
        this.access = Objects.requireNonNull(access, "access");
        this.nanoTime = Objects.requireNonNull(nanoTime, "nanoTime");
        Objects.requireNonNull(channels, "channels");
        if (channels.size() > limits.maxChannels()) throw new IllegalArgumentException("channel capacity exceeded");
        channels.forEach(SocialInputs::identifier);
        channels.forEach(id -> this.channels.put(id, new Channel()));
    }

    /** 发送短文本；每主体/频道的operationId标识一个不变意图，同键不同文本冲突。
     * @param subject 可信主体。 @param channel 固定频道。 @param operationId 稳定请求键。
     * @param text 无控制符的有限UTF-8文本。 @return 原子接受的消息；不表示投递成功。
     * @throws group.zn.zero.core.error.ZeroException 非法、越权、预算、速率、关闭或在途/幂等冲突。 */
    public ChatMessage send(final String subject, final String channel, final String operationId, final String text) {
        validateIdentity(subject, channel, operationId);
        int bytes = SocialInputs.textBytes(text, limits.maxMessageBytes());
        Request key = new Request(subject, operationId);
        Reservation request;
        boolean owner;
        synchronized (lock) {
            requireOpen();
            Channel state = channel(channel);
            request = state.receipts.get(key);
            owner = request == null;
            if (owner) {
                if (state.receipts.size() >= limits.maxReceiptsPerChannel() || receiptsTotal >= limits.maxReceiptsTotal()) {
                    throw SocialError.SOCIAL_CAPACITY.failure();
                }
                request = new Reservation(text);
                state.receipts.put(key, request);
                receiptsTotal++;
                inFlight++;
            } else {
                if (!request.text.equals(text)) throw SocialError.SOCIAL_IDEMPOTENCY_CONFLICT.failure();
                if (request.result == null) throw SocialError.SOCIAL_IN_PROGRESS.failure();
            }
        }
        try {
            authorize(subject, channel, ChatAccess.Action.SEND);
            if (!owner) return request.result;
            long now = nanoTime.getAsLong();
            synchronized (lock) {
                requireOpen();
                request.result = commit(subject, channel(channel), text, bytes, now);
                return request.result;
            }
        } finally {
            if (owner) release(channel, key, request);
        }
    }

    /** 原子读取窗口；gap明确表示旧消息已滑出，并非静默返回完整历史。
     * @param subject 可信主体。 @param channel 频道。 @param afterSequence 最后已看到的序号，0为从头。
     * @param limit 1..maxQueryMessages。 @return 不可变有序分页；关闭后允许读取最终状态。 */
    public ChatHistory history(final String subject, final String channel, final long afterSequence, final int limit) {
        SocialInputs.identifier(subject);
        SocialInputs.identifier(channel);
        if (afterSequence < 0 || limit < 1 || limit > limits.maxQueryMessages()) throw SocialError.SOCIAL_INVALID_INPUT.failure();
        authorize(subject, channel, ChatAccess.Action.READ);
        synchronized (lock) {
            Channel state = channel(channel);
            if (afterSequence > state.sequence) throw SocialError.SOCIAL_VERSION_CONFLICT.failure();
            long first = state.window.isEmpty() ? 0 : state.window.getFirst().message.sequence();
            List<ChatMessage> selected = new ArrayList<>();
            for (Stored stored : state.window) {
                if (stored.message.sequence() > afterSequence && selected.size() < limit) selected.add(stored.message);
            }
            return new ChatHistory(epoch, channel, first, state.sequence, first > 0 && afterSequence < first - 1, selected);
        }
    }

    /** 查询本人请求；锁外ACL进行中的预留返回IN_PROGRESS，异代际永远不猜测未执行。
     * @param subject 可信主体。 @param channel 频道。 @param requestEpoch 发起请求时服务epoch。
     * @param operationId 原请求键。 @return 不可变结果；关闭后仍允许查询。
     * NOT_RECORDED只表示查询点无记录，不能证明尚未到达本组件的网络请求不会稍后执行。 */
    public ChatReceipt receipt(final String subject, final String channel, final String requestEpoch, final String operationId) {
        validateIdentity(subject, channel, operationId);
        SocialInputs.identifier(requestEpoch);
        authorize(subject, channel, ChatAccess.Action.SEND);
        synchronized (lock) {
            Channel state = channel(channel);
            if (!epoch.equals(requestEpoch)) return new ChatReceipt(epoch, ReceiptStatus.UNKNOWN_EPOCH, Optional.empty());
            Reservation found = state.receipts.get(new Request(subject, operationId));
            ReceiptStatus status = found == null ? ReceiptStatus.NOT_RECORDED
                    : found.result == null ? ReceiptStatus.IN_PROGRESS : ReceiptStatus.COMMITTED;
            return new ChatReceipt(epoch, status, Optional.ofNullable(found == null ? null : found.result));
        }
    }

    /** @return 本owner的随机进程代际，不是身份凭据。 */
    public String epoch() { return epoch; }
    /** @return 含正在ACL/ticker回调中的真实命令预留数量。 */
    public int inFlightCount() { synchronized (lock) { return inFlight; } }
    /** @return close后且所有写预留真实结束才完成；取消观察副本不取消命令或释放预算。 */
    public CompletionStage<Void> drained() { return drained.minimalCompletionStage(); }
    /** 非阻塞封写准入，不取消/等待借用ACL；迟到权限结果必须重新检查closed且不能提交。
     * 最终历史/收据仍可读；drained不声称外部连接或只读ACL调用已结束。 */
    @Override public void close() {
        synchronized (lock) { closed = true; }
        signalDrained();
    }

    private ChatMessage commit(final String subject, final Channel state, final String text, final int bytes, final long now) {
        if (state.sequence == Long.MAX_VALUE) throw SocialError.SOCIAL_SEQUENCE_EXHAUSTED.failure();
        Rate prior = rates.get(subject);
        if (prior == null && rates.size() >= limits.maxSubjects()) throw SocialError.SOCIAL_CAPACITY.failure();
        long windowNanos = limits.rateWindowMillis() * 1_000_000L;
        boolean newWindow = prior == null || now - prior.started >= windowNanos;
        if (!newWindow && prior.count >= limits.maxSendsPerWindow()) throw SocialError.SOCIAL_RATE_LIMIT.failure();
        int removedCount = 0;
        int removedBytes = 0;
        for (Stored old : state.window) {
            if (state.window.size() + 1 - removedCount <= limits.maxMessagesPerChannel()
                    && state.bytes + bytes - removedBytes <= limits.maxWindowBytesPerChannel()) break;
            removedCount++;
            removedBytes += old.bytes;
        }
        if (messagesTotal + 1 - removedCount > limits.maxMessagesTotal()
                || bytesTotal + bytes - removedBytes > limits.maxWindowBytesTotal()) throw SocialError.SOCIAL_CAPACITY.failure();
        ChatMessage result = new ChatMessage(state.sequence + 1, subject, text);
        for (int i = 0; i < removedCount; i++) state.window.removeFirst();
        state.window.addLast(new Stored(result, bytes));
        state.sequence++;
        state.bytes += bytes - removedBytes;
        messagesTotal += 1 - removedCount;
        bytesTotal += bytes - removedBytes;
        rates.put(subject, new Rate(newWindow ? now : prior.started, newWindow ? 1 : prior.count + 1));
        return result;
    }

    private void release(final String id, final Request key, final Reservation reservation) {
        synchronized (lock) {
            if (reservation.result == null) {
                channels.get(id).receipts.remove(key);
                receiptsTotal--;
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
    private void authorize(final String subject, final String channel, final ChatAccess.Action action) {
        if (!access.allowed(subject, channel, action)) throw SocialError.SOCIAL_FORBIDDEN.failure();
    }
    private void requireOpen() { if (closed) throw SocialError.SOCIAL_CLOSED.failure(); }
    private Channel channel(final String id) {
        Channel result = channels.get(id);
        if (result == null) throw SocialError.SOCIAL_UNKNOWN_CHANNEL.failure();
        return result;
    }
    private static void validateIdentity(final String subject, final String channel, final String operationId) {
        SocialInputs.identifier(subject);
        SocialInputs.identifier(channel);
        SocialInputs.identifier(operationId);
    }
    /** 每频道状态只由lock保护。 */
    private static final class Channel {
        private final ArrayDeque<Stored> window = new ArrayDeque<>();
        private final Map<Request, Reservation> receipts = new HashMap<>();
        private long sequence;
        private int bytes;
    }
    /** 预留本身计入收据预算，结果只在状态锁内写。 */
    private static final class Reservation {
        private final String text;
        private ChatMessage result;
        private Reservation(final String text) { this.text = text; }
    }
    private record Request(String subject, String operationId) { }
    private record Stored(ChatMessage message, int bytes) { }
    private record Rate(long started, int count) { }
}
