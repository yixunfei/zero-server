package group.zn.zero.monitor;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.List;
import java.util.Objects;
import java.util.concurrent.Executor;
import java.util.function.BooleanSupplier;
import java.util.function.Supplier;

/**
 * Prometheus 只读端点；请求由调用方受管异步 executor 执行，本类不建池。
 * <p>registry 入口支持原有地址策略；snapshot 入口只允许127.0.0.1并强制Bearer。
 * 不提供TLS；health只表示端点响应，ready读取无IO内存探针。 @author zn
 */
public final class PrometheusHttpEndpoint implements AutoCloseable {
    /** 指标路径。 */
    public static final String METRICS_PATH = "/metrics";
    /** 端点存活路径。 */
    public static final String HEALTH_PATH = "/health";
    /** 受控就绪路径。 */
    public static final String READY_PATH = "/ready";
    /** Prometheus文本类型。 */
    private static final String METRICS_TYPE = "text/plain; version=0.0.4; charset=utf-8";
    /** 普通安全文本类型。 */
    private static final String TEXT_TYPE = "text/plain; charset=utf-8";
    /** 不含IO的线程安全就绪源。 */
    private final BooleanSupplier readiness;
    /** 仅内存快照格式化；不允许探针或外部IO。 */
    private final Supplier<String> metrics;
    /** 显式监听地址。 */
    private final InetSocketAddress bindAddress;
    /** token字节快照，不进入诊断信息。 */
    private final byte[] bearerToken;
    /** 外部管理的非内联执行器，本类不关闭。 */
    private final Executor executor;
    /** 由同步生命周期方法保护的HTTP实例。 */
    private HttpServer server;

    /**
     * 创建registry入口；构造无资源启动，线程安全。
     * @param bindAddress 地址，非回环须用带token的重载。 @param registry 指标表。
     * @param executor 受管异步执行器，禁止内联。 @throws IllegalArgumentException 非回环无token。
     */
    public PrometheusHttpEndpoint(final InetSocketAddress bindAddress, final MetricRegistry registry,
            final Executor executor) {
        this(bindAddress, registry, executor, null);
    }

    /**
     * 创建原registry入口；构造不绑定且不改输入，线程安全。
     * @param bindAddress 地址。 @param registry 指标表。 @param executor 受管异步执行器。
     * @param bearerToken 回环可为空；非空不得空白。 @throws IllegalArgumentException 不安全地址/token。
     */
    public PrometheusHttpEndpoint(final InetSocketAddress bindAddress, final MetricRegistry registry,
            final Executor executor, final String bearerToken) {
        this(bindAddress, registry, executor, bearerToken, () -> false);
    }

    /**
     * 创建带ready的registry入口；ready必须无IO且线程安全，构造不启动资源。
     * @param bindAddress 地址。 @param registry 指标表。 @param executor 异步受管执行器。
     * @param bearerToken 回环可为空。 @param readiness 就绪源，异常转503。
     * @throws NullPointerException 必需参数为空。 @throws IllegalArgumentException 不安全地址/token。
     */
    public PrometheusHttpEndpoint(final InetSocketAddress bindAddress, final MetricRegistry registry,
            final Executor executor, final String bearerToken, final BooleanSupplier readiness) {
        this(bindAddress, registrySource(registry), executor, bearerToken, readiness);
    }

    private PrometheusHttpEndpoint(final InetSocketAddress bindAddress, final Supplier<String> metrics,
            final Executor executor, final String bearerToken, final BooleanSupplier readiness) {
        this.bindAddress = Objects.requireNonNull(bindAddress, "bindAddress");
        this.metrics = Objects.requireNonNull(metrics, "metrics");
        this.readiness = Objects.requireNonNull(readiness, "readiness");
        this.executor = Objects.requireNonNull(executor, "executor");
        boolean loopback = bindAddress.getAddress() != null && bindAddress.getAddress().isLoopbackAddress();
        if ((bearerToken == null && !loopback) || (bearerToken != null && bearerToken.isBlank())) {
            throw new IllegalArgumentException("invalid monitor endpoint credentials");
        }
        this.bearerToken = bearerToken == null ? null : bearerToken.getBytes(StandardCharsets.UTF_8);
    }

    /**
     * 创建固定回环快照入口；构造不绑定、不建线程，supplier只读内存且线程安全。
     * @param port 0–65535，0为系统分配。 @param metrics 有界快照文本源。
     * @param executor 外部受管异步执行器。 @param bearerToken 32–128个URL安全字符。
     * @param readiness 无IO就绪源。 @return 新端点，未启动。
     * @throws group.zn.zero.core.error.ZeroException 参数非法；不携带秘密值。
     */
    public static PrometheusHttpEndpoint snapshot(final int port, final Supplier<String> metrics,
            final Executor executor, final String bearerToken, final BooleanSupplier readiness) {
        if (port < 0 || port > 65535 || bearerToken == null || !bearerToken.matches("[A-Za-z0-9_-]{32,128}")) {
            throw MetricContract.failure(MonitorErrorCode.CONFIG_INVALID, "invalid monitor endpoint configuration", null);
        }
        return new PrometheusHttpEndpoint(new InetSocketAddress("127.0.0.1", port),
                metrics, executor, bearerToken, readiness);
    }

    private static Supplier<String> registrySource(final MetricRegistry registry) {
        Objects.requireNonNull(registry, "registry");
        return () -> new PrometheusExporter().export(registry);
    }

    /**
     * 同步绑定并启动；重复启动幂等，线程安全；改变监听资源。
     * @throws IOException 端口占用或绑定失败。 @throws RuntimeException executor/HTTP启动失败。
     */
    public synchronized void start() throws IOException {
        if (server != null) { return; }
        HttpServer created = HttpServer.create(bindAddress, 0);
        try {
            created.createContext("/", this::handle);
            created.setExecutor(executor);
            created.start();
            server = created;
        } catch (RuntimeException | Error failure) {
            created.stop(0);
            throw failure;
        }
    }

    /** 立即停止端点；幂等且线程安全，不关闭注入executor，保留调用方已有中断。 */
    public synchronized void stop() {
        HttpServer current = server;
        server = null;
        boolean interrupted = Thread.currentThread().isInterrupted();
        try {
            if (current != null) { current.stop(0); }
        } finally {
            // JDK HttpServer.stop 可能清除中断；后续受管资源仍需看到调用方取消意图。
            if (interrupted) { Thread.currentThread().interrupt(); }
        }
    }

    /** 返回是否已启动；线程安全，无状态修改。 */
    public synchronized boolean isRunning() { return server != null; }

    /** 返回配置地址，port=0不替换；不可变且线程安全，无状态修改。 */
    public InetSocketAddress bindAddress() { return bindAddress; }

    /** 返回实际地址，未启动时为配置地址；线程安全，无状态修改。 */
    public synchronized InetSocketAddress address() { return server == null ? bindAddress : server.getAddress(); }

    /** 等同stop，线程安全且幂等。 */
    @Override
    public void close() { stop(); }

    private void handle(final HttpExchange exchange) throws IOException {
        try {
            if (!authorized(exchange)) { return; }
            String path = exchange.getRequestURI().getRawPath();
            if (!List.of(METRICS_PATH, HEALTH_PATH, READY_PATH).contains(path)) {
                send(exchange, 404, "not found\n", TEXT_TYPE);
            } else if (!"GET".equals(exchange.getRequestMethod())) {
                send(exchange, 405, "method not allowed\n", TEXT_TYPE);
            } else if (exchange.getRequestURI().getRawQuery() != null) {
                send(exchange, 400, "query not allowed\n", TEXT_TYPE);
            } else {
                respond(exchange, path);
            }
        } finally {
            exchange.close();
        }
    }

    private void respond(final HttpExchange exchange, final String path) throws IOException {
        String body;
        int status = 200;
        String type = TEXT_TYPE;
        try {
            if (METRICS_PATH.equals(path)) {
                body = metrics.get();
                type = METRICS_TYPE;
                if (body == null || body.getBytes(StandardCharsets.UTF_8).length > 65536) {
                    throw new IllegalStateException("monitor response budget exceeded");
                }
            } else if (READY_PATH.equals(path)) {
                boolean ready = readiness.getAsBoolean();
                status = ready ? 200 : 503;
                body = ready ? "ready\n" : "not ready\n";
            } else {
                body = "ok\n";
            }
        } catch (RuntimeException failure) {
            status = READY_PATH.equals(path) ? 503 : 500;
            body = (READY_PATH.equals(path) ? MonitorErrorCode.SYSTEM_PROBE_FAILED.code()
                    : MonitorErrorCode.EXPORT_FAILED.code()) + "\n";
        }
        send(exchange, status, body, type);
    }

    private boolean authorized(final HttpExchange exchange) throws IOException {
        if (bearerToken == null) { return true; }
        List<String> headers = exchange.getRequestHeaders().get("Authorization");
        String value = headers != null && headers.size() == 1 ? headers.getFirst() : null;
        boolean valid = value != null && value.startsWith("Bearer ") && value.indexOf(',') < 0
                && value.length() == bearerToken.length + 7
                && MessageDigest.isEqual(bearerToken, value.substring(7).getBytes(StandardCharsets.UTF_8));
        if (valid) { return true; }
        exchange.getResponseHeaders().set("WWW-Authenticate", "Bearer");
        send(exchange, 401, "unauthorized\n", TEXT_TYPE);
        return false;
    }

    private void send(final HttpExchange exchange, final int status, final String body,
            final String contentType) throws IOException {
        byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
        exchange.getResponseHeaders().set("Content-Type", contentType);
        exchange.getResponseHeaders().set("Cache-Control", "no-store");
        exchange.sendResponseHeaders(status, bytes.length);
        try (OutputStream output = exchange.getResponseBody()) { output.write(bytes); }
    }
}
