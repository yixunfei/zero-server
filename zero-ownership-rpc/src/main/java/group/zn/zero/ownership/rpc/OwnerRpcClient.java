package group.zn.zero.ownership.rpc;

import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.ownership.CommitResult;
import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.RpcResponse;
import group.zn.zero.rpc.RpcWorkScope;
import group.zn.zero.rpc.spi.RpcTransport;
import group.zn.zero.rpc.security.RpcRequestAssertion;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityContextBridge;
import group.zn.zero.security.SecurityMetadataAssertion;
import java.time.Duration;
import java.time.Instant;
import java.time.Clock;
import java.util.Objects;
import java.util.UUID;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;
import java.util.function.LongSupplier;

/**
 * 有主资源命令客户端；权威定位、精确投递、提交后回执，不自动重试。
 *
 * <p>OwnerRpcClient 先解析权威 owner 再将命令定向投递。
 * 超时需按原请求标识查询提交收据，避免改投另一实例造成重复意图。</p>
 *
 * @author zn
 */
public final class OwnerRpcClient {
    /** 权威路由到精确 provider 的解析器。 */
    private final OwnerRpcRouteResolver resolver;
    /** 借用的 request/response 传输。 */
    private final RpcTransport transport;
    /** caller 独占响应 topic。 */
    private final String replyTopic;
    /** 提交入口起的预算，覆盖排队、路由与发送；不提供硬取消。 */
    private final Duration timeout;
    /** 跨进程绝对时间与本机单调时间；不从业务线程的ThreadLocal延后读取。 */
    private final Clock clock;
    private final LongSupplier nanoTime;
    /** 注入的身份签名器；只有本地可信测试可为空。 */
    private final SecurityMetadataAssertion assertion;
    /** 真实在途完成前一直持有容量。 */
    private final RpcWorkScope work;

    /**
     * 创建客户端，构造无 IO，不拥有注入资源。
     * @param resolver 精确路由器；不可空。
     * @param transport 传输；不可空。
     * @param replyTopic caller 独占响应 topic。
     * @param timeout 正数毫秒预算；从commit入口起算，包含排队与路由。
     * @param assertion 身份签名器；生产认证 transport 必须提供。
     * @param executor 非内联受管 IO 执行器。
     * @param maximum 正在途预算。
     */
    public OwnerRpcClient(final OwnerRpcRouteResolver resolver, final RpcTransport transport,
            final String replyTopic, final Duration timeout, final SecurityMetadataAssertion assertion,
            final Executor executor, final int maximum) {
        this(resolver, transport, replyTopic, timeout, assertion, executor, maximum, Clock.systemUTC(), System::nanoTime);
    }

    /** 包内时钟注入用于确定性验证，生产公开构造始终使用系统时钟。 */
    OwnerRpcClient(final OwnerRpcRouteResolver resolver, final RpcTransport transport,
            final String replyTopic, final Duration timeout, final SecurityMetadataAssertion assertion,
            final Executor executor, final int maximum, final Clock clock, final LongSupplier nanoTime) {
        this.resolver = Objects.requireNonNull(resolver);
        this.transport = Objects.requireNonNull(transport);
        this.replyTopic = OwnedStateCommand.text(replyTopic, 249);
        this.timeout = Objects.requireNonNull(timeout);
        if (timeout.isNegative() || timeout.toMillis() < 1) throw new IllegalArgumentException("invalid timeout");
        timeout.toNanos(); // 提前拒绝无法表示的单调预算，不能溢出为无限或负期限。
        this.clock = Objects.requireNonNull(clock);
        this.nanoTime = Objects.requireNonNull(nanoTime);
        this.assertion = assertion;
        work = new RpcWorkScope(executor, maximum, OwnershipErrorCode.CLOSED, OwnershipErrorCode.OVERLOADED);
    }

    /**
     * 异步提交完整状态；线程安全，不直接修改调用方状态。
     * @param command 显式资源、CAS 与幂等键，不可空。
     * @param traceId 可追踪标识，不可空白。
     * @return 只读提交回执；失败/超时可能结果未知，应显式以原命令经新 owner 重放。
     */
    public CompletionStage<CommitResult<String>> commit(final OwnedStateCommand command, final String traceId) {
        return commit(command, traceId, timeout);
    }

    /**
     * 使用上游剩余预算提交；取其与本客户端预算的较小值，不重新起算完整配置期限。
     * @param command 完整资源、CAS和幂等键；不可空。
     * @param traceId 关联标识；不可空白。
     * @param remainingBudget 上游当前剩余时间；零表示已到期，负数非法。
     * @return 只读实际完成阶段；取消观察不取消排队/实际操作，不提前释放在途容量。
     * 路由本身的阻塞IO由provider配置限制；本方法不强制中断同步路由，返回失败仍须保留原操作查询责任。
     */
    public CompletionStage<CommitResult<String>> commit(final OwnedStateCommand command, final String traceId,
            final Duration remainingBudget) {
        Objects.requireNonNull(command);
        OwnedStateCommand.text(traceId, 256);
        Objects.requireNonNull(remainingBudget);
        if (remainingBudget.isNegative()) throw new IllegalArgumentException("negative remaining budget");
        Duration budget = remainingBudget.compareTo(timeout) < 0 ? remainingBudget : timeout;
        long started = nanoTime.getAsLong();
        Instant deadline = clock.instant().plus(budget);
        return work.submit(() -> send(command, traceId, started, budget.toNanos(), deadline));
    }

    private CompletionStage<CommitResult<String>> send(final OwnedStateCommand command, final String traceId,
            final long started, final long budget, final Instant deadline) {
        remainingDeadline(started, budget, deadline);
        var target = resolver.resolve(command.resource());
        var provider = target.provider();
        String correlation = UUID.randomUUID().toString();
        var payload = OwnerRpcCodec.encode(new OwnerRpcEnvelope(target.lease(), command));
        var identity = security();
        Instant sentDeadline = remainingDeadline(started, budget, deadline);
        if (identity != null && identity.expiresAt().isBefore(sentDeadline)) sentDeadline = identity.expiresAt();
        var request = new RpcRequest(correlation, replyTopic, OwnerRpcRouteResolver.SERVICE,
                OwnerRpcRouteResolver.METHOD, traceId, sentDeadline, RpcMode.REQUEST_RESPONSE,
                provider.requestTopic(), provider.consumerGroup(), command.resource().resourceId(), null, payload);
        var signed = identity == null ? request
                : RpcRequestAssertion.sign(request, identity.withRequestIdentifiers(traceId, correlation), assertion);
        return transport.request(signed).thenApply(response -> result(signed, response));
    }

    /** 单调预算阻止本机墙钟回退续期；原绝对期限同时限制墙钟前跳。 */
    private Instant remainingDeadline(final long started, final long budget, final Instant deadline) {
        long remaining = budget - (nanoTime.getAsLong() - started);
        Instant now = clock.instant();
        if (remaining <= 0 || !deadline.isAfter(now)) {
            throw ZeroException.of(group.zn.zero.rpc.error.RpcErrorCode.REQUEST_TIMEOUT);
        }
        Instant monotonicDeadline = now.plusNanos(remaining);
        return monotonicDeadline.isBefore(deadline) ? monotonicDeadline : deadline;
    }

    private static CommitResult<String> result(final RpcRequest request, final RpcResponse response) {
        if (!request.correlationId().equals(response.correlationId()) || !request.traceId().equals(response.traceId())) {
            throw ZeroException.of(OwnershipErrorCode.INVALID_REQUEST);
        }
        if (!SystemErrorCode.OK.code().equals(response.errorCode().code())) {
            throw ZeroException.of(response.errorCode(), response.errorCode().message(), null);
        }
        return OwnerRpcCodec.decodeResult(response.payload());
    }

    private SecurityContext security() {
        if (assertion == null) return null;
        var context = SecurityContextBridge.current().orElse(null);
        if (context == null || context.expired(Instant.now())) throw ZeroException.of(OwnershipErrorCode.INVALID_REQUEST);
        return context;
    }

    /** 停止准入并等待真实调用结束；非阻塞、幂等，不取消远端提交或关闭传输。 */
    public CompletionStage<Void> stop() { return work.stop(); }
}
