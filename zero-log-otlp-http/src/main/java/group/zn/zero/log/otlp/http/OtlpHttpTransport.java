package group.zn.zero.log.otlp.http;

import group.zn.zero.log.OtlpTransport;
import group.zn.zero.log.SpanData;

import java.net.ProxySelector;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.net.http.HttpTimeoutException;
import java.time.Duration;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.ScheduledThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * 本机 OTLP/HTTP JSON 出口。生成服务可按其在途预算合批，调用方负责先停止准入再关闭。
 * 出口使用固定路径、禁用重定向及代理，且不记录 Collector 响应内容。
 *
 * @author zn
 */
public final class OtlpHttpTransport implements OtlpTransport, AutoCloseable {
    private static final String JSON = "application/json";
    private static final Duration MAX_TIMEOUT = Duration.ofSeconds(30);
    private static final Duration MAX_CLOSE_TIMEOUT = Duration.ofMinutes(5);
    private static final int MAX_BATCH_SPANS = 32;
    private static final int MAX_BUFFERED_SPANS = 65_536;
    private static final long MAX_FLUSH_DELAY_NANOS = TimeUnit.MILLISECONDS.toNanos(500);

    private final URI endpoint;
    private final long timeoutNanos;
    private final Duration closeTimeout;
    private final OtlpTraceJson codec;
    private final HttpClient client;
    private final ScheduledThreadPoolExecutor deadlines;
    private final int maxBufferedSpans;
    private final int batchSize;
    private final long flushDelayNanos;
    /** 队列、交换中的 span 数及调度代际统一由本对象锁保护。 */
    private final ArrayDeque<QueuedSpan> queued = new ArrayDeque<>();
    private int outstanding;
    private long flushGeneration;
    private ScheduledFuture<?> flushTask;
    private boolean closed;

    /**
     * @param serviceId 稳定服务标识，最多 96 个 ASCII 字母、数字或分隔符。
     * @param port 本机 Collector 的 HTTP 接收端口。
     * @param timeout 一次交换的观察期限，包含响应体，最多 30 秒。
     * @param closeTimeout 客户端资源关闭的独立观察期限，最多 5 分钟。
     */
    public OtlpHttpTransport(final String serviceId, final int port, final Duration timeout,
            final Duration closeTimeout) {
        this(serviceId, port, timeout, closeTimeout, 0);
    }

    /**
     * 使用调用方已设定的 span 名额作为本地缓冲及 HTTP 在途总上限。
     * 批内每条 span 在真实回执后完成。队首等待计入它的原交换期限。
     * @param serviceId 稳定服务标识，最多 96 个 ASCII 字母、数字或分隔符。
     * @param port 本机 Collector 的 HTTP 接收端口。
     * @param timeout 从准入到回执的期限，最多 30 秒。
     * @param closeTimeout 客户端资源关闭的独立观察期限，最多 5 分钟。
     * @param maxBufferedSpans 排队及在途总上限，0 使用直接单条发送。
     */
    public OtlpHttpTransport(final String serviceId, final int port, final Duration timeout,
            final Duration closeTimeout, final int maxBufferedSpans) {
        Objects.requireNonNull(serviceId, "serviceId");
        Objects.requireNonNull(timeout, "timeout");
        Objects.requireNonNull(closeTimeout, "closeTimeout");
        if (!serviceId.matches("[A-Za-z0-9][A-Za-z0-9_.-]{0,95}") || port < 1 || port > 65_535
                || timeout.isZero() || timeout.isNegative() || timeout.compareTo(MAX_TIMEOUT) > 0
                || closeTimeout.isZero() || closeTimeout.isNegative() || closeTimeout.compareTo(MAX_CLOSE_TIMEOUT) > 0
                || maxBufferedSpans < 0 || maxBufferedSpans > MAX_BUFFERED_SPANS) {
            throw new IllegalArgumentException("invalid OTLP HTTP configuration");
        }
        this.endpoint = URI.create("http://127.0.0.1:" + port + "/v1/traces");
        this.timeoutNanos = timeout.toNanos();
        this.closeTimeout = closeTimeout;
        this.maxBufferedSpans = maxBufferedSpans;
        this.batchSize = Math.min(maxBufferedSpans, MAX_BATCH_SPANS);
        this.flushDelayNanos = Math.min(timeoutNanos / 3, MAX_FLUSH_DELAY_NANOS);
        this.codec = new OtlpTraceJson(serviceId);
        this.client = HttpClient.newBuilder().connectTimeout(timeout).proxy(ProxySelector.of(null))
                .followRedirects(HttpClient.Redirect.NEVER).version(HttpClient.Version.HTTP_1_1).build();
        this.deadlines = new ScheduledThreadPoolExecutor(1,
                Thread.ofPlatform().daemon().name("zero-otlp-deadline-" + serviceId).factory());
        deadlines.setRemoveOnCancelPolicy(true);
    }

    @Override
    public synchronized CompletionStage<Void> send(final SpanData span) {
        Objects.requireNonNull(span, "span");
        if (closed) {
            return CompletableFuture.failedStage(closedTransport());
        }
        if (batchSize == 0) {
            String body = codec.encode(span);
            return sendRequest(body, System.nanoTime() + timeoutNanos);
        }
        if (outstanding >= maxBufferedSpans) {
            return CompletableFuture.failedStage(new IllegalStateException("OTLP HTTP span capacity exhausted"));
        }
        var completion = new CompletableFuture<Void>();
        queued.addLast(new QueuedSpan(span, System.nanoTime(), completion));
        outstanding++;
        if (flushTask == null || queued.size() == batchSize) {
            scheduleFlush();
        }
        return completion.minimalCompletionStage();
    }

    private void scheduleFlush() {
        if (flushTask != null) {
            flushTask.cancel(false);
        }
        long generation = ++flushGeneration;
        long delay = queued.size() >= batchSize ? 0
                : queued.getFirst().acceptedAt() + flushDelayNanos - System.nanoTime();
        flushTask = deadlines.schedule(() -> flush(generation), delay, TimeUnit.NANOSECONDS);
    }

    private void flush(final long generation) {
        List<QueuedSpan> batch;
        synchronized (this) {
            if (closed || generation != flushGeneration) {
                return;
            }
            flushTask = null;
            int count = Math.min(batchSize, queued.size());
            batch = new ArrayList<>(count);
            for (int index = 0; index < count; index++) {
                batch.add(queued.removeFirst());
            }
            if (!queued.isEmpty()) {
                scheduleFlush();
            }
        }
        submitBatch(batch);
    }

    private void submitBatch(final List<QueuedSpan> batch) {
        long deadlineNanos = batch.getFirst().acceptedAt() + timeoutNanos;
        CompletionStage<Void> submitted;
        try {
            String body = codec.encode(batch.stream().map(QueuedSpan::span).toList());
            synchronized (this) {
                submitted = closed ? CompletableFuture.failedStage(closedTransport()) : sendRequest(body, deadlineNanos);
            }
        } catch (RuntimeException | Error failure) {
            submitted = CompletableFuture.failedStage(failure);
        }
        submitted.whenComplete((ignored, failure) -> finishBatch(batch, failure));
    }

    private void finishBatch(final List<QueuedSpan> batch, final Throwable failure) {
        synchronized (this) {
            outstanding -= batch.size();
        }
        for (var item : batch) {
            if (failure == null) {
                item.completion().complete(null);
            } else {
                item.completion().completeExceptionally(failure);
            }
        }
    }

    private CompletionStage<Void> sendRequest(final String body, final long deadlineNanos) {
        long remaining = deadlineNanos - System.nanoTime();
        if (remaining <= 0) {
            return CompletableFuture.failedStage(timedOut());
        }
        var request = HttpRequest.newBuilder(endpoint).timeout(Duration.ofNanos(remaining)).header("Content-Type", JSON)
                .POST(HttpRequest.BodyPublishers.ofString(body)).build();
        var result = new CompletableFuture<Void>();
        var exchange = client.sendAsync(request, ignored -> new BoundedOtlpResponse());
        var deadlineReached = new AtomicBoolean();
        var deadline = deadlines.schedule(() -> {
            deadlineReached.set(true);
            exchange.cancel(true);
        }, deadlineNanos - System.nanoTime(), TimeUnit.NANOSECONDS);
        exchange.whenComplete((response, failure) -> {
            deadline.cancel(false);
            if (deadlineReached.get() || deadlineNanos - System.nanoTime() <= 0
                    || failure instanceof HttpTimeoutException
                    || (failure != null && failure.getCause() instanceof HttpTimeoutException)) {
                result.completeExceptionally(timedOut());
            } else if (failure != null) {
                result.completeExceptionally(new IllegalStateException("OTLP HTTP exchange failed"));
            } else {
                completeResponse(result, response);
            }
        });
        return result.minimalCompletionStage();
    }

    private static void completeResponse(final CompletableFuture<Void> result, final HttpResponse<byte[]> response) {
        try {
            requireAccepted(response);
            result.complete(null);
        } catch (IllegalStateException rejection) {
            result.completeExceptionally(rejection);
        }
    }

    private static IllegalStateException timedOut() {
        return new IllegalStateException("OTLP HTTP exchange timed out");
    }

    private static IllegalStateException closedTransport() {
        return new IllegalStateException("OTLP HTTP transport is closed");
    }

    private static void requireAccepted(final HttpResponse<byte[]> response) {
        if (response.statusCode() != 200) {
            throw new IllegalStateException("OTLP HTTP response status " + response.statusCode());
        }
        String contentType = response.headers().firstValue("Content-Type").orElse("");
        if (!contentType.split(";", 2)[0].strip().toLowerCase(Locale.ROOT).equals(JSON)) {
            throw new IllegalStateException("invalid OTLP HTTP response type");
        }
        OtlpTraceJson.requireAccepted(response.body());
    }

    /** 取消仍活动的 HTTP 交换并有界等待客户端资源释放。 */
    @Override
    public void close() {
        List<QueuedSpan> abandoned = List.of();
        boolean initiate;
        synchronized (this) {
            initiate = !closed;
            if (initiate) {
                closed = true;
                flushTask = null;
                if (!queued.isEmpty()) {
                    abandoned = new ArrayList<>(queued);
                    queued.clear();
                }
            }
        }
        if (initiate) {
            try {
                client.shutdownNow();
            } finally {
                deadlines.shutdownNow();
                if (!abandoned.isEmpty()) {
                    finishBatch(abandoned, closedTransport());
                }
            }
        }
        try {
            long started = System.nanoTime();
            if (!client.awaitTermination(closeTimeout) || !deadlines.awaitTermination(
                    closeTimeout.toNanos() - (System.nanoTime() - started), TimeUnit.NANOSECONDS)) {
                throw new IllegalStateException("OTLP HTTP close timed out");
            }
        } catch (InterruptedException interrupted) {
            Thread.currentThread().interrupt();
            throw new IllegalStateException("OTLP HTTP close interrupted");
        }
    }

    private record QueuedSpan(SpanData span, long acceptedAt, CompletableFuture<Void> completion) { }
}
