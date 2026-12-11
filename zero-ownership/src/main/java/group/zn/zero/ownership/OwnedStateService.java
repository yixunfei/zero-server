package group.zn.zero.ownership;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.Objects;
import java.util.Optional;
import java.util.function.LongSupplier;

/**
 * 单资源的业务状态变更桥接：提交状态与原响应，共用既有事务fence和历史收据。
 * 同步、可并发调用，只在受管IO域使用；借用provider，不创建或关闭资源。
 * 组合根须认证/授权主体并限制真实在途；主体字符串本身不是认证凭据。
 * @author zn
 */
public final class OwnedStateService {
    /** 一个字段的结构上限；运行预算可以更小，不允许无界字符串。 */
    private static final int MAX_FIELD_BYTES = 1_048_576;
    /** 绑定资源与启动身份，不能由业务输入改变。 */
    private final OwnershipResource resource;
    private final ProcessIncarnation process;
    /** 原子配套的权威租约与持久状态端口，由组合根持有。 */
    private final OwnershipStore owners;
    private final FencedStateStore<CommittedState> states;
    /** 配置预检后的字段预算。 */
    private final Limits limits;

    /** 不可变业务意图；input是原始有界文本，格式变化属于不同意图。 */
    public record Intent(String subject, String operation, String requestId, StateVersion expectedVersion, String input) {
        /** 基础标识先校验；实际输入预算由服务在任何IO之前校验。 */
        public Intent {
            bounded(subject, 512); bounded(operation, 96);
            if (subject.isBlank() || operation.isBlank()) throw new IllegalArgumentException("blank mutation identity");
            StateCommitKey.validateRequestId(requestId);
            bounded(requestId, 1536);
            Objects.requireNonNull(expectedVersion); Objects.requireNonNull(input);
        }
    }

    /** 业务纯计算产物；框架提交前检查预算，不与业务共享可变集合。 */
    public record Change(String state, String response) {
        /** 状态与响应均不可空；业务可使用明确的空文本或JSON值。 */
        public Change { Objects.requireNonNull(state); Objects.requireNonNull(response); }
    }

    /** 与状态一起原子持久化的意图指纹和原响应；不是业务输入的直接信任结果。 */
    public record CommittedState(String fingerprint, String state, String response) {
        /** 校验固定摘要格式，不接受未知格式或空状态/响应。 */
        public CommittedState {
            Objects.requireNonNull(fingerprint); Objects.requireNonNull(state); Objects.requireNonNull(response);
            if (!fingerprint.matches("[a-f0-9]{64}")) throw new IllegalArgumentException("invalid mutation fingerprint");
        }
    }

    /** 独立字段字节预算，启动时校验，不以0表示默认或无限。 */
    public record Limits(int inputBytes, int stateBytes, int responseBytes) {
        /** 三项预算都必须在1..1048576内。 */
        public Limits {
            if (inputBytes < 1 || inputBytes > MAX_FIELD_BYTES || stateBytes < 1 || stateBytes > MAX_FIELD_BYTES
                    || responseBytes < 1 || responseBytes > MAX_FIELD_BYTES) throw new IllegalArgumentException("invalid mutation budgets");
        }
        /** 验证存储产物的实际UTF-8预算；不改变对象，不取得资源。 */
        public void validate(final CommittedState value) {
            Objects.requireNonNull(value); bounded(value.state(), stateBytes); bounded(value.response(), responseBytes);
        }
    }

    /**
     * 业务校验和纯计算；不能IO、发送消息、修改共享对象或自行提交。
     * 并发争用时可能多次计算；只有存储CAS决定唯一提交，不承诺任意外部副作用恰好一次。
     */
    @FunctionalInterface
    public interface Mutation {
        /** @return 下一业务状态和原响应；异常不提交，不自动重试。current为空表示版本0。 */
        Change apply(Intent intent, Optional<String> current);
    }

    /** 固定资源/进程、借用配套provider；无IO，授权与生命周期由组合根负责。 */
    public OwnedStateService(final OwnershipResource resource, final ProcessIncarnation process,
            final OwnershipStore owners, final FencedStateStore<CommittedState> states, final Limits limits) {
        this.resource = Objects.requireNonNull(resource); this.process = Objects.requireNonNull(process);
        this.owners = Objects.requireNonNull(owners); this.states = Objects.requireNonNull(states);
        this.limits = Objects.requireNonNull(limits);
        bounded(resource.resourceType(), 512); bounded(resource.resourceId(), 512);
    }

    /**
     * 在既有剩余期限内计算并提交一次；相同意图的历史收据直接返回原响应。
     * @param lease 可信路由/租约会话取得的租约，必须属于绑定资源和本启动实例。
     * @param intent 已通过入口认证/授权的业务意图；input是原始文本。
     * @param mutation 线程安全的纯计算SPI，可能并发调用。
     * @param remainingNanos 原单调剩余预算，不重新起算；供应器须线程安全。
     * @return 原子提交后的版本与原响应；超时/存储失败不证明未执行，使用lookup核对。
     */
    public CommitResult<String> execute(final OwnershipLease lease, final Intent intent,
            final Mutation mutation, final LongSupplier remainingNanos) {
        Objects.requireNonNull(lease); Objects.requireNonNull(mutation); Objects.requireNonNull(remainingNanos);
        String fingerprint = fingerprint(intent);
        if (!resource.equals(lease.resource()) || !process.equals(lease.owner())) throw failure(OwnershipErrorCode.WRONG_OWNER);
        requireTime(remainingNanos); owners.assertCurrent(lease); requireTime(remainingNanos);
        var prior = receipt(intent, fingerprint); requireTime(remainingNanos);
        if (prior.isPresent()) return prior.get();
        var current = states.read(resource); requireTime(remainingNanos);
        current.ifPresent(value -> stored(value.value()));
        if (!current.map(StateSnapshot::version).orElse(StateVersion.initial()).equals(intent.expectedVersion())) {
            var raced = receipt(intent, fingerprint); requireTime(remainingNanos);
            return raced.orElseThrow(() -> failure(OwnershipErrorCode.VERSION_CONFLICT));
        }
        var change = Objects.requireNonNull(mutation.apply(intent, current.map(value -> value.value().state())));
        var next = new CommittedState(fingerprint, change.state(), change.response()); limits.validate(next);
        requireTime(remainingNanos);
        CommitResult<CommittedState> result;
        try {
            result = states.commit(new StateCommitRequest<>(resource, lease, intent.expectedVersion(), intent.requestId(), next));
        } catch (OwnershipException conflict) {
            if (conflict.errorCode() != OwnershipErrorCode.REQUEST_CONFLICT
                    && conflict.errorCode() != OwnershipErrorCode.VERSION_CONFLICT) throw conflict;
            // 仅核对确定的并发冲突；绝不再次提交，也不把provider故障转换为空结果。
            requireTime(remainingNanos);
            var raced = receipt(intent, fingerprint); requireTime(remainingNanos);
            if (raced.isPresent()) return raced.get();
            throw conflict;
        }
        requireTime(remainingNanos);
        stored(result.payload());
        if (!fingerprint.equals(result.payload().fingerprint())) throw failure(OwnershipErrorCode.CORRUPT_STATE);
        return new CommitResult<>(result.committed(), result.replayed(), result.newVersion(), result.payload().response());
    }

    /**
     * 无副作用核对原意图，不要求活owner，不执行Mutation；调用方仍须认证/授权。
     * @return 历史版本和原响应；空仅表示未观察到，不能证明未执行或触发自动重发。
     * 不同主体/输入/操作/版本复用原ID时抛REQUEST_CONFLICT，绝不泄露原响应。
     */
    public Optional<CommitResult<String>> lookup(final Intent intent) { return receipt(intent, fingerprint(intent)); }

    private Optional<CommitResult<String>> receipt(final Intent intent, final String fingerprint) {
        return states.findReceipt(new StateCommitKey(resource, intent.requestId())).map(receipt -> {
            CommittedState value = receipt.result().value(); stored(value);
            if (!receipt.expectedVersion().equals(intent.expectedVersion()) || !fingerprint.equals(value.fingerprint())) {
                throw failure(OwnershipErrorCode.REQUEST_CONFLICT);
            }
            return new CommitResult<>(false, true, receipt.result().version(), value.response());
        });
    }

    private String fingerprint(final Intent intent) {
        Objects.requireNonNull(intent); bounded(intent.input(), limits.inputBytes());
        try {
            var digest = MessageDigest.getInstance("SHA-256");
            text(digest, resource.resourceType()); text(digest, resource.resourceId()); number(digest, resource.generation());
            text(digest, intent.subject()); text(digest, intent.operation()); text(digest, intent.requestId());
            number(digest, intent.expectedVersion().value()); text(digest, intent.input());
            return HexFormat.of().formatHex(digest.digest());
        } catch (NoSuchAlgorithmException impossible) { throw new IllegalStateException("SHA-256 unavailable", impossible); }
    }

    private void stored(final CommittedState value) {
        try { limits.validate(value); }
        catch (IllegalArgumentException | NullPointerException invalid) {
            throw new OwnershipException(OwnershipErrorCode.CORRUPT_STATE, "stored mutation exceeds format or budget", invalid);
        }
    }

    private static void text(final MessageDigest digest, final String value) {
        byte[] encoded = value.getBytes(StandardCharsets.UTF_8); number(digest, encoded.length); digest.update(encoded);
    }
    private static void number(final MessageDigest digest, final long value) {
        for (int shift = 56; shift >= 0; shift -= 8) digest.update((byte) (value >>> shift));
    }
    private static void requireTime(final LongSupplier remaining) {
        if (remaining.getAsLong() <= 0) throw failure(OwnershipErrorCode.DEADLINE_EXCEEDED);
    }
    private static OwnershipException failure(final OwnershipErrorCode error) { return new OwnershipException(error, error.message()); }

    /** 不分配临时UTF-8数组即可拒绝超限和不配对代理字符；结构上限防整数溢出。 */
    private static void bounded(final String value, final int maximum) {
        Objects.requireNonNull(value);
        if (value.length() > maximum) throw new IllegalArgumentException("mutation text budget exceeded");
        int bytes = 0;
        for (int index = 0; index < value.length(); index++) {
            char current = value.charAt(index);
            if (current < 128) bytes++;
            else if (current < 2048) bytes += 2;
            else if (Character.isHighSurrogate(current)) {
                if (++index >= value.length() || !Character.isLowSurrogate(value.charAt(index))) {
                    throw new IllegalArgumentException("mutation text requires valid Unicode");
                }
                bytes += 4;
            } else if (Character.isLowSurrogate(current)) throw new IllegalArgumentException("mutation text requires valid Unicode");
            else bytes += 3;
            if (bytes > maximum) throw new IllegalArgumentException("mutation text budget exceeded");
        }
    }
}
