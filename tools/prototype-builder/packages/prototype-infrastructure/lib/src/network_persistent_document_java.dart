/// 持久文档组合根的共同生命周期与协议预算；只有 provider 创建/探测和资源类型不同。
/// 内部模板槽只供当前 PostgreSQL/Mongo 两个调用方，输出 Java 不依赖生成工具。
String persistentNetworkDocumentMainJava({
  required String imports,
  required String resourceField,
  required String acquireResource,
  required String initializeApi,
  required String constructorDocumentation,
  required String classDocumentation,
  required String settingsType,
  required String className,
  required String resource,
  required String settingsExpression,
  required String shutdownName,
  required String errorMarker,
  String preflight = '',
  String extraConstructors = '',
  String additionalParameters = '',
  String extraMethods = '',
  String closeDocumentation = '封准入、排空网络业务及关闭执行域后释放池；失败聚合，保留中断。',
}) {
  var source = _persistentNetworkDocumentTemplate;
  final substitutions = <String, String>{
    '@imports@': imports,
    '@resourceField@': resourceField,
    '@acquireResource@': acquireResource,
    '@initializeApi@': initializeApi,
    '@constructorDocumentation@': constructorDocumentation,
    '@classDocumentation@': classDocumentation,
    '@settingsType@': settingsType,
    '@className@': className,
    '@resource@': resource,
    '@settingsExpression@': settingsExpression,
    '@shutdownName@': shutdownName,
    '@errorMarker@': errorMarker,
    '@preflight@': preflight,
    '@extraConstructors@': extraConstructors,
    '@additionalParameters@': additionalParameters,
    '@extraMethods@': extraMethods,
    '@closeDocumentation@': closeDocumentation,
  };
  for (final entry in substitutions.entries) {
    source = source.replaceAll(entry.key, entry.value);
  }
  return source;
}

const _persistentNetworkDocumentTemplate = r'''package group.zn.zero.prototype;

@imports@@classDocumentation@
public final class @className@ implements AutoCloseable {
@resourceField@    /** 网络拥有受管执行域、监听和在途预算。 */
    private final HandlerServer server;
    /** 串行且幂等关闭。 */
    private boolean closed;

@extraConstructors@@constructorDocumentation@    public @className@(final Map<ServerType, Integer> ports,
            final @settingsType@ settings,@additionalParameters@ final Function<JsonDocumentApi, GreetingService> factory) {
        Objects.requireNonNull(settings, "settings");
        Objects.requireNonNull(factory, "factory");@preflight@
        var selected = Map.copyOf(ports);
        if (!selected.keySet().equals(HandlerServer.SELECTED.keySet())
                || selected.values().stream().anyMatch(p -> p < 0 || p > 65535)) {
            throw new IllegalArgumentException("invalid ports");
        }
@acquireResource@
        try {
@initializeApi@            var service = Objects.requireNonNull(factory.apply(api), "service");
            server = new HandlerServer(selected, service);
        } catch (RuntimeException | Error failure) {
            try { @resource@.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }
    /** 默认业务：请求2048 UTF8字节；响应4096字节；超大结果保守返回未知，不自动重试。
     * @param api 借用且线程安全的数据接口
     * @param input 网络已校验的严格UTF8文本
     * @return 非空有界响应；写可能提交，WRITE_UNKNOWN须查询原键
     */
    public static String executeDocument(final JsonDocumentApi api, final String input) {
        if (input.getBytes(StandardCharsets.UTF_8).length > 2048) return errorJson(DocumentErrorCode.INVALID_REQUEST);
        String response = api.execute(input);
        return response.getBytes(StandardCharsets.UTF_8).length <= 4096
                ? response : errorJson(DocumentErrorCode.WRITE_UNKNOWN);
    }
    private static String errorJson(final DocumentErrorCode code) {
        return "{\"ok\":false,\"errorCode\":\"" + code.code() + "\"}";
    }
    /** @param type 所选传输 @return 实际端口；未选为-1，关闭后不可请求 */
    public int port(final ServerType type) { return server.port(type); }
    /** @closeDocumentation@ */
    @Override public synchronized void close() {
        if (closed) return;
        closed = true;
        Throwable failure = null;
        try { server.close(); } catch (RuntimeException | Error unavailable) { failure = unavailable; }
        try { @resource@.close(); } catch (RuntimeException | Error unavailable) {
            if (failure == null) failure = unavailable;
            else if (failure != unavailable) failure.addSuppressed(unavailable);
        }
        if (failure instanceof Error error) throw error;
        if (failure != null) throw ZeroException.of(NetErrorCode.STOP_FAILED, "document server close failed", failure);
    }
    /** @param args 无参数；连接配置来自外部环境，回车/EOF或Ctrl+C关闭 */
    public static void main(final String[] args) {
        int result = execute(args);
        if (result != 0) System.exit(result);
    }
    static int execute(final String[] args) {
        try {
            if (args.length != 0) throw new IllegalArgumentException("no arguments");
            try (var app = new @className@(HandlerServer.SELECTED,
                    @settingsExpression@, api -> input -> executeDocument(api, input))) {
                var hook = new Thread(() -> {
                    try { app.close(); } catch (RuntimeException failure) { error(NetErrorCode.STOP_FAILED.code()); }
                }, "@shutdownName@");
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
@extraMethods@    private static void error(final String code) { System.err.println("@errorMarker@ " + code); }
}
''';
