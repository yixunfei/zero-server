import 'package:prototype_application/prototype_application.dart';

/// 业务代码借用provider中立的异步门面，不创建/关闭线程池或中间件client。
String accountBorrowedGameServices({bool wallet = false}) =>
    '''  /** 借用运行中的档案业务门面；异步IO由组合根持有，调用者不得关闭资源。 */
  public synchronized group.zn.zero.game.persistence.PersistentProfiles profiles() {
    requireRunning(); return persistence.profiles();
  }
  /** 借用持久结算业务门面；不包含历史房间恢复，关闭后不能再次取得。 */
  public synchronized group.zn.zero.game.persistence.PersistentSettlements settlements() {
    requireRunning(); return persistence.settlements();
  }
${wallet ? '''  /** 仅钱包方案提供；可信服务端业务借用，不能把客户端输入当作授予权限。 */
  public synchronized group.zn.zero.game.persistence.PersistentWallet wallet() {
    requireRunning(); return persistence.wallet();
  }
''' : ''}  private void requireRunning() {
    if (!started || closed || persistence == null) throw new IllegalStateException("game services unavailable");
  }

''';

/// 七种账号/钱包方案只替换启动参数和ready内容，复用同一CLI资源owner。
String withAccountProcessMain(String source,
    {required bool login,
    bool monitoring = false,
    bool structuredStartupFailure = false}) {
  final main = RegExp(
      r'  public static void main\(String\[\] args\) throws Exception \{[\s\S]*?\n  \}\n');
  if (main.allMatches(source).length != 1) {
    throw const ProjectGenerationException('账号进程main模板锚点不唯一。');
  }
  final type = login ? 'LoginServer' : 'PrototypeServer';
  final marker = login ? 'LOGIN_SERVER' : 'GAME_SERVER';
  final defaults = login
      ? '18081'
      : '18080${monitoring ? ', args.length < 2 ? monitorPortFromEnvironment() : 0' : ''}';
  final start = monitoring && !login
      ? 'server.start(ports[0], ports[1])'
      : 'server.start(ports[0])';
  final extra =
      monitoring && !login ? ' + " monitor=" + server.monitorPort()' : '';
  final failure = structuredStartupFailure
      ? ',\n        failure -> failure instanceof StartupFailure startup\n'
          '            ? startup.stream() + " " + startup.code() : "GAME_SERVER_ERROR START_FAILED"'
      : '';
  return source.replaceFirst(main, '''  public static void main(String[] args) {
    int result = AccountServerProcess.run(args, () -> new int[] {$defaults}, $type::new,
        (server, ports) -> $start,
        server -> "${marker}_READY port=" + server.port()$extra, "$marker"$failure);
    if (result != 0) System.exit(result);
  }
''');
}

const accountServerProcessJava = r'''package group.zn.zero.prototype;

import java.util.function.Function;
import java.util.function.Supplier;

/** 仅组合根使用的本机CLI生命周期，不持有业务线程池或中间件配置。 @author zn */
final class AccountServerProcess {
  private AccountServerProcess() { }

  /** 成功返回后业务入口已监听；异常交由同一owner回滚。 */
  @FunctionalInterface
  interface Starter<T> { void start(T server, int[] ports) throws Exception; }

  /** 参数先校验再创建资源，Enter/EOF关闭；hook仅为外部终止兜底。
   * @param args 只有端口参数，不接受其他开关。
   * @param defaults 本方案默认端口；参数覆盖时不读取被覆盖的环境默认值。
   * @param factory 创建唯一组合根。
   * @param starter 启动组合根。
   * @param ready 成功启动后的非敏感标记。
   * @param marker 稳定进程名，不来自用户输入。
   * @return 全部关闭成功为0，其余为1；不输出异常原文。
   */
  static <T extends AutoCloseable> int run(String[] args, Supplier<int[]> defaults,
      Supplier<T> factory, Starter<T> starter, Function<T, String> ready, String marker) {
    return run(args, defaults, factory, starter, ready, marker,
        failure -> marker + "_ERROR START_OR_CLOSE_FAILED");
  }

  /** 同一生命周期，允许精确组合保留既有非敏感启动错误码。 */
  static <T extends AutoCloseable> int run(String[] args, Supplier<int[]> defaults,
      Supplier<T> factory, Starter<T> starter, Function<T, String> ready, String marker,
      Function<Exception, String> failureLine) {
    final int[] ports;
    try { ports = parsePorts(args, defaults.get()); }
    catch (IllegalArgumentException invalid) {
      System.err.println(marker + "_ERROR INVALID_ARGUMENTS");
      return 1;
    }
    try (T server = factory.get()) {
      Thread hook = new Thread(() -> {
        try { server.close(); }
        catch (Exception | Error failure) { System.err.println(marker + "_ERROR CLOSE_FAILED"); }
      }, marker.toLowerCase(java.util.Locale.ROOT) + "-shutdown");
      Runtime.getRuntime().addShutdownHook(hook);
      try {
        starter.start(server, ports);
        System.out.println(ready.apply(server));
        System.out.flush();
        System.in.read();
      } finally {
        try { Runtime.getRuntime().removeShutdownHook(hook); }
        catch (IllegalStateException stopping) { server.close(); }
      }
    } catch (Exception failure) {
      if (failure instanceof InterruptedException) Thread.currentThread().interrupt();
      System.err.println(failureLine.apply(failure));
      return 1;
    }
    System.out.println(marker + "_CLOSED");
    return 0;
  }

  private static int[] parsePorts(String[] args, int[] defaults) {
    if (args.length > defaults.length) throw new IllegalArgumentException("ports only");
    int[] ports = defaults.clone();
    for (int i = 0; i < args.length; i++) {
      if (!args[i].matches("[0-9]{1,5}")) throw new IllegalArgumentException("invalid port");
      ports[i] = Integer.parseInt(args[i]);
      if (ports[i] > 65535) throw new IllegalArgumentException("invalid port");
    }
    return ports;
  }
}
''';

const accountLifecycleContractJava = r'''package group.zn.zero.prototype;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.PrintStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 无外部服务的真实endpoint/CLI资源关闭契约。 @author zn */
class AccountLifecycleContractTest {
  @Test void invalidArgumentsNeverCreateResources() throws Exception {
    var calls = new AtomicInteger();
    for (var args : new String[][] {{"-1"}, {"65536"}, {"not-port"}, {"1", "2"}}) {
      var result = invoke(args, calls, false, false);
      assertEquals(1, result.code());
      assertTrue(result.error().contains("INVALID_ARGUMENTS"));
      assertFalse(result.output().contains("READY"));
    }
    assertEquals(0, calls.get());
  }
  @Test void eofClosesExactlyOnceAndReportsActualPort() throws Exception {
    var calls = new AtomicInteger();
    var result = invoke(new String[] {"0"}, calls, false, false);
    assertEquals(0, result.code()); assertEquals(1, calls.get());
    assertTrue(result.output().contains("TEST_READY port=" + result.port()));
    assertTrue(result.output().contains("TEST_CLOSED"));
    assertEquals("", result.error());
    try (var released = new ServerSocket(result.port(), 1, InetAddress.getLoopbackAddress())) {
      assertTrue(released.isBound());
    }
  }
  @Test void startupFailureRollsBackAndDoesNotLeakExceptionText() throws Exception {
    var calls = new AtomicInteger();
    var result = invoke(new String[0], calls, true, false);
    assertEquals(1, result.code()); assertEquals(1, calls.get());
    assertFalse(result.output().contains("READY"));
    assertFalse(result.output().contains("private-failure"));
    assertFalse(result.error().contains("private-failure"));
    assertTrue(result.error().contains("START_OR_CLOSE_FAILED"));
  }
  @Test void closeFailureCannotReportSuccessfulClosed() throws Exception {
    var result = invoke(new String[] {"0"}, new AtomicInteger(), false, true);
    assertEquals(1, result.code());
    assertFalse(result.output().contains("TEST_CLOSED"));
    assertTrue(result.error().contains("START_OR_CLOSE_FAILED"));
  }
  @Test void endpointIsIdempotentAndRejectsReuse() throws Exception {
    var endpoint = new ServerEndpoint();
    endpoint.start(0, (request, channel) -> CompletableFuture.completedFuture(Protocol.ok("test", null)));
    assertTrue(endpoint.port() > 0);
    endpoint.close(); endpoint.close();
    assertThrows(IllegalStateException.class,
        () -> endpoint.start(0, (request, channel) -> CompletableFuture.completedFuture(Protocol.ok("test", null))));
  }
  @Test void shutdownAttemptsEveryResourceAndRetainsAllFailures() {
    var calls = new AtomicInteger();
    var first = new IllegalStateException("first");
    var second = new IllegalArgumentException("second");
    var observed = assertThrows(IllegalStateException.class, () -> ShutdownActions.run(
        () -> { calls.incrementAndGet(); throw first; },
        () -> { calls.incrementAndGet(); throw second; }, calls::incrementAndGet));
    assertEquals(first, observed); assertEquals(3, calls.get());
    assertEquals(second, observed.getSuppressed()[0]);
  }
  @Test void runtimeIncompleteTerminationCannotBeReportedAsSuccessfulClose() {
    var executor = new java.util.concurrent.ThreadPoolExecutor(0, 1, 0,
        java.util.concurrent.TimeUnit.MILLISECONDS, new java.util.concurrent.SynchronousQueue<Runnable>()) {
      @Override public boolean awaitTermination(long time, java.util.concurrent.TimeUnit unit) { return false; }
    };
    try {
      var failure = assertThrows(IllegalStateException.class, () -> RuntimeResources.close(executor));
      assertTrue(failure.getMessage().contains("result unknown"));
    } finally { executor.shutdownNow(); }
  }
  @Test void borrowedServicesRequireRunningLifecycle() {
    try (var server = new PrototypeServer()) {
      assertThrows(IllegalStateException.class, server::profiles);
      assertThrows(IllegalStateException.class, server::settlements);
      server.close();
      assertThrows(IllegalStateException.class, server::profiles);
      assertThrows(IllegalStateException.class, server::settlements);
    }
  }
  private static Result invoke(String[] args, AtomicInteger closes, boolean startFailure,
      boolean closeFailure) throws Exception {
    var originalIn = System.in; var originalOut = System.out; var originalErr = System.err;
    var output = new ByteArrayOutputStream(); var error = new ByteArrayOutputStream();
    var port = new AtomicInteger(-1);
    try (var stdout = new PrintStream(output, true, StandardCharsets.UTF_8);
         var stderr = new PrintStream(error, true, StandardCharsets.UTF_8)) {
      System.setIn(new ByteArrayInputStream(new byte[0])); System.setOut(stdout); System.setErr(stderr);
      int code = AccountServerProcess.run(args, () -> new int[] {0},
          () -> new EndpointRoot(closes, closeFailure), (server, ports) -> {
            if (startFailure) throw new IllegalStateException("private-failure");
            server.endpoint.start(ports[0], (request, channel) ->
                CompletableFuture.completedFuture(Protocol.ok("test", null)));
            port.set(server.endpoint.port());
          }, server -> "TEST_READY port=" + server.endpoint.port(), "TEST");
      return new Result(code, port.get(), output.toString(StandardCharsets.UTF_8), error.toString(StandardCharsets.UTF_8));
    } finally { System.setIn(originalIn); System.setOut(originalOut); System.setErr(originalErr); }
  }
  private record Result(int code, int port, String output, String error) { }
  private static final class EndpointRoot implements AutoCloseable {
    private final ServerEndpoint endpoint = new ServerEndpoint();
    private final AtomicInteger closes;
    private final boolean fail;
    private boolean closed;
    EndpointRoot(AtomicInteger closes, boolean fail) { this.closes = closes; this.fail = fail; }
    @Override public synchronized void close() {
      if (closed) return; closed = true; closes.incrementAndGet(); endpoint.close();
      if (fail) throw new IllegalStateException("private-close-failure");
    }
  }
}
''';
