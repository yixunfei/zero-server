/// 最小无状态业务服务；用户实现通过组合根注入，不修改框架或受管文件。
const greetingServiceJava = r'''package group.zn.zero.prototype.handler;

/** 业务扩展入口；实现必须线程安全，运行在受管业务域，文本输出最多4096字节。 @author zn */
@FunctionalInterface
public interface GreetingService {
    /** @param name 严格UTF8输入，最多4096字节 @return 非空问候；异常关闭连接且不重试 */
    String greet(String name);
}
''';

const greetingProtocolJava = r'''package group.zn.zero.prototype.handler;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.protocol.ProtocolFrame;
import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;

/** 独立业务样例协议：910001/version1，8字节关联号加有界UTF8文本，无重试或幂等承诺。 @author zn */
public final class GreetingProtocol {
    /** 文本上限，输入和输出分别校验。 */
    public static final int TEXT_BYTES = 4096;
    /** 完整帧预算（TCP含四字节前缀），扩展头固定为空。 */
    public static final int FRAME_BYTES = 8192;
    private GreetingProtocol() { }
    /** 不可变业务输入。 @param requestId 关联号 @param text 输入/输出文本 */
    public record Message(long requestId, String text) { }
    /** @param frame 有界网络帧 @return 不可变输入；无状态变更 @throws ZeroException 非法头/UTF8/长度 */
    public static Message decode(final ProtocolFrame frame) {
        if (frame.protocolId() != 910001 || frame.protocolVersion() != 1 || frame.flags() != 0
                || frame.extensionLength() != 0 || frame.payloadLength() < Long.BYTES
                || frame.payloadLength() > TEXT_BYTES + Long.BYTES) throw ZeroException.of(NetErrorCode.INVALID_MESSAGE);
        var bytes = ByteBuffer.wrap(frame.payload());
        long id = bytes.getLong();
        try {
            String text = StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
                    .onUnmappableCharacter(CodingErrorAction.REPORT).decode(bytes).toString();
            return new Message(id, text);
        } catch (CharacterCodingException failure) {
            throw ZeroException.of(NetErrorCode.INVALID_MESSAGE, "invalid UTF8 business payload", failure);
        }
    }
    /** @param id 关联号 @param text 非空合法Unicode文本 @return 新不可变帧 @throws ZeroException 输出超预算/非法 */
    public static ProtocolFrame encode(final long id, final String text) {
        if (text == null || text.length() > TEXT_BYTES) throw ZeroException.of(NetErrorCode.INVALID_MESSAGE);
        try {
            var encoded = StandardCharsets.UTF_8.newEncoder().encode(java.nio.CharBuffer.wrap(text));
            if (encoded.remaining() > TEXT_BYTES) throw ZeroException.of(NetErrorCode.INVALID_MESSAGE);
            var bytes = ByteBuffer.allocate(Long.BYTES + encoded.remaining()).putLong(id).put(encoded).array();
            return new ProtocolFrame(910001, 1, 0, new byte[0], bytes);
        } catch (CharacterCodingException failure) {
            throw ZeroException.of(NetErrorCode.INVALID_MESSAGE, "invalid Unicode business response", failure);
        }
    }
}
''';

const greetingHandlerJava = r'''package group.zn.zero.prototype.handler;

import group.zn.zero.net.IConnection;
import group.zn.zero.net.ServerFrameHandler;
import group.zn.zero.protocol.ProtocolFrame;
import java.util.List;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;

/** 业务接线不持有线程池、网络监听或全局状态；可并发使用。 @author zn */
public final class GreetingHandler implements ServerFrameHandler {
    /** 由用户注入的业务实现。 */
    private final GreetingService service;
    /** @param service 线程安全业务；生命周期归调用者 */
    public GreetingHandler(final GreetingService service) { this.service = Objects.requireNonNull(service, "service"); }
    /** @param connection 借用连接 @param frame 业务请求 @return 不可变有序响应，关联号保持；异常由网络关闭连接 */
    @Override public CompletionStage<List<ProtocolFrame>> handle(final IConnection connection, final ProtocolFrame frame) {
        var request = GreetingProtocol.decode(frame);
        return CompletableFuture.completedFuture(List.of(GreetingProtocol.encode(request.requestId(), service.greet(request.text()))));
    }
}
''';

/// 仅生成已选择的 TCP/WS 入口，诊断协议与主入口保持独立。
String handlerServerJava(List<String> transports) =>
    _handlerServerJava.replaceAll(
        '@SELECTED@',
        transports
            .where((t) => t == 'tcp' || t == 'websocket')
            .map((t) => 'ServerType.${t.toUpperCase()}, 0')
            .join(', '));
const _handlerServerJava = r'''package group.zn.zero.prototype.handler;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.BoundedFrameHandler;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.IServer;
import group.zn.zero.net.NetworkTuning;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.ServerType;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.net.netty.NettyIoResources;
import group.zn.zero.net.netty.NettyTcpServer;
import group.zn.zero.net.netty.NettyWebSocketServer;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.util.EnumMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

/** 样例组合根；串行生命周期，共享IO与64个业务在途预算，失败反向清理。 @author zn */
public final class HandlerServer implements AutoCloseable {
    /** 生成器明确选择；未选传输不取得监听。 */
    public static final Map<ServerType, Integer> SELECTED = Map.of(@SELECTED@);
    /** 每个已选择监听，只拥有channel。 */
    private final Map<ServerType, IServer> listeners = new EnumMap<>(ServerType.class);
    /** 唯一自有业务执行域，首次任务时才创建虚拟线程。 */
    private final ZeroRuntimeExecutors runtime;
    /** 整个异步业务的共享预算。 */
    private final BoundedFrameHandler handler;
    /** 唯一IO owner，构造失败时可空。 */
    private NettyIoResources io;
    /** 生命周期停止标记。 */
    private boolean closed;

    /** @param ports 与SELECTED键集合精确相同的端口映射，不修改输入
     * @param service 用户业务实现；须线程安全，不转移生命周期
     * @throws RuntimeException 参数非法/启动失败，已取得资源回滚 */
    public HandlerServer(final Map<ServerType, Integer> ports, final GreetingService service) {
        var selected = Map.copyOf(ports);
        if (!selected.keySet().equals(SELECTED.keySet()) || selected.values().stream().anyMatch(p -> p < 0 || p > 65535)) {
            throw new IllegalArgumentException("ports must match selected TCP/WS transports");
        }
        Objects.requireNonNull(service, "service");
        runtime = ZeroRuntimeExecutors.remoteIo("business-handler");
        handler = new BoundedFrameHandler(new GreetingHandler(service), runtime.remoteIoExecutor(), 64);
        try {
            io = NettyIoResources.open(options(ServerType.TCP, 0));
            for (var type : List.of(ServerType.TCP, ServerType.WEBSOCKET)) {
                if (!selected.containsKey(type)) continue;
                var codec = new ZeroBinaryFrameCodec(0, GreetingProtocol.TEXT_BYTES + Long.BYTES);
                IServer server = type == ServerType.TCP
                        ? new NettyTcpServer(options(type, selected.get(type)), codec, handler,
                                new ConnectionListener() { }, Runnable::run, null, null, io)
                        : new NettyWebSocketServer(options(type, selected.get(type)), "/business", codec, handler,
                                new ConnectionListener() { }, Runnable::run, io);
                listeners.put(type, server);
                server.start();
            }
        } catch (RuntimeException | Error failure) {
            try { close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    private static ServerOptions options(final ServerType type, final int port) {
        var base = type == ServerType.TCP ? ServerOptions.tcp("127.0.0.1", port) : ServerOptions.websocket("127.0.0.1", port);
        return base.withIoThreads(1, 2).withMaxFrameLength(GreetingProtocol.FRAME_BYTES)
                .withTuning(NetworkTuning.defaults().withTcpFrameOrderPreserved(true)
                        .withInboundLimits(16, GreetingProtocol.FRAME_BYTES));
    }
    /** @param type 传输 @return 实际端口，未选为-1；启动后可并发查询 */
    public int port(final ServerType type) {
        var server = listeners.get(type);
        if (server instanceof NettyTcpServer tcp) return tcp.boundPort();
        if (server instanceof NettyWebSocketServer ws) return ws.boundPort();
        return -1;
    }
    /** 先封准入并最多等3秒业务完成，再反向关监听、IO、执行域；失败聚合，幂等，串行调用。 */
    @Override public synchronized void close() {
        if (closed) return;
        closed = true;
        handler.close();
        Throwable failure = null;
        try { handler.drained().toCompletableFuture().get(3, TimeUnit.SECONDS); }
        catch (InterruptedException interrupted) { Thread.currentThread().interrupt(); failure = interrupted; }
        catch (ExecutionException | TimeoutException unavailable) { failure = unavailable; }
        for (var type : List.of(ServerType.WEBSOCKET, ServerType.TCP)) {
            var server = listeners.get(type);
            if (server != null) failure = cleanup(server::stop, failure);
        }
        if (io != null) failure = cleanup(io::close, failure);
        failure = cleanup(runtime::close, failure);
        if (failure instanceof Error error) throw error;
        if (failure != null) throw ZeroException.of(NetErrorCode.STOP_FAILED, "business server close failed", failure);
    }
    private static Throwable cleanup(final Runnable action, final Throwable previous) {
        try { action.run(); return previous; }
        catch (RuntimeException | Error failure) {
            if (previous == null) return failure;
            if (previous != failure) previous.addSuppressed(failure);
            return previous;
        }
    }
    /** 启动本机示例，按Enter/EOF正常退出；自有资源按所有出口释放。 @param args 无参数 */
    public static void main(final String[] args) throws Exception {
        if (args.length != 0) throw new IllegalArgumentException("no arguments");
        try (var app = new HandlerServer(SELECTED, name -> "Hello, " + name)) {
            var shutdown = new Thread(app::close, "business-shutdown");
            Runtime.getRuntime().addShutdownHook(shutdown);
            try {
                System.out.println("BUSINESS_READY tcp=" + app.port(ServerType.TCP) + " websocket=" + app.port(ServerType.WEBSOCKET));
                System.out.flush();
                System.in.read();
            } finally { Runtime.getRuntime().removeShutdownHook(shutdown); }
        }
    }
}
''';
