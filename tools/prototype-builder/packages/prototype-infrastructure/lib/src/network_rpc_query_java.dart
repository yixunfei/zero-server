import 'network_handler_java.dart';

/// 同一网络owner模板生成异步查询专用类型；旧业务接口及输出不变。
String queryHandlerServerJava(List<String> transports) => handlerServerJava(
        transports)
    .replaceAll('HandlerServer', 'QueryHandlerServer')
    .replaceAll('GreetingService', 'QueryService')
    .replaceAll('GreetingHandler', 'NetworkQueryHandler')
    .replaceFirst('import group.zn.zero.core.error.ZeroException;',
        'import group.zn.zero.rpc.query.QueryService;\nimport group.zn.zero.core.error.ZeroException;')
    .replaceAll('name -> "Hello, " + name',
        'request -> java.util.concurrent.CompletableFuture.completedFuture(group.zn.zero.rpc.common.RpcResult.success(new group.zn.zero.rpc.query.EchoResponse(request.text())))');

/// 仅将异步结果映射为有界响应；不等待future、不创建线程、不输出远端异常正文。
const networkQueryHandlerJava = r'''package group.zn.zero.prototype.handler;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.IConnection;
import group.zn.zero.net.ServerFrameHandler;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.rpc.common.RpcResult;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.query.EchoRequest;
import group.zn.zero.rpc.query.EchoResponse;
import group.zn.zero.rpc.query.QueryService;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;

/** 网络关联保持到RPC阶段完成；线程安全，不持有资源或执行器。 @author zn */
public final class NetworkQueryHandler implements ServerFrameHandler {
    /** 借用只读异步接口；生命周期归组合根。 */
    private final QueryService service;
    /** @param service 快速返回非空阶段的线程安全查询实现，不转移所有权 */
    public NetworkQueryHandler(final QueryService service) { this.service = Objects.requireNonNull(service, "service"); }
    /** @param connection 借用连接 @param frame 既有有界文本帧
     * @return 独立阶段及不可变响应列表；取消观察不取消远端执行，关联号保持
     * @throws RuntimeException 网络头/UTF8无效；业务/RPC错误只返回允许的稳定错误码
     */
    @Override public CompletionStage<List<ProtocolFrame>> handle(final IConnection connection, final ProtocolFrame frame) {
        var request = GreetingProtocol.decode(frame);
        final CompletionStage<RpcResult<EchoResponse>> stage;
        try { stage = Objects.requireNonNull(service.echo(new EchoRequest(request.text())), "queryStage"); }
        catch (RuntimeException failure) { return CompletableFuture.completedFuture(reply(request.requestId(), error(failure))); }
        return stage.handle((result, failure) -> reply(request.requestId(), failure == null ? format(result) : error(failure)));
    }
    private static List<ProtocolFrame> reply(final long id, final String text) {
        return List.of(GreetingProtocol.encode(id, text));
    }
    private static String format(final RpcResult<EchoResponse> result) {
        if (result == null) return failed(RpcErrorCode.HANDLER_FAILED.code());
        if (!result.success()) return failed(result.errorCode().code());
        if (result.result() == null) return failed(RpcErrorCode.HANDLER_FAILED.code());
        String text = result.result().text();
        if (text.getBytes(StandardCharsets.UTF_8).length > GreetingProtocol.TEXT_BYTES - 3) {
            return failed(RpcErrorCode.CODEC_FAILED.code());
        }
        return "OK\n" + text;
    }
    private static String error(final Throwable failure) {
        Throwable cause = failure;
        while (cause instanceof CompletionException && cause.getCause() != null && cause.getCause() != cause) cause = cause.getCause();
        return failed(cause instanceof ZeroException zero ? zero.code() : RpcErrorCode.HANDLER_FAILED.code());
    }
    private static String failed(final String code) {
        // 未知/用户自定义错误不能把远端正文或任意字符串带到网络。
        for (var known : RpcErrorCode.values()) {
            if (known.code().equals(code)) return "ERROR\n" + code;
        }
        return "ERROR\n" + RpcErrorCode.HANDLER_FAILED.code();
    }
}
''';

/// caller仅创建一个RPC和一个网络owner；provider路径只使用既有QueryRuntime。
const networkRpcQueryMainJava = r'''package group.zn.zero.prototype;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ServerType;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.prototype.handler.QueryHandlerServer;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.query.QueryRuntime;
import group.zn.zero.rpc.query.QueryService;
import group.zn.zero.rpc.query.QuerySettings;
import java.nio.file.Path;
import java.util.Map;
import java.util.Objects;
import java.util.function.Function;

/** 网络到认证只读RPC的组合根；串行生命周期，查询/端口可并发。 @author zn */
public final class NetworkRpcQueryMain implements AutoCloseable {
    /** 唯一caller及其认证、pending和传输资源。 */
    private final QueryRuntime rpc;
    /** 唯一网络IO和异步在途owner。 */
    private final QueryHandlerServer server;
    /** 网络仅关闭一次；RPC允许补做晚完成清理，首次失败永久保留。 */
    private final group.zn.zero.runtime.bootstrap.CloseSequence closing;
    /** 先校验所有参数，再创建RPC/业务工厂并监听；失败反向释放。
     * @param settings 已校验且role=caller的外部安全快照
     * @param ports 与所选TCP/WS精确相同的映射，复制且不修改输入
     * @param factory 启动线程调用一次，借用QueryService并返回线程安全只读异步实现；不转移自有资源
     * @throws RuntimeException 角色/参数/连接/工厂/绑定失败，已取得资源回滚
     */
    public NetworkRpcQueryMain(final QuerySettings settings, final Map<ServerType, Integer> ports,
            final Function<QueryService, QueryService> factory) {
        Objects.requireNonNull(settings, "settings"); Objects.requireNonNull(factory, "factory");
        var selected = Map.copyOf(ports);
        if (!settings.role().equals("caller") || !selected.keySet().equals(QueryHandlerServer.SELECTED.keySet())
                || selected.values().stream().anyMatch(p -> p < 0 || p > 65535)) {
            throw new IllegalArgumentException("invalid caller options");
        }
        rpc = new QueryRuntime(settings);
        try {
            QueryService borrowed = request -> rpc.echo(request.text());
            server = new QueryHandlerServer(selected, Objects.requireNonNull(factory.apply(borrowed), "queryService"));
        } catch (RuntimeException | Error failure) {
            try { rpc.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
        closing = new group.zn.zero.runtime.bootstrap.CloseSequence(
                group.zn.zero.runtime.bootstrap.CloseSequence.once(server),
                group.zn.zero.runtime.bootstrap.CloseSequence.repeatable(rpc));
    }
    /** @param type 所选传输 @return 实际端口，未选为-1；关闭后不可使用 */
    public int port(final ServerType type) { return server.port(type); }
    /** @return 本地RPC pending快照，不包含秘密；不证明远端业务完成 */
    public int pending() { return rpc.snapshot().pendingSize(); }
    /** 停业务准入并最多排空3秒，关网络/IO/业务域，再关RPC；幂等，聚合失败并保留中断。 */
    @Override public void close() {
        try { closing.close(); }
        catch (RuntimeException failure) {
            throw ZeroException.of(NetErrorCode.STOP_FAILED, "network query close failed", failure);
        }
    }
    /** @param args 唯一参数caller/provider；外部文件来自ZERO_RPC_CONFIG_FILE，回车/EOF关闭 */
    public static void main(final String[] args) {
        int result = execute(args, System.getenv("ZERO_RPC_CONFIG_FILE"), new EchoQueryService(), Function.identity());
        if (result != 0) System.exit(result);
    }
    static int execute(final String[] args, final String file, final QueryService provider,
            final Function<QueryService, QueryService> factory) {
        try {
            if (args.length != 1 || !(args[0].equals("caller") || args[0].equals("provider")) || file == null) {
                throw new IllegalArgumentException("role and external config required");
            }
            var settings = QuerySettings.load(Path.of(file), args[0],
                    group.zn.zero.rpc.query.QueryRuntimeOptions.loadResource("/rpc-runtime.properties"));
            try (AutoCloseable app = args[0].equals("provider")
                    ? new QueryRuntime(settings, Objects.requireNonNull(provider, "provider"))
                    : new NetworkRpcQueryMain(settings, QueryHandlerServer.SELECTED, factory)) {
                var hook = new Thread(() -> {
                    try { app.close(); } catch (Exception failure) { error(NetErrorCode.STOP_FAILED.code()); }
                }, "network-rpc-query-shutdown");
                Runtime.getRuntime().addShutdownHook(hook);
                try {
                    if (app instanceof NetworkRpcQueryMain caller) {
                        System.out.println("BUSINESS_READY tcp=" + caller.port(ServerType.TCP) + " websocket=" + caller.port(ServerType.WEBSOCKET));
                    } else System.out.println("QUERY_REGISTERED");
                    System.out.flush(); System.in.read();
                } finally {
                    try { Runtime.getRuntime().removeShutdownHook(hook); }
                    catch (IllegalStateException stopping) { app.close(); }
                }
            }
            return 0;
        } catch (Exception failure) {
            error(failure instanceof ZeroException zero ? zero.code() : RpcErrorCode.TRANSPORT_UNAVAILABLE.code());
            return 1;
        }
    }
    private static void error(final String code) { System.err.println("NETWORK_RPC_QUERY_FAILED " + code); }
}
''';
