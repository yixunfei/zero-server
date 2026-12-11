/// 数据先创建，网络资源由既有HandlerServer独占；内存store无连接/线程/关闭资源。
const networkMemoryDataMainJava = r'''package group.zn.zero.prototype;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.data.json.BoundedDocumentMemoryStore;
import group.zn.zero.data.json.JsonDocumentApi;
import group.zn.zero.data.json.JsonDocumentRepository;
import group.zn.zero.net.ServerType;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.prototype.handler.GreetingService;
import group.zn.zero.prototype.handler.HandlerServer;
import java.util.Map;
import java.util.Objects;
import java.util.function.Function;

/** 本机业务与内存文档组合根；状态按实例隔离，构造/关闭串行。 @author zn */
public final class NetworkMemoryDataMain implements AutoCloseable {
    /** 独占网络IO与业务执行域；数据通过service闭包持有，无外部资源。 */
    private final HandlerServer server;

    /** 校验参数，创建唯一API和业务实现后监听；不拥有用户业务资源。
     * @param ports 与生成选择精确相同的TCP/WS端口；复制，不修改输入
     * @param factory 启动线程仅调用一次，借用线程安全API，返回非空线程安全业务
     * @throws RuntimeException 参数/工厂/绑定失败；已取得网络资源回滚
     */
    public NetworkMemoryDataMain(final Map<ServerType, Integer> ports,
            final Function<JsonDocumentApi, GreetingService> factory) {
        Objects.requireNonNull(factory, "factory");
        var selected = Map.copyOf(ports);
        if (!selected.keySet().equals(HandlerServer.SELECTED.keySet())
                || selected.values().stream().anyMatch(p -> p < 0 || p > 65535)) {
            throw new IllegalArgumentException("invalid ports");
        }
        var api = new JsonDocumentApi(Map.of("documents", new JsonDocumentRepository(
                "json-v1", "documents", new BoundedDocumentMemoryStore(1000, 2048))));
        var service = Objects.requireNonNull(factory.apply(api), "service");
        server = new HandlerServer(selected, service);
    }
    /** @param type 所选传输 @return 实际端口，未选为-1；关闭后不得请求 */
    public int port(final ServerType type) { return server.port(type); }
    /** 停止准入、有界排空并释放网络/业务域；幂等，失败传播且保留中断。
     * 内存数据无关闭操作，由GC回收；用户不得在关闭后继续使用借用API。
     */
    @Override public void close() { server.close(); }

    /** @param args 无参数；业务监听自动分配，回车/EOF或Ctrl+C关闭 */
    public static void main(final String[] args) {
        int result = execute(args);
        if (result != 0) { System.exit(result); }
    }
    static int execute(final String[] args) {
        try {
            if (args.length != 0) { throw new IllegalArgumentException("no arguments"); }
            try (var app = new NetworkMemoryDataMain(HandlerServer.SELECTED, api -> api::execute)) {
                var hook = new Thread(() -> {
                    try { app.close(); } catch (RuntimeException failure) { error(NetErrorCode.STOP_FAILED.code()); }
                }, "network-memory-data-shutdown");
                Runtime.getRuntime().addShutdownHook(hook);
                try {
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
    private static void error(final String code) { System.err.println("NETWORK_MEMORY_DATA_FAILED " + code); }
}
''';
