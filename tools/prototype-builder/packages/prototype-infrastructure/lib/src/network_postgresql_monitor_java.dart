import 'package:prototype_application/prototype_application.dart';

/// 外层组合根复用两个既有 owner，不创建第二份网络 IO 或业务执行域。
String networkPostgresqlMonitorJava(MonitorSchema schema) =>
    r'''package group.zn.zero.prototype;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.monitor.JvmMetricSampler;
import group.zn.zero.monitor.MonitorService;
import group.zn.zero.net.ServerType;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.prototype.handler.GreetingService;
import group.zn.zero.data.json.JsonDocumentApi;
import group.zn.zero.data.postgresql.PostgresqlDriverSettings;
import java.util.function.Function;
import group.zn.zero.prototype.handler.HandlerServer;
import group.zn.zero.runtime.bootstrap.MonitoringExecutors;
import java.time.Duration;
import java.util.Map;
import java.util.Objects;

/** 持久文档业务与JVM监控组合根；串行启动/关闭，查询可并发。 @author zn */
public final class NetworkPostgresqlMonitorMain implements AutoCloseable {
    /** 仅监控使用的受管资源，业务/数据资源归NetworkPostgresqlDataMain。 */
    private final MonitoringExecutors resources;
    private final MonitorService monitor;
    private final NetworkPostgresqlDataMain server;
    private boolean closed;

    /** 校验全部输入，先启动监控再创建业务监听，失败反向回滚。
     * @param ports 与生成时所选TCP/WS精确一致的映射；复制而不修改
     * @param settings 外部数据库配置，不记录原值
     * @param factory 启动时调用一次；借用线程安全API，不转移用户业务资源所有权
     * @param monitorPort 回环监控端口，0自动分配
     * @param token 32到128位URL-safe凭据；不记录或存储到文件
     * @throws RuntimeException 参数/绑定失败；已取得资源回滚
     */
    public NetworkPostgresqlMonitorMain(final Map<ServerType, Integer> ports, final PostgresqlDriverSettings settings,
            final Function<JsonDocumentApi, GreetingService> factory,
            final int monitorPort, final String token) {
        var selected = Map.copyOf(ports);
        if (!selected.keySet().equals(HandlerServer.SELECTED.keySet())
                || selected.values().stream().anyMatch(p -> p < 0 || p > 65535)
                || monitorPort < 0 || monitorPort > 65535 || token == null || !token.matches("[A-Za-z0-9_-]{32,128}")) {
            throw new IllegalArgumentException("invalid configuration");
        }
        Objects.requireNonNull(settings, "settings");
        Objects.requireNonNull(factory, "factory");
        configureHttp();
        resources = new MonitoringExecutors();
        MonitorService created = null;
        try {
            created = new MonitorService(new JvmMetricSampler(), Duration.ofMillis(@INTERVAL@),
                    resources.scheduler(), resources.httpExecutor(), monitorPort, token);
            created.start();
            server = new NetworkPostgresqlDataMain(selected, settings, factory);
            monitor = created;
        } catch (RuntimeException | Error failure) {
            if (created != null) {
                try { created.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            }
            try { resources.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }
    /** @param type 所选传输 @return 实际业务端口，未选为-1；关闭后不得用于发请求 */
    public int port(final ServerType type) { return server.port(type); }
    /** @return 实际回环监控端口；关闭后不得使用 */
    public int monitorPort() { return monitor.address().getPort(); }
    /** @return JVM样本新鲜；不表示数据库可用或业务准入状态 */
    public boolean ready() { return monitor.ready(); }

    /** 永久停止业务准入并有界排空，关闭池后再关监控与监控执行器；聚合失败、幂等且保留中断。 */
    @Override public synchronized void close() {
        if (closed) { return; }
        closed = true;
        Throwable failure = null;
        try { server.close(); } catch (RuntimeException | Error cause) { failure = cause; }
        try { monitor.close(); } catch (RuntimeException | Error cause) {
            if (failure == null) { failure = cause; } else { failure.addSuppressed(cause); }
        }
        try { resources.close(); } catch (RuntimeException | Error cause) {
            if (failure == null) { failure = cause; } else { failure.addSuppressed(cause); }
        }
        if (failure instanceof Error fatal) { throw fatal; }
        if (failure != null) { throw ZeroException.of(NetErrorCode.STOP_FAILED, "network monitor close failed", failure); }
    }
    /** @param args 唯一参数为监控端口；业务所选监听端口自动分配；回车/EOF或Ctrl+C关闭 */
    public static void main(final String[] args) {
        int result = execute(args, System.getenv("ZERO_MONITOR_BEARER_TOKEN"));
        if (result != 0) { System.exit(result); }
    }
    static int execute(final String[] args, final String token) {
        try {
            if (args.length != 1) { throw new IllegalArgumentException("monitor port required"); }
            try (var app = new NetworkPostgresqlMonitorMain(HandlerServer.SELECTED,
                    PostgresqlDriverSettings.fromSystemProperties(), api -> input -> NetworkPostgresqlDataMain.executeDocument(api, input),
                    Integer.parseInt(args[0]), token)) {
                var hook = new Thread(() -> {
                    try { app.close(); } catch (RuntimeException failure) { error(NetErrorCode.STOP_FAILED.code()); }
                }, "network-postgresql-monitor-shutdown");
                Runtime.getRuntime().addShutdownHook(hook);
                try {
                    System.out.println("MONITOR_LISTEN 127.0.0.1:" + app.monitorPort());
                    System.out.println("BUSINESS_READY tcp=" + app.port(ServerType.TCP) + " websocket=" + app.port(ServerType.WEBSOCKET));
                    System.out.flush();
                    System.in.read();
                } finally {
                    try { Runtime.getRuntime().removeShutdownHook(hook); }
                    catch (IllegalStateException stopping) { app.close(); }
                }
            }
            return 0;
        } catch (Exception failure) {
            error(failure instanceof ZeroException zero ? zero.code() : NetErrorCode.START_FAILED.code());
            return 1;
        }
    }
    private static void error(final String code) { System.err.println("NETWORK_POSTGRESQL_MONITOR_FAILED " + code); }
    private static void configureHttp() {
        System.setProperty("jdk.httpserver.maxConnections", "32");
        System.setProperty("sun.net.httpserver.maxReqHeaders", "32");
        System.setProperty("sun.net.httpserver.maxReqTime", "5");
        System.setProperty("sun.net.httpserver.maxRspTime", "5");
        System.setProperty("sun.net.httpserver.idleInterval", "5");
        System.setProperty("sun.net.httpserver.clockTick", "1000");
        System.setProperty("sun.net.httpserver.timerMillis", "1000");
    }
}
'''
        .replaceAll('@INTERVAL@', schema.sampleIntervalMillis.toString());
