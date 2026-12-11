package group.zn.zero.log;

import java.time.Clock;
import java.util.Objects;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.function.Supplier;

/**
 * trace 上下文门面，提供同步和异步边界。
 *
 * @author zn
 */
public final class TraceRuntime {

    private static final ThreadLocal<TraceContext> CURRENT = new ThreadLocal<>();

    private final TraceSampler sampler;
    private final TraceExporter exporter;
    private final Clock clock;

    /**
     * 创建 trace 运行时。
     *
     * @param sampler 采样策略；不可为空。
     * @param exporter exporter；不可为空。
     */
    public TraceRuntime(final TraceSampler sampler, final TraceExporter exporter) {
        this(sampler, exporter, Clock.systemUTC());
    }

    TraceRuntime(final TraceSampler sampler, final TraceExporter exporter, final Clock clock) {
        this.sampler = Objects.requireNonNull(sampler, "sampler");
        this.exporter = Objects.requireNonNull(exporter, "exporter");
        this.clock = Objects.requireNonNull(clock, "clock");
    }

    /**
     * 开始一个 span。未采样时返回空操作 span，仍保留上下文传播。
     *
     * @param name span 名称；不可为空。
     * @param kind span 类型；不可为空。
     * @return 可关闭 span；不可为空。
     */
    public TraceSpan startSpan(final String name, final TraceSpanKind kind) {
        return create(name, kind, CURRENT.get(), true);
    }

    /**
     * 创建异步span；不取得任何线程作用域，可在实际完成线程关闭。
     * @param name 固定诊断操作名，不可放入凭据或业务载荷。
     * @param kind span类型，不可为空。
     * @param parent 显式父上下文；null开始新的链路，不读取当前线程。
     * @return 独立生命周期span；属性/结束可跨线程，关闭幂等；无新线程。
     */
    public TraceSpan startDetachedSpan(final String name, final TraceSpanKind kind, final TraceContext parent) {
        return create(name, kind, parent, false);
    }

    private TraceSpan create(final String name, final TraceSpanKind kind, final TraceContext parent, final boolean scoped) {
        SpanData.requireName(name);
        Objects.requireNonNull(kind, "kind");
        boolean sampled = sampler.sample(name, parent);
        TraceContext context = new TraceContext(
                parent == null ? randomId(32) : parent.traceId(),
                randomId(16),
                parent == null ? null : parent.spanId(), sampled);
        TraceExporter selected = sampled ? exporter : span -> CompletableFuture.completedFuture(null);
        TraceSpan span = new TraceSpan(context, name, kind, selected, clock, parent, scoped);
        if (scoped) CURRENT.set(context);
        return span;
    }

    /** @return 当前线程上下文，可为空；无副作用。 */
    public static TraceContext currentContext() { return CURRENT.get(); }

    /**
     * 在当前线程调用供应商并恢复作用域；不自动绑定返回stage的未来续段。
     * 跨线程任务须在登记时调用capture，或显式runWithContext。
     *
     * @param supplier 异步供应商；不可为空。
     * @param <T> 结果类型。
     * @return 原异步结果；不可为空。
     */
    public static <T> CompletionStage<T> wrap(final Supplier<CompletionStage<T>> supplier) {
        Objects.requireNonNull(supplier, "supplier");
        TraceContext captured = CURRENT.get();
        TraceContext previous = CURRENT.get();
        if (captured != null) {
            CURRENT.set(captured);
        }
        try {
            return supplier.get();
        } catch (RuntimeException exception) {
            return CompletableFuture.failedFuture(exception);
        } finally {
            restore(previous);
        }
    }

    /**
     * 登记时捕获上下文，执行时安装并在异常/成功后恢复执行线程原scope。
     * @param action 之后交给受管执行器或完成回调的有限动作；不可为空。
     * @return 不取得线程/队列的包装；捕获null时明确清空执行线程scope再恢复。
     */
    public static Runnable capture(final Runnable action) {
        Objects.requireNonNull(action, "action");
        TraceContext captured = CURRENT.get();
        return () -> runWithContext(captured, action);
    }

    /**
     * 在指定上下文中执行同步回调，适用于异步 executor 的显式包装。
     *
     * @param context 捕获的上下文，可为空。
     * @param action 回调；不可为空。
     */
    public static void runWithContext(final TraceContext context, final Runnable action) {
        Objects.requireNonNull(action, "action");
        TraceContext previous = CURRENT.get();
        if (context == null) {
            CURRENT.remove();
        } else {
            CURRENT.set(context);
        }
        try {
            action.run();
        } finally {
            restore(previous);
        }
    }

    static void restore(final TraceContext previous) {
        if (previous == null) {
            CURRENT.remove();
        } else {
            CURRENT.set(previous);
        }
    }

    private static String randomId(final int length) {
        return UUID.randomUUID().toString().replace("-", "").substring(0, length);
    }
}
