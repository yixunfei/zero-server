package group.zn.zero.log;

import java.time.Clock;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * 可关闭 span，关闭时异步提交 exporter。
 *
 * @author zn
 */
public final class TraceSpan implements AutoCloseable {

    private final TraceContext context;
    private final String name;
    private final TraceSpanKind kind;
    private final Instant startedAt;
    private final TraceExporter exporter;
    private final Clock clock;
    private final TraceContext previousContext;
    private final Map<String, String> attributes = new LinkedHashMap<>();
    private final AtomicBoolean ended = new AtomicBoolean();
    private TraceFailure error;
    /** 导出结果可供观察者等待或记录失败；不吞掉 exporter 的异常。 */
    private final java.util.concurrent.CompletableFuture<Void> exportResult = new java.util.concurrent.CompletableFuture<>();
    /** scoped模式必须在创建线程关闭；detached模式为null且不修改任何线程scope。 */
    private final Thread owner;

    TraceSpan(
            final TraceContext context,
            final String name,
            final TraceSpanKind kind,
            final TraceExporter exporter,
            final Clock clock,
            final TraceContext previousContext,
            final boolean scoped) {
        this.context = Objects.requireNonNull(context, "context");
        this.name = Objects.requireNonNull(name, "name");
        this.kind = Objects.requireNonNull(kind, "kind");
        this.exporter = Objects.requireNonNull(exporter, "exporter");
        this.clock = Objects.requireNonNull(clock, "clock");
        this.previousContext = previousContext;
        this.owner = scoped ? Thread.currentThread() : null;
        this.startedAt = clock.instant();
    }

    /** @return span 上下文；不可变。 */
    public TraceContext context() { return context; }

    /**
     * 添加 span 属性。
     *
     * @param key 配置级诊断属性名；最多64字符，不可为空。
     * @param value 非敏感值；最多256字符，不可为空；禁止原始业务载荷。
     * @return 当前span；线程安全，结束后不修改；最多32属性/累计4096码元。
     */
    public synchronized TraceSpan attribute(final String key, final String value) {
        Objects.requireNonNull(key, "key");
        Objects.requireNonNull(value, "value");
        if (!ended.get()) {
            String safe = TraceAttributes.checkedValue(attributes, key, value);
            attributes.put(key, safe);
        }
        return this;
    }

    /**
     * 只记录固定失败分类，不持有或导出异常消息、堆栈、cause。
     *
     * @param throwable 异常；不可为空。
     * @return 当前span；线程安全，结束后不修改。
     */
    public synchronized TraceSpan error(final Throwable throwable) {
        Objects.requireNonNull(throwable, "throwable");
        if (!ended.get()) error = TraceFailure.from(throwable);
        return this;
    }

    /**
     * 结束 span 并异步导出，操作幂等。
     *
     * @throws RuntimeException 非创建线程/作用域关闭顺序错误或导出失败；异步结果通过 exportResult 观察。
     */
    @Override
    public synchronized void close() {
        if (owner != null && Thread.currentThread() != owner) throw new IllegalStateException("span must close on its creating thread");
        if (ended.get()) return;
        if (owner != null && TraceRuntime.currentContext() != context) {
            throw new IllegalStateException("span scopes must close in reverse opening order");
        }
        ended.set(true);
        if (owner != null) TraceRuntime.restore(previousContext);
        try {
            SpanData data = new SpanData(context, name, kind, startedAt, clock.instant(), attributes, error);
            exporter.export(data).whenComplete((ignored, failure) -> {
                if (failure == null) exportResult.complete(null);
                else exportResult.completeExceptionally(failure);
            });
        } catch (RuntimeException | Error failure) {
            exportResult.completeExceptionally(failure);
            throw failure;
        }
    }

    /** 返回只读的异步导出结果；线程安全，关闭之前保持未完成。@return 成功或失败完成的阶段。 */
    public java.util.concurrent.CompletionStage<Void> exportResult() {
        return exportResult.minimalCompletionStage();
    }
}
