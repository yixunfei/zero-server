package group.zn.zero.monitor;

import java.io.IOException;
import java.net.InetSocketAddress;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.EnumMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.concurrent.Executor;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.TimeUnit;
import java.util.function.LongSupplier;
import java.util.function.Supplier;

/**
 * 固定JVM监控生命周期；业务不建池，本类不关闭注入执行器。
 * <pre>NEW → 绑定HTTP(not-ready) → RUNNING → 定时采样/原子发布 → CLOSED</pre>
 * <p>生命周期锁不覆盖bean读取；HTTP仅读取一个不可变发布状态，关闭后拒绝迟到发布。
 * @author zn
 */
public final class MonitorService implements AutoCloseable {
    /** 同步采样源；仅被单个定时任务调用。 */
    private final Supplier<MonitorSnapshot> sampler;
    /** 调用方拥有的单线程调度器。 */
    private final ScheduledExecutorService scheduler;
    /** 单调时间源；测试可控。 */
    private final LongSupplier nanos;
    /** 固定延迟毫秒。 */
    private final long intervalMillis;
    /** 过期阈值纳秒。 */
    private final long staleNanos;
    /** 本服务拥有的HTTP生命周期。 */
    private final PrometheusHttpEndpoint endpoint;
    /** 只读无状态导出器。 */
    private final PrometheusExporter exporter = new PrometheusExporter();
    /** 可选附加快照与独立失败诊断；不影响 JVM 采样就绪。 */
    private final AdditionalMetrics additional;
    /** 原子发布不可变状态；不使用多个独立volatile字段组合快照。 */
    private volatile Published state = new Published(null, 0, 0, false, false);
    /** 生命周期锁保护的唯一采样任务。 */
    private ScheduledFuture<?> task;

    /**
     * 创建服务，不启动资源；构造后公共方法线程安全。
     * @param sampler 固定JVM采样器。 @param interval 1000–10000毫秒，整数毫秒。
     * @param scheduler 外部单线程scheduler，不允许内联执行任务。
     * @param httpExecutor 外部有界异步HTTP executor，本服务不关闭它。
     * @param port 回环端口0–65535。 @param bearerToken 32–128个URL安全字符。
     * @throws NullPointerException 依赖为空。 @throws group.zn.zero.core.error.ZeroException 参数非法。
     */
    public MonitorService(final JvmMetricSampler sampler, final Duration interval,
            final ScheduledExecutorService scheduler, final Executor httpExecutor,
            final int port, final String bearerToken) {
        this(Objects.requireNonNull(sampler, "sampler")::sample, interval, scheduler, httpExecutor,
                port, bearerToken, System::nanoTime);
    }

    MonitorService(final Supplier<MonitorSnapshot> sampler, final Duration interval,
            final ScheduledExecutorService scheduler, final Executor httpExecutor,
            final int port, final String bearerToken, final LongSupplier nanos) {
        this(sampler, interval, scheduler, httpExecutor, port, bearerToken, nanos, List.of(), List::of);
    }

    /**
     * 创建含显式附加只读快照的监控；不启动资源，公共方法线程安全。
     * @param sampler JVM 采样器。 @param interval JVM 固定采样间隔。
     * @param scheduler 外部受管调度器。 @param httpExecutor 外部受管 HTTP 执行器。
     * @param port 回环端口。 @param bearerToken 与所有监控请求共用的凭据。
     * @param definitions 不可为空、有序的附加定义，构造时复制，禁止与 JVM/诊断重名。
     * @param extraSampler 线程安全的只读内存快照，不得 IO/阻塞；返回有序样本，允许为空。
     * 合并帧仍限制64定义、64样本、64KiB；附加失败输出 up=0 和累计失败次数，保留 JVM，ready 不变。
     * @throws NullPointerException 依赖为空。 @throws group.zn.zero.core.error.ZeroException 配置/定义非法。
     */
    public MonitorService(final JvmMetricSampler sampler, final Duration interval,
            final ScheduledExecutorService scheduler, final Executor httpExecutor,
            final int port, final String bearerToken, final List<MetricDefinition> definitions,
            final Supplier<List<MetricSample>> extraSampler) {
        this(Objects.requireNonNull(sampler, "sampler")::sample, interval, scheduler, httpExecutor,
                port, bearerToken, System::nanoTime, definitions, extraSampler);
    }

    MonitorService(final Supplier<MonitorSnapshot> sampler, final Duration interval,
            final ScheduledExecutorService scheduler, final Executor httpExecutor,
            final int port, final String bearerToken, final LongSupplier nanos,
            final List<MetricDefinition> definitions, final Supplier<List<MetricSample>> extraSampler) {
        additional = new AdditionalMetrics(definitions, extraSampler);
        this.sampler = Objects.requireNonNull(sampler, "sampler");
        this.scheduler = Objects.requireNonNull(scheduler, "scheduler");
        this.nanos = Objects.requireNonNull(nanos, "nanos");
        Objects.requireNonNull(interval, "interval");
        if (interval.compareTo(Duration.ofSeconds(1)) < 0 || interval.compareTo(Duration.ofSeconds(10)) > 0
                || interval.getNano() % 1_000_000 != 0) {
            throw MetricContract.failure(MonitorErrorCode.CONFIG_INVALID, "invalid sampling interval", null);
        }
        intervalMillis = interval.toMillis();
        staleNanos = interval.toNanos() * 3;
        endpoint = PrometheusHttpEndpoint.snapshot(port, this::metrics, httpExecutor, bearerToken, this::ready);
    }

    /**
     * 先绑定HTTP再提交立即首采样和固定延迟任务；重复运行时幂等，不可重启关闭实例。
     * @throws group.zn.zero.core.error.ZeroException 绑定/调度失败或实例已关闭；失败后清理端点。
     * 线程安全；修改生命周期，不关闭注入池；致命Error清理后原样上抛。
     */
    public synchronized void start() {
        if (state.closed()) {
            throw MetricContract.failure(MonitorErrorCode.START_FAILED, "monitor is closed", null);
        }
        if (state.running()) { return; }
        try { endpoint.start(); }
        catch (IOException | RuntimeException failure) {
            state = new Published(null, 0, 0, false, true);
            throw MetricContract.failure(MonitorErrorCode.START_FAILED, "monitor endpoint start failed", failure);
        } catch (Error fatal) {
            state = new Published(null, 0, 0, false, true);
            throw fatal;
        }
        state = new Published(null, 0, 0, true, false);
        try {
            task = scheduler.scheduleWithFixedDelay(this::collect, 0, intervalMillis, TimeUnit.MILLISECONDS);
        } catch (RuntimeException | Error failure) {
            try { close(); }
            catch (RuntimeException cleanup) { failure.addSuppressed(cleanup); }
            if (failure instanceof Error fatal) { throw fatal; }
            throw MetricContract.failure(MonitorErrorCode.SCHEDULING_FAILED, "monitor scheduling failed", failure);
        }
    }

    /** 返回最近完整帧；无帧时为空，不执行采样；不可变且线程安全，无状态修改。 */
    public Optional<MonitorSnapshot> snapshot() { return Optional.ofNullable(state.frame()); }

    /** 返回生命周期/新鲜度/探针共同决定的ready；无IO、线程安全，不改变数据。 */
    public boolean ready() {
        Published current = state;
        return ready(current, nanos.getAsLong());
    }

    /** 返回实际回环地址；未运行时为配置地址，线程安全，无数据修改。 */
    public InetSocketAddress address() { return endpoint.address(); }

    /**
     * 永久关闭准入、取消任务并停止HTTP；幂等且线程安全，不等待采样、不关闭注入池。
     * @throws group.zn.zero.core.error.ZeroException 取消/停止异常；状态仍永久closed。
     */
    @Override
    public synchronized void close() {
        Published current = state;
        if (current.closed()) { return; }
        state = new Published(current.frame(), current.publishedNanos(), current.failures(), false, true);
        RuntimeException failure = null;
        try { if (task != null) { task.cancel(true); } }
        catch (RuntimeException cause) { failure = cause; }
        try { endpoint.stop(); }
        catch (RuntimeException cause) {
            if (failure == null) { failure = cause; }
            else { failure.addSuppressed(cause); }
        }
        if (failure != null) {
            throw MetricContract.failure(MonitorErrorCode.CLOSE_FAILED, "monitor close failed", failure);
        }
    }

    private void collect() {
        if (!state.running()) { return; }
        MonitorSnapshot frame;
        try { frame = Objects.requireNonNull(sampler.get(), "sampler result"); }
        catch (RuntimeException failure) {
            Map<MonitorSnapshot.Probe, MonitorSnapshot.ProbeStatus> statuses = new EnumMap<>(MonitorSnapshot.Probe.class);
            for (var probe : MonitorSnapshot.Probe.values()) { statuses.put(probe, MonitorSnapshot.ProbeStatus.FAILED); }
            frame = new MonitorSnapshot(Instant.now(), List.of(), statuses);
        }
        synchronized (this) {
            Published current = state;
            if (current.running() && !current.closed()) {
                state = new Published(frame, nanos.getAsLong(),
                        current.failures() + (frame.failed() ? 1 : 0), true, false);
            }
        }
    }

    private boolean fresh(final Published current, final long now) {
        return current.frame() != null && elapsed(current, now) <= staleNanos;
    }

    private boolean ready(final Published current, final long now) {
        return current.running() && !current.closed() && fresh(current, now) && current.frame().successful();
    }

    private long elapsed(final Published current, final long now) {
        return Math.max(0L, now - current.publishedNanos());
    }

    private String metrics() {
        Published current = state;
        long now = nanos.getAsLong();
        Instant time = Instant.now();
        List<MetricSample> samples = new ArrayList<>();
        MonitorSnapshot frame = current.frame();
        if (fresh(current, now)) { samples.addAll(frame.samples()); }
        if (frame != null) {
            for (var entry : frame.probeStatuses().entrySet()) {
                double value = switch (entry.getValue()) { case SUCCESS -> 1; case UNSUPPORTED -> 0; case FAILED -> -1; };
                samples.add(new MetricSample("zero_monitor_probe_status", value,
                        Map.of("probe", entry.getKey().name().toLowerCase(Locale.ROOT)), time));
            }
            samples.add(new MetricSample("zero_monitor_sample_age_seconds", elapsed(current, now) / 1_000_000_000.0,
                    Map.of(), time));
        }
        samples.add(new MetricSample("zero_monitor_ready", ready(current, now) ? 1 : 0, Map.of(), time));
        samples.add(new MetricSample("zero_monitor_sampling_failures_total", current.failures(), Map.of(), time));
        return additional.export(exporter, samples, time);
    }

    /** 单次原子发布的全部抓取状态。 */
    private record Published(MonitorSnapshot frame, long publishedNanos, long failures, boolean running, boolean closed) { }
}
