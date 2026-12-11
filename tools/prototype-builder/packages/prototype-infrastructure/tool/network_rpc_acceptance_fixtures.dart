import 'network_rpc_acceptance_config.dart';

const networkRpcUserMain = 'example.networkrpcacceptance.UserApplication';

/// 四组合仅替换公开工厂调用；业务实现、命令协议和生命周期入口保持同一模板。
Map<String, String> networkRpcUserFiles(NetworkRpcAcceptanceProfile profile) {
  final configImport =
      profile.config ? 'import group.zn.zero.prototype.config.GameConfig;' : '';
  final root = profile.config ? 'Path.of(args[1]), ' : '';
  final monitor = profile.monitor
      ? ', Integer.parseInt(args[${profile.config ? 2 : 1}]), System.getenv("ZERO_MONITOR_BEARER_TOKEN")'
      : '';
  final configPrefix =
      profile.config ? '"tables=" + snapshot.tables().size() + ":"' : '""';
  final callerFactory = profile.config
      ? '(snapshot, borrowed) -> ControlledService.decorate(borrowed, "client:" + $configPrefix)'
      : 'borrowed -> ControlledService.decorate(borrowed, "client:")';
  final providerFactory = profile.config
      ? 'snapshot -> service.withPrefix("user:" + $configPrefix)'
      : 'service';
  final type = profile.mainClass.split('.').last;
  final caller = !profile.config && !profile.monitor
      ? 'new $type(settings, QueryHandlerServer.SELECTED, $callerFactory)'
      : '$type.caller(${root}settings, QueryHandlerServer.SELECTED, $callerFactory$monitor)';
  final provider = !profile.config && !profile.monitor
      ? 'new QueryRuntime(settings, service)'
      : '$type.provider(${root}settings, $providerFactory$monitor)';
  final source = _main
      .replaceAll('@CONFIG_IMPORT@', configImport)
      .replaceAll(
          '@QUERY_IMPORT@',
          !profile.config && !profile.monitor
              ? 'import group.zn.zero.rpc.query.QueryRuntime;'
              : '')
      .replaceAll('@MAIN_IMPORT@', 'import ${profile.mainClass};')
      .replaceAll('@ARG_COUNT@',
          '${1 + (profile.config ? 1 : 0) + (profile.monitor ? 1 : 0)}')
      .replaceAll('@CALLER@', caller)
      .replaceAll('@PROVIDER@', provider)
      .replaceAll(
          '@CONFIG_MARKER@',
          profile.config
              ? 'System.out.println("CONFIG_OK schemaSha256=" + GameConfig.schemaHash() + " rows=" + app.config().tables().stream().mapToInt(table -> table.rowCount()).sum());'
              : '')
      .replaceAll(
          '@MONITOR_MARKER@',
          profile.monitor
              ? 'System.out.println("MONITOR_LISTEN 127.0.0.1:" + app.monitorPort());'
              : '');
  return {
    'src/main/java/example/networkrpcacceptance/UserApplication.java': source,
    'src/main/java/example/networkrpcacceptance/ControlledService.java':
        _service,
    'src/test/java/example/networkrpcacceptance/ControlledServiceTest.java':
        _test,
  };
}

const _main = r'''package example.networkrpcacceptance;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ServerType;
import group.zn.zero.prototype.handler.QueryHandlerServer;
@QUERY_IMPORT@
import group.zn.zero.rpc.query.QuerySettings;
@MAIN_IMPORT@
@CONFIG_IMPORT@
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;

/** 用户自有组合根：只借用公开工厂，不管理线程或中间件客户端。 @author zn */
public final class UserApplication {
    private UserApplication() { }

    /** @param args 与生成入口相同的角色/CSV/监控参数；EOF有序关闭。 */
    public static void main(final String[] args) {
        try {
            if (args.length != @ARG_COUNT@ || !(args[0].equals("caller") || args[0].equals("provider"))) {
                throw new IllegalArgumentException("role and selected options required");
            }
            var settings = QuerySettings.load(Path.of(System.getenv("ZERO_RPC_CONFIG_FILE")), args[0]);
            var service = new ControlledService();
            if (args[0].equals("caller")) caller(args, settings);
            else provider(args, settings, service);
        } catch (Exception failure) {
            System.err.println("USER_NETWORK_RPC_FAILED " + (failure instanceof ZeroException zero ? zero.code() : "ZERO-RPC-INVALID-REQUEST"));
            System.exit(1);
        }
    }

    private static void caller(final String[] args, final QuerySettings settings) throws Exception {
        try (var app = @CALLER@;
                var input = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8))) {
            @CONFIG_MARKER@
            @MONITOR_MARKER@
            System.out.println("BUSINESS_READY tcp=" + app.port(ServerType.TCP) + " websocket=" + app.port(ServerType.WEBSOCKET));
            System.out.flush();
            String line;
            while ((line = input.readLine()) != null) {
                if (!line.matches("pending [1-9][0-9]{0,5}")) throw new IllegalArgumentException("pending sequence required");
                System.out.println("USER_PENDING " + line.substring(8) + " " + app.pending());
                System.out.flush();
            }
            System.out.println("USER_CLOSING caller");
            System.out.flush();
        }
        System.out.println("USER_CLOSED caller");
    }

    private static void provider(final String[] args, final QuerySettings settings, final ControlledService service) throws Exception {
        try (var app = @PROVIDER@;
                var input = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8))) {
            @CONFIG_MARKER@
            @MONITOR_MARKER@
            System.out.println("QUERY_REGISTERED");
            System.out.flush();
            String line;
            while ((line = input.readLine()) != null) {
                if (!line.matches("(status|complete) [1-9][0-9]{0,5}")) throw new IllegalArgumentException("stage command required");
                int sequence = Integer.parseInt(line.substring(line.indexOf(' ') + 1));
                if (line.startsWith("complete ")) service.complete(sequence);
                else System.out.println(service.status(sequence));
                System.out.flush();
            }
            System.out.println("USER_CLOSING provider");
            System.out.flush();
        }
        System.out.println("USER_CLOSED provider");
    }
}
''';

const _service = r'''package example.networkrpcacceptance;

import group.zn.zero.rpc.common.RpcResult;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.query.EchoRequest;
import group.zn.zero.rpc.query.EchoResponse;
import group.zn.zero.rpc.query.QueryService;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;

/** 用户只读业务；最多一个慢阶段，主入口显式完成，不创建线程或执行器。 @author zn */
public final class ControlledService implements QueryService {
    /** 唯一有界慢请求及其序号，handler与输入线程并发读取。 */
    private final AtomicReference<Pending> pending = new AtomicReference<>();
    /** 观察慢请求真实调用次数，以证明超时后没有隐式重试。 */
    private final AtomicInteger calls = new AtomicInteger();
    /** 启动工厂发布前设置，随后只读。 */
    private String prefix = "user:";

    /** @param value 启动工厂提供的配置派生前缀 @return 本业务；仅启动前调用。 */
    public ControlledService withPrefix(final String value) {
        prefix = Objects.requireNonNull(value, "prefix");
        return this;
    }

    /** 快速返回异步阶段；取消/超时不等于此处业务阶段已结束。 */
    @Override public CompletionStage<RpcResult<EchoResponse>> echo(final EchoRequest request) {
        if (request.text().equals("reject")) return CompletableFuture.completedFuture(
                RpcResult.failure(RpcErrorCode.INVOCATION_FAILED, "business rejected"));
        if (!request.text().matches("slow:[1-9][0-9]{0,5}")) {
            return CompletableFuture.completedFuture(RpcResult.success(new EchoResponse(prefix + request.text())));
        }
        calls.incrementAndGet();
        int sequence = Integer.parseInt(request.text().substring(5));
        var stage = new Pending(sequence, new CompletableFuture<>());
        if (!pending.compareAndSet(null, stage)) return CompletableFuture.completedFuture(
                RpcResult.failure(RpcErrorCode.INVOCATION_FAILED, "one pending stage budget"));
        System.out.println("USER_SLOW_STARTED " + sequence);
        System.out.flush();
        return stage.result();
    }

    /** @param sequence 本次请求序号 @return 不含payload/秘密的实际阶段和累计慢调用次数。 */
    public String status(final int sequence) {
        var stage = pending.get();
        return "USER_STAGE " + sequence + " pending=" + (stage != null && stage.sequence() == sequence && !stage.result().isDone())
                + " calls=" + calls.get();
    }

    /** @param sequence 必须精确匹配唯一慢请求；完成仅一次，不提供业务重试。 */
    public void complete(final int sequence) {
        var stage = pending.get();
        if (stage == null || stage.sequence() != sequence || !pending.compareAndSet(stage, null)) {
            throw new IllegalStateException("no matching pending stage");
        }
        stage.result().complete(RpcResult.success(new EchoResponse(prefix + "slow:" + sequence)));
        System.out.println("USER_SLOW_COMPLETED " + sequence + " calls=" + calls.get());
        System.out.flush();
    }

    /** @param borrowed 受管caller的借用服务 @param prefix 配置派生业务前缀 @return 无资源的异步装饰器。 */
    public static QueryService decorate(final QueryService borrowed, final String prefix) {
        Objects.requireNonNull(borrowed, "borrowed"); Objects.requireNonNull(prefix, "prefix");
        return request -> borrowed.echo(request).thenApply(result -> result.success()
                ? RpcResult.success(new EchoResponse(prefix + result.result().text())) : result);
    }

    /** 单个业务阶段和序号；有界且不持有客户端/线程。 */
    private record Pending(int sequence, CompletableFuture<RpcResult<EchoResponse>> result) { }
}
''';

const _test = r'''package example.networkrpcacceptance;

import group.zn.zero.rpc.query.EchoRequest;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 用户扩展规则回归，不替代真实跨进程RPC与关闭验收。 @author zn */
class ControlledServiceTest {
    /** provider替换、caller装饰、业务拒绝和配置派生前缀。 */
    @Test void providerAndCallerFactories() {
        var provider = new ControlledService().withPrefix("user:tables=2:");
        var caller = ControlledService.decorate(provider, "client:tables=2:");
        assertEquals("client:tables=2:user:tables=2:中文", caller.echo(new EchoRequest("中文"))
                .toCompletableFuture().join().orThrow().text());
        assertFalse(caller.echo(new EchoRequest("reject")).toCompletableFuture().join().success());
    }

    /** 一项在途预算、取消观察与精确完成；没有自动执行或重试。 */
    @Test void boundedPendingStage() {
        var provider = new ControlledService();
        var stage = provider.echo(new EchoRequest("slow:1")).toCompletableFuture();
        assertFalse(stage.isDone());
        assertEquals("USER_STAGE 1 pending=true calls=1", provider.status(1));
        assertFalse(provider.echo(new EchoRequest("slow:2")).toCompletableFuture().join().success());
        assertThrows(IllegalStateException.class, () -> provider.complete(2));
        provider.complete(1);
        assertTrue(stage.isDone());
        assertEquals("user:slow:1", stage.join().orThrow().text());
        assertEquals("USER_STAGE 1 pending=false calls=2", provider.status(1));
        assertThrows(IllegalStateException.class, () -> provider.complete(1));
    }
}
''';
