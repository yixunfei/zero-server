package group.zn.zero.rpc.query;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.error.RpcErrorCode;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Base64;

/** 独立工程的 Java CLI 入口；秘密只从外部文件引用读取。 @author zn */
public final class QueryMain {
    private QueryMain() { }

    /**
     * 启动 provider 或 caller；配置路径来自 ZERO_RPC_CONFIG_FILE，输入文件不超过 4096 字节。
     * @param args provider 或 caller text-file；provider stdin EOF/任一行关闭。
     * @throws Exception 仅入口负责安全输出并以失败状态退出，不打印敏感异常栈。
     */
    public static void main(final String[] args) throws Exception {
        main(args, request -> java.util.concurrent.CompletableFuture.completedFuture(
                group.zn.zero.rpc.common.RpcResult.success(new EchoResponse(request.text()))));
    }

    /**
     * 使用替换业务运行现有 CLI；caller 不持有或调用此实现。
     * @param args provider 或 caller text-file。
     * @param service provider 的线程安全只读实现，不转移资源所有权。
     * @throws Exception 启动或运行失败由入口输出安全错误码并退出。
     */
    public static void main(final String[] args, final QueryService service) throws Exception {
        execute(args, service, QueryRuntimeOptions::defaults);
    }

    /**
     * 生成入口加载必需非秘密配置；非法或缺失资源仍按统一安全错误路径退出。
     * @param args 原provider/caller参数。
     * @param service 可替换业务实现。
     * @param runtimeResource classpath绝对资源名称，不包含凭据。
     * @throws Exception 入口失败按原安全错误码处理。
     */
    public static void main(final String[] args, final QueryService service, final String runtimeResource) throws Exception {
        execute(args, service, () -> QueryRuntimeOptions.loadResource(runtimeResource));
    }

    private static void execute(final String[] args, final QueryService service,
            final java.util.function.Supplier<QueryRuntimeOptions> options) throws Exception {
        try {
            run(args, service, options.get());
        } catch (Exception failure) {
            String code = failure instanceof ZeroException zero ? zero.errorCode().code() : RpcErrorCode.TRANSPORT_UNAVAILABLE.code();
            System.err.println("QUERY_FAILED " + code);
            System.exit(1);
        }
    }

    private static void run(final String[] args, final QueryService service, final QueryRuntimeOptions options) throws Exception {
        if (args.length < 1 || args.length > 2 || (!args[0].equals("provider") && !args[0].equals("caller"))
                || (args[0].equals("provider") ? args.length != 1 : args.length != 2)) throw QuerySettings.invalid();
        String file = System.getenv("ZERO_RPC_CONFIG_FILE");
        if (file == null) throw QuerySettings.invalid();
        String input = args[0].equals("caller") ? readInput(Path.of(args[1])) : null;
        try (QueryRuntime runtime = new QueryRuntime(QuerySettings.load(Path.of(file), args[0], options),
                args[0].equals("provider") ? java.util.Objects.requireNonNull(service, "service") : null)) {
            if (args[0].equals("provider")) {
                // 只表示注册完成；caller 的真实成功请求才是 broker/consumer 就绪证据。
                System.out.println("QUERY_REGISTERED");
                System.in.read();
            } else {
                var response = QueryAwait.response(runtime.echo(input), options);
                System.out.println("QUERY_OK " + Base64.getEncoder().encodeToString(QueryText.encode(response.text())));
            }
            System.out.println("QUERY_PENDING " + runtime.snapshot().pendingSize());
        }
        System.out.println("QUERY_CLOSED");
    }

    private static String readInput(final Path path) throws java.io.IOException {
        try (var input = Files.newInputStream(path)) {
            return QueryText.decode(input.readNBytes(QueryText.MAX_BYTES + 1));
        }
    }
}
