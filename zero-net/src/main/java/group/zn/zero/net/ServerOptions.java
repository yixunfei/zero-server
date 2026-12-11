package group.zn.zero.net;

import java.util.Objects;

/**
 * 网络服务器配置。
 *
 * @param serverType 服务器类型。
 * @param host 监听主机。
 * @param port 监听端口，0 表示由系统选择。
 * @param bossThreads 接收连接线程数。
 * @param workerThreads IO 工作线程数。
 * @param maxFrameLength 最大 frame 或内容长度。
 * @param codecType 网络编解码类型。
 * @param httpRequestTimeout HTTP 完整请求和业务响应期限。
 * @param frameRequestTimeout TCP/WS完整应用帧准入到响应写完的期限；不适用于UDP/KCP/HTTP。
 * @author zn
 */
public record ServerOptions(
        ServerType serverType,
        String host,
        int port,
        int bossThreads,
        int workerThreads,
        int maxFrameLength,
        ServerCodecType codecType,
        NetworkTuning tuning,
        java.time.Duration httpRequestTimeout,
        java.time.Duration frameRequestTimeout) {

    /** HTTP 请求和响应的默认绝对期限。 */
    public static final java.time.Duration DEFAULT_HTTP_REQUEST_TIMEOUT = java.time.Duration.ofSeconds(30);

    /** TCP/WS应用请求的默认总期限，不替代连接初始化或部分读取期限。 */
    public static final java.time.Duration DEFAULT_FRAME_REQUEST_TIMEOUT = java.time.Duration.ofSeconds(10);

    /** 既有完整构造采用默认TCP/WS期限；HTTP期限含义不变。 */
    public ServerOptions(final ServerType serverType, final String host, final int port,
            final int bossThreads, final int workerThreads, final int maxFrameLength,
            final ServerCodecType codecType, final NetworkTuning tuning, final java.time.Duration httpRequestTimeout) {
        this(serverType, host, port, bossThreads, workerThreads, maxFrameLength, codecType,
                tuning, httpRequestTimeout, DEFAULT_FRAME_REQUEST_TIMEOUT);
    }

    /**
     * 使用默认资源预算创建配置；参数约束同完整构造器，线程安全。
     * @param serverType 服务类型。
     * @param host 主机。
     * @param port 端口。
     * @param bossThreads 接收线程数。
     * @param workerThreads IO 线程数。
     * @param maxFrameLength 最大完整帧字节数，TCP 含四字节长度前缀。
     * @param codecType codec 类型。
     */
    public ServerOptions(final ServerType serverType, final String host, final int port,
            final int bossThreads, final int workerThreads, final int maxFrameLength, final ServerCodecType codecType) {
        this(serverType, host, port, bossThreads, workerThreads, maxFrameLength, codecType, NetworkTuning.defaults());
    }

    /** 保持含 NetworkTuning 的既有构造方式，HTTP 期限使用默认值。 */
    public ServerOptions(final ServerType serverType, final String host, final int port,
            final int bossThreads, final int workerThreads, final int maxFrameLength,
            final ServerCodecType codecType, final NetworkTuning tuning) {
        this(serverType, host, port, bossThreads, workerThreads, maxFrameLength, codecType,
                tuning, DEFAULT_HTTP_REQUEST_TIMEOUT);
    }

    /**
     * 默认最大 frame 长度。
     */
    public static final int DEFAULT_MAX_FRAME_LENGTH = 16 * 1024 * 1024;

    /**
     * 创建网络服务器配置。
     *
     * @throws NullPointerException 当服务器类型、主机或编解码类型为空时抛出。
     * @throws IllegalArgumentException 当端口、线程数或长度非法时抛出。
     */
    public ServerOptions {
        Objects.requireNonNull(serverType, "serverType");
        Objects.requireNonNull(host, "host");
        Objects.requireNonNull(codecType, "codecType");
        Objects.requireNonNull(tuning, "tuning");
        Objects.requireNonNull(httpRequestTimeout, "httpRequestTimeout");
        Objects.requireNonNull(frameRequestTimeout, "frameRequestTimeout");
        if (frameRequestTimeout.compareTo(java.time.Duration.ofMillis(1)) < 0
                || frameRequestTimeout.compareTo(java.time.Duration.ofMillis(300000)) > 0
                || frameRequestTimeout.getNano() % 1000000 != 0) {
            throw new IllegalArgumentException("frameRequestTimeout must be whole milliseconds in 1..300000");
        }
        if (serverType != ServerType.TCP && serverType != ServerType.WEBSOCKET
                && !frameRequestTimeout.equals(DEFAULT_FRAME_REQUEST_TIMEOUT)) {
            throw new IllegalArgumentException("frameRequestTimeout is only implemented by TCP/WebSocket");
        }
        if (httpRequestTimeout.isZero() || httpRequestTimeout.isNegative()) {
            throw new IllegalArgumentException("httpRequestTimeout must be positive");
        }
        httpRequestTimeout.toNanos();
        if (port < 0 || port > 65535) {
            throw new IllegalArgumentException("port must be between 0 and 65535");
        }
        if (bossThreads <= 0) {
            throw new IllegalArgumentException("bossThreads must be positive");
        }
        if (workerThreads <= 0) {
            throw new IllegalArgumentException("workerThreads must be positive");
        }
        if (maxFrameLength <= 0) {
            throw new IllegalArgumentException("maxFrameLength must be positive");
        }
    }

    /**
     * 创建 TCP 默认配置。
     *
     * @param host 监听主机；不可为空。
     * @param port 监听端口，0 表示由系统选择。
     * @return TCP 配置；不可为空；线程安全。
     */
    public static ServerOptions tcp(final String host, final int port) {
        return defaults(ServerType.TCP, host, port, ServerCodecType.ZERO_BINARY);
    }

    /**
     * 创建 UDP 默认配置。
     *
     * @param host 监听主机；不可为空。
     * @param port 监听端口，0 表示由系统选择。
     * @return UDP 配置；不可为空；线程安全。
     */
    public static ServerOptions udp(final String host, final int port) {
        return defaults(ServerType.UDP, host, port, ServerCodecType.ZERO_BINARY);
    }

    /**
     * 创建 HTTP 默认配置。
     *
     * @param host 监听主机；不可为空。
     * @param port 监听端口，0 表示由系统选择。
     * @return HTTP 配置；不可为空；线程安全。
     */
    public static ServerOptions http(final String host, final int port) {
        return defaults(ServerType.HTTP, host, port, ServerCodecType.HTTP);
    }

    /**
     * 创建 WebSocket 默认配置。应用协议帧以二进制 WebSocket message 传输。
     *
     * @param host 监听主机；不可为空。
     * @param port 监听端口，0 表示由系统选择。
     * @return WebSocket 配置；不可为空；线程安全。
     */
    public static ServerOptions websocket(final String host, final int port) {
        return defaults(ServerType.WEBSOCKET, host, port, ServerCodecType.ZERO_BINARY);
    }

    /**
     * 创建 KCP 默认配置。
     *
     * @param host 监听主机；不可为空。
     * @param port 监听端口，0 表示由系统选择。
     * @return KCP 配置；不可为空；线程安全。
     */
    public static ServerOptions kcp(final String host, final int port) {
        return defaults(ServerType.KCP, host, port, ServerCodecType.ZERO_BINARY);
    }

    private static ServerOptions defaults(
            final ServerType serverType,
            final String host,
            final int port,
            final ServerCodecType codecType) {
        int workers = Math.max(1, Runtime.getRuntime().availableProcessors());
        return new ServerOptions(serverType, host, port, 1, workers, DEFAULT_MAX_FRAME_LENGTH, codecType);
    }

    /**
     * 返回更新最大 frame 长度后的配置。
     *
     * @param length 最大 frame 长度。
     * @return 新配置；不可为空；线程安全。
     */
    public ServerOptions withMaxFrameLength(final int length) {
        return new ServerOptions(serverType, host, port, bossThreads, workerThreads, length,
                codecType, tuning, httpRequestTimeout, frameRequestTimeout);
    }

    /**
     * 返回更新 IO 线程数后的配置。
     *
     * @param boss 接收连接线程数。
     * @param worker IO 工作线程数。
     * @return 新配置；不可为空；线程安全。
     */
    public ServerOptions withIoThreads(final int boss, final int worker) {
        return new ServerOptions(serverType, host, port, boss, worker, maxFrameLength,
                codecType, tuning, httpRequestTimeout, frameRequestTimeout);
    }

    /** @param value 不可变资源设置。 @return 更新后的独立配置；线程安全。 */
    public ServerOptions withTuning(final NetworkTuning value) {
        return new ServerOptions(serverType, host, port, bossThreads, workerThreads, maxFrameLength,
                codecType, value, httpRequestTimeout, frameRequestTimeout);
    }

    /** 返回更新 HTTP 完整请求与业务响应期限后的配置。 */
    public ServerOptions withHttpRequestTimeout(final java.time.Duration timeout) {
        return new ServerOptions(serverType, host, port, bossThreads, workerThreads, maxFrameLength,
                codecType, tuning, timeout, frameRequestTimeout);
    }

    /**
     * 设置TCP/WS完整应用请求期限；其他协议明确拒绝，不展示为已接通。
     * @param timeout 整毫秒1..300000；不会改变HTTP或连接初始化期限。
     * @return 不可变配置，线程安全，无资源副作用。
     * @throws IllegalArgumentException 期限非法或服务类型不是TCP/WS。
     */
    public ServerOptions withFrameRequestTimeout(final java.time.Duration timeout) {
        if (serverType != ServerType.TCP && serverType != ServerType.WEBSOCKET) {
            throw new IllegalArgumentException("frameRequestTimeout requires TCP/WebSocket");
        }
        return new ServerOptions(serverType, host, port, bossThreads, workerThreads, maxFrameLength,
                codecType, tuning, httpRequestTimeout, timeout);
    }

    /**
     * 返回监听地址。
     *
     * @return 监听地址；不可为空；线程安全。
     */
    public String bindAddress() {
        return host + ":" + port;
    }
}
