/// 用户自有只读实现和验收入口。它们不在生成器ownership中，不创建线程。
const rpcAcceptanceProvider = r'''package example.rpcacceptance;
import group.zn.zero.rpc.query.EchoRequest;
import group.zn.zero.rpc.query.EchoResponse;
import group.zn.zero.rpc.query.QueryService;
import group.zn.zero.rpc.query.QueryRuntime;
import group.zn.zero.rpc.query.QuerySettings;
import group.zn.zero.rpc.common.RpcResult;
import group.zn.zero.rpc.error.RpcErrorCode;
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.atomic.AtomicReference;
/** 用户自有业务；慢请求由主入口显式完成，资源由runtime拥有。 @author zn */
public final class CustomProvider implements QueryService {
    /** 尚未完成的只读请求；handler和主入口并发访问。 */
    private final AtomicReference<CompletableFuture<RpcResult<EchoResponse>>> pending = new AtomicReference<>();
    /** 线程安全、快速返回；不创建执行器，不取消远端真实工作。 */
    @Override public CompletionStage<RpcResult<EchoResponse>> echo(final EchoRequest request) {
        if (request.text().equals("reject")) return CompletableFuture.completedFuture(
                RpcResult.failure(RpcErrorCode.INVOCATION_FAILED, "business rejected"));
        if (request.text().equals("slow")) {
            var result = new CompletableFuture<RpcResult<EchoResponse>>();
            if (!pending.compareAndSet(null, result)) return CompletableFuture.completedFuture(
                    RpcResult.failure(RpcErrorCode.INVOCATION_FAILED, "one pending stage budget"));
            System.out.println("USER_SLOW_STARTED");
            return result;
        }
        return CompletableFuture.completedFuture(RpcResult.success(new EchoResponse("user:" + request.text())));
    }
    /** @param args 无参数。 @throws Exception 启动/运行/关闭失败。 */
    public static void main(final String[] args) throws Exception {
        var service = new CustomProvider();
        var settings = QuerySettings.load(Path.of(System.getenv("ZERO_RPC_CONFIG_FILE")), "provider");
        try (var runtime = new QueryRuntime(settings, service);
                var input = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8))) {
            System.out.println("USER_PROVIDER_READY");
            String line;
            while ((line = input.readLine()) != null) {
                if (line.equals("complete")) {
                    System.out.println("USER_INFLIGHT " + runtime.inFlight());
                    var result = service.pending.getAndSet(null);
                    if (result == null) throw new IllegalStateException("no pending stage");
                    result.complete(RpcResult.success(new EchoResponse("user:slow")));
                    System.out.println("USER_SLOW_COMPLETED");
                }
            }
        }
        System.out.println("USER_PROVIDER_CLOSED");
    }
}
''';

/// 长期caller以stdin收到的每一行发起独立新查询，不提供业务重试。
const rpcAcceptanceCaller = r'''package example.rpcacceptance;
import group.zn.zero.rpc.query.QueryRuntime;
import group.zn.zero.rpc.query.QuerySettings;
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.util.Base64;
import java.util.concurrent.TimeUnit;
/** 用户自有长期调用入口，不管理broker或线程。 @author zn */
public final class InteractiveCaller {
    private InteractiveCaller() { }
    /** @param args 无参数。 @throws Exception 明确传播运行或关闭失败。 */
    public static void main(final String[] args) throws Exception {
        var settings = QuerySettings.load(Path.of(System.getenv("ZERO_RPC_CONFIG_FILE")), "caller");
        try (var runtime = new QueryRuntime(settings);
                var input = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8))) {
            System.out.println("USER_CALLER_READY");
            String line;
            int sequence = 0;
            while ((line = input.readLine()) != null) {
                sequence++;
                var result = runtime.echo(line).toCompletableFuture().get(5, TimeUnit.SECONDS);
                if (result.success()) System.out.println("USER_OK " + sequence + " " + Base64.getEncoder().encodeToString(
                        result.result().text().getBytes(StandardCharsets.UTF_8)));
                else System.out.println("USER_FAILED " + sequence + " " + result.errorCode().code());
                System.out.println("USER_PENDING " + sequence + " " + runtime.snapshot().pendingSize());
            }
        }
        System.out.println("USER_CALLER_CLOSED");
    }
}
''';

/// 新增业务规则测试，不替代实际Kafka查询。
const rpcAcceptanceTest = r'''package example.rpcacceptance;
import group.zn.zero.rpc.query.EchoRequest;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
/** 用户业务规则单元回归。 @author zn */
class CustomProviderTest {
    /** 不需要broker的正常/拒绝路径。 */
    @Test void businessRules() {
        var service = new CustomProvider();
        assertEquals("user:中文", service.echo(new EchoRequest("中文")).toCompletableFuture().join().orThrow().text());
        assertFalse(service.echo(new EchoRequest("reject")).toCompletableFuture().join().success());
    }
}
''';

Map<String, String> rpcAcceptanceFiles(String role, {bool monitor = false}) {
  final provider = monitor
      ? _withMonitor(rpcAcceptanceProvider, provider: true)
      : rpcAcceptanceProvider;
  final caller = monitor
      ? _withMonitor(rpcAcceptanceCaller, provider: false)
      : rpcAcceptanceCaller;
  return role == 'provider'
      ? {
          'src/main/java/example/rpcacceptance/CustomProvider.java': provider,
          'src/test/java/example/rpcacceptance/CustomProviderTest.java':
              rpcAcceptanceTest
        }
      : {'src/main/java/example/rpcacceptance/InteractiveCaller.java': caller};
}

/// 实际变化点只有资源owner；业务服务/命令协议继续复用，借用app.rpc()不另建客户端。
String _withMonitor(String source, {required bool provider}) {
  final constructor = provider
      ? 'new QueryRuntime(settings, service)'
      : 'new QueryRuntime(settings)';
  final ready = provider ? 'USER_PROVIDER_READY' : 'USER_CALLER_READY';
  return source
      .replaceFirst('import group.zn.zero.rpc.query.QueryRuntime;',
          'import group.zn.zero.prototype.RpcMonitorMain;')
      .replaceFirst('try (var runtime = $constructor;',
          'try (var app = new RpcMonitorMain(settings, ${provider ? 'service' : 'null'}, 0, System.getenv("ZERO_MONITOR_BEARER_TOKEN"));')
      .replaceFirst('System.out.println("$ready");',
          'var runtime = app.rpc();\n            System.out.println("MONITOR_LISTEN 127.0.0.1:" + app.port());\n            System.out.println("$ready");');
}
