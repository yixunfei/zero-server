package group.zn.zero.data.json.http;

import com.google.gson.JsonParser;
import group.zn.zero.data.json.DocumentErrorCode;
import group.zn.zero.data.json.StrictDocumentJson;
import group.zn.zero.net.http.HttpRequest;
import group.zn.zero.net.http.HttpRequestHandler;
import group.zn.zero.net.http.HttpResponse;
import group.zn.zero.security.AuthenticationProvider;
import group.zn.zero.security.SecurityContext;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.Instant;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.Executor;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.Semaphore;
import java.util.concurrent.TimeUnit;
import java.util.function.Consumer;
import java.util.function.Function;

/**
 * 服务身份 HTTP 适配器；同步存储只进入借用 IO 执行域，不拥有线程或存储生命周期。
 * 流程：有界准入 → 认证 → 严格解析/授权 → 期限复验 → 数据操作 → 脱敏响应。
 * 写开始后超时不释放容量，实际操作完成后才归还。实例可并发调用。
 * @author zn
 */
public final class DocumentHttpHandler implements HttpRequestHandler, AutoCloseable {
    /** 同步文档 API，只在 IO 执行域调用。 */
    private final Function<String, String> api;
    /** 不可变身份来源。 */
    private final AuthenticationProvider authentication;
    /** 借用、禁止 inline 的 IO 执行器。 */
    private final Executor io;
    /** 借用受管定时器。 */
    private final ScheduledExecutorService timer;
    /** 单请求预算。 */
    private final long timeoutNanos;
    /** 全局在途预算。 */
    private final Semaphore permits;
    /** 在途请求集，停止时不接收新任务。 */
    private final Set<Exchange> active = ConcurrentHashMap.newKeySet();
    /** 非阻塞脱敏观察器。 */
    private final Consumer<DocumentHttpObservation> observer;
    /** 与准入同锁保护的关闭状态。 */
    private boolean closed;

    /**
     * 借用显式执行资源；不创建线程、不访问数据，可并发使用。
     * @param api 同步 JSON API。 @param authentication 身份 SPI。
     * @param io 非 inline 受管 IO。 @param timer 受管 timer。
     * @param capacity 正在途上限。 @param timeout 正期限。 @param observer 快速、非阻塞结果观察器。
     * @throws IllegalArgumentException 预算无效。 @throws NullPointerException 必填依赖为空。
     */
    public DocumentHttpHandler(final Function<String, String> api, final AuthenticationProvider authentication,
            final Executor io, final ScheduledExecutorService timer, final int capacity, final Duration timeout,
            final Consumer<DocumentHttpObservation> observer) {
        this.api = Objects.requireNonNull(api, "api");
        this.authentication = Objects.requireNonNull(authentication, "authentication");
        this.io = Objects.requireNonNull(io, "io");
        this.timer = Objects.requireNonNull(timer, "timer");
        this.observer = Objects.requireNonNull(observer, "observer");
        if (capacity <= 0 || capacity > 65536 || timeout.isZero() || timeout.isNegative()) {
            throw new IllegalArgumentException("invalid HTTP execution budget");
        }
        timeoutNanos = timeout.toNanos();
        permits = new Semaphore(capacity);
    }

    /**
     * 有界异步请求入口，可并发；仅成功授权且期限内开始的写可能修改数据。
     * @param request 有界 HTTP 请求。
     * @return 独立响应 stage，不携带底层异常；超时不能解释为回滚。
     */
    @Override public CompletionStage<HttpResponse> handle(final HttpRequest request) {
        Exchange exchange = new Exchange();
        synchronized (this) {
            if (closed) return exchange.reject(DocumentHttpErrorCode.STOPPING);
            if (!permits.tryAcquire()) return exchange.reject(DocumentHttpErrorCode.OVERLOADED);
            active.add(exchange);
        }
        try {
            exchange.alarm = timer.schedule(exchange::expire, timeoutNanos, TimeUnit.NANOSECONDS);
            io.execute(() -> authenticate(request, exchange));
        } catch (RuntimeException failure) {
            exchange.finish(DocumentHttpResponses.error(DocumentHttpErrorCode.STOPPING, exchange.trace));
        }
        return exchange.result.minimalCompletionStage();
    }

    private void authenticate(final HttpRequest request, final Exchange exchange) {
        if (exchange.result.isDone()) return;
        try {
            Map<String, String> headers = headers(request);
            String authorization = headers.getOrDefault("authorization", "");
            if (!authorization.matches("(?i:Bearer) [A-Za-z0-9_-]{43,128}")) {
                exchange.finish(DocumentHttpResponses.error(DocumentHttpErrorCode.UNAUTHORIZED, exchange.trace));
                return;
            }
            var input = new AuthenticationProvider.AuthenticationRequest(authorization.substring(7),
                    "http", "unavailable", exchange.trace, Instant.now());
            authentication.authenticate(input).whenComplete((identity, failure) -> {
                if (exchange.result.isDone()) return;
                if (failure != null || identity == null || !identity.accepted()) {
                    exchange.finish(DocumentHttpResponses.error(DocumentHttpErrorCode.UNAUTHORIZED, exchange.trace));
                    return;
                }
                try { io.execute(() -> execute(request, headers, identity.context(), exchange)); }
                catch (RuntimeException rejected) {
                    exchange.finish(DocumentHttpResponses.error(DocumentHttpErrorCode.STOPPING, exchange.trace));
                }
            });
        } catch (RuntimeException failure) {
            exchange.finish(DocumentHttpResponses.error(DocumentHttpErrorCode.UNAUTHORIZED, exchange.trace));
        }
    }

    private void execute(final HttpRequest request, final Map<String, String> headers,
            final SecurityContext identity, final Exchange exchange) {
        if (exchange.result.isDone()) return;
        exchange.subject = identity.subject();
        try {
            DocumentHttpErrorCode invalid = validateTransport(request, headers);
            if (invalid != null) {
                exchange.finish(DocumentHttpResponses.error(invalid, exchange.trace));
                return;
            }
            String text = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(request.body())).toString();
            var json = StrictDocumentJson.parse(text);
            var domainValue = json.get("domain");
            var operationValue = json.get("operation");
            if (domainValue == null || operationValue == null || !domainValue.isJsonPrimitive()
                    || !domainValue.getAsJsonPrimitive().isString() || !operationValue.isJsonPrimitive()
                    || !operationValue.getAsJsonPrimitive().isString()) {
                exchange.finish(DocumentHttpResponses.error(DocumentHttpErrorCode.INVALID_REQUEST, exchange.trace));
                return;
            }
            String domain = domainValue.getAsString();
            String operation = operationValue.getAsString();
            if (!Set.of("create", "read", "update", "delete").contains(operation)) {
                exchange.finish(DocumentHttpResponses.error(DocumentHttpErrorCode.INVALID_REQUEST, exchange.trace));
                return;
            }
            if (!identity.allows(ServiceTokenAuthentication.permission(domain, operation))) {
                exchange.finish(DocumentHttpResponses.error(DocumentHttpErrorCode.FORBIDDEN, exchange.trace));
                return;
            }
            exchange.domain = domain;
            exchange.operation = operation;
            if (!exchange.start(identity, !"read".equals(operation))) return;
            try { exchange.finish(DocumentHttpResponses.api(api.apply(text), exchange.trace)); }
            catch (RuntimeException failure) {
                exchange.finish("read".equals(operation)
                        ? DocumentHttpResponses.error(DocumentHttpErrorCode.INTERNAL, exchange.trace)
                        : DocumentHttpResponses.error(503, DocumentErrorCode.WRITE_UNKNOWN, exchange.trace));
            } finally { exchange.release(); }
        } catch (group.zn.zero.core.error.ZeroException | java.nio.charset.CharacterCodingException failure) {
            exchange.finish(DocumentHttpResponses.error(DocumentHttpErrorCode.INVALID_REQUEST, exchange.trace));
        } catch (RuntimeException failure) {
            exchange.finish(DocumentHttpResponses.error(DocumentHttpErrorCode.INTERNAL, exchange.trace));
        }
    }

    private static Map<String, String> headers(final HttpRequest request) {
        Map<String, String> headers = new HashMap<>();
        request.headers().forEach((key, value) -> {
            if (headers.put(key.toLowerCase(Locale.ROOT), value) != null) throw new IllegalArgumentException("duplicate header");
        });
        return headers;
    }

    private static DocumentHttpErrorCode validateTransport(final HttpRequest request, final Map<String, String> headers) {
        if (!"/v1/documents/execute".equals(request.uri())) return DocumentHttpErrorCode.ROUTE_NOT_FOUND;
        if (!"POST".equals(request.method())) return DocumentHttpErrorCode.METHOD_NOT_ALLOWED;
        if (!headers.getOrDefault("content-type", "").matches("(?i)application/json(?:\\s*;\\s*charset=utf-8)?")) {
            return DocumentHttpErrorCode.UNSUPPORTED_MEDIA_TYPE;
        }
        return request.body().length > StrictDocumentJson.MAX_BYTES ? DocumentHttpErrorCode.TOO_LARGE : null;
    }

    /** 停止准入并等待实际操作退出，最多给定预算；线程安全，不关闭借用资源。
     * @param budget 正等待预算。 @return 是否排空；false 表示写结果仍可能未知。
     * @throws InterruptedException 等待被中断。 @throws IllegalArgumentException 预算非法。
     */
    public synchronized boolean drain(final Duration budget) throws InterruptedException {
        if (budget.isNegative() || budget.isZero()) throw new IllegalArgumentException("invalid drain budget");
        closed = true;
        long start = System.nanoTime();
        long remaining = budget.toNanos();
        while (!active.isEmpty() && remaining > 0) {
            TimeUnit.NANOSECONDS.timedWait(this, remaining);
            remaining = budget.toNanos() - (System.nanoTime() - start);
        }
        return active.isEmpty();
    }

    /** 停止准入；线程安全，已准入操作按原期限完成，不关闭借用资源。 */
    @Override public synchronized void close() { closed = true; }

    /**
     * 返回尚未释放名额的操作数；已开始的数据调用超时后仍计数，直到实际退出。
     * 线程安全的瞬时快照，不用于外部准入判断；owner 停止准入后可据此判断晚完成清理。
     * @return 非负在途数量；不修改状态或取得资源。
     */
    public int activeOperations() { return active.size(); }

    /** 单请求完成屏障；start/expire 互斥，响应和实际资源释放分离。 */
    private final class Exchange {
        /** 服务端生成的追踪 ID。 */
        private final String trace = UUID.randomUUID().toString();
        /** 单调开始时间。 */
        private final long created = System.nanoTime();
        /** 最多完成一次的响应。 */
        private final CompletableFuture<HttpResponse> result = new CompletableFuture<>();
        /** 定时任务；可能在赋值前触发。 */
        private volatile ScheduledFuture<?> alarm;
        /** 数据操作是否已经开始。 */
        private boolean started;
        /** 是否是写入。 */
        private boolean write;
        /** 已认证主体。 */
        private volatile String subject = "";
        /** 已授权域。 */
        private volatile String domain = "";
        /** 已授权操作。 */
        private volatile String operation = "";

        private synchronized boolean start(final SecurityContext identity, final boolean mutation) {
            if (result.isDone()) return false;
            if (identity.expired(Instant.now())) {
                finish(DocumentHttpResponses.error(DocumentHttpErrorCode.UNAUTHORIZED, trace));
                return false;
            }
            if (System.nanoTime() - created >= timeoutNanos) { expire(); return false; }
            started = true;
            write = mutation;
            return true;
        }

        private synchronized void expire() {
            HttpResponse response = started
                    ? DocumentHttpResponses.error(503, write ? DocumentErrorCode.WRITE_UNKNOWN : DocumentErrorCode.READ_FAILED, trace)
                    : DocumentHttpResponses.error(DocumentHttpErrorCode.DEADLINE_EXCEEDED, trace);
            finish(response);
        }

        private synchronized void finish(final HttpResponse response) {
            if (result.complete(response)) {
                if (alarm != null) alarm.cancel(false);
                String error = response.status() == 200 ? ""
                        : JsonParser.parseString(new String(response.body(), StandardCharsets.UTF_8))
                                .getAsJsonObject().get("errorCode").getAsString();
                try { observer.accept(new DocumentHttpObservation(trace, subject, domain, operation,
                        response.status(), error, System.nanoTime() - created)); }
                catch (RuntimeException failure) {
                    System.getLogger(DocumentHttpHandler.class.getName()).log(System.Logger.Level.WARNING,
                            "ZERO-DOCUMENT-HTTP-INTERNAL: request observer failed");
                }
            }
            if (!started) release();
        }

        private void release() {
            synchronized (DocumentHttpHandler.this) {
                if (active.remove(this)) permits.release();
                DocumentHttpHandler.this.notifyAll();
            }
        }

        private CompletionStage<HttpResponse> reject(final DocumentHttpErrorCode error) {
            finish(DocumentHttpResponses.error(error, trace));
            return result.minimalCompletionStage();
        }
    }
}
