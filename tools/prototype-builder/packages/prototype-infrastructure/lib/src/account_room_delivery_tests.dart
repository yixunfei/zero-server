/// 生成工程交付契约：真实日志绑定、失败后的全部关闭和生命周期终态。
const accountRoomDeliveryTestTemplate = r'''package group.zn.zero.prototype;

import java.io.ByteArrayOutputStream;
import java.io.PrintStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import org.junit.jupiter.api.Test;
import org.slf4j.LoggerFactory;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 交付胶合行为测试，不依赖外部数据库。 @author zn */
class DeliveryContractTest {
  /** 一个关闭步骤失败仍回收后续资源，异常保留顺序与身份。 */
  @Test void attemptsAllResourcesAndRetainsFailures() {
    List<Integer> order = new ArrayList<>();
    var first = new IllegalStateException("first close");
    var second = new IllegalArgumentException("second close");
    var failure = assertThrows(IllegalStateException.class, () -> ShutdownActions.run(
        () -> { order.add(1); throw first; },
        () -> { order.add(2); throw second; },
        () -> order.add(3)));
    assertSame(first, failure);
    assertEquals(List.of(1, 2, 3), order);
    assertEquals(1, failure.getSuppressed().length);
    assertSame(second, failure.getSuppressed()[0]);
  }

  /** 同一异常对象重复抛出也不能因 self-suppression 截断回收。 */
  @Test void repeatedFailureIdentityDoesNotSkipLaterResources() {
    List<Integer> order = new ArrayList<>();
    var failure = new IllegalStateException("shared close failure");
    assertSame(failure, assertThrows(IllegalStateException.class, () -> ShutdownActions.run(
        () -> { throw failure; }, () -> { throw failure; }, () -> order.add(3))));
    assertEquals(List.of(3), order);
    assertEquals(0, failure.getSuppressed().length);
  }

  /** 严重错误仍传播且不跳过后续关闭；成功与空步骤也允许。 */
  @Test void errorsPropagateAfterCleanupAndSuccessfulStepsComplete() {
    List<Integer> order = new ArrayList<>();
    var failure = new AssertionError("close error");
    assertSame(failure, assertThrows(AssertionError.class, () -> ShutdownActions.run(
        () -> { throw failure; }, () -> order.add(1))));
    ShutdownActions.run(() -> order.add(2));
    ShutdownActions.run();
    assertEquals(List.of(1, 2), order);
  }

  /** 两个组合根可以重复关闭；永久关闭的实例不得重新取得资源。 */
  @Test void closedRootsCannotRestart() {
    try (LoginServer login = new LoginServer(); PrototypeServer game = new PrototypeServer()) {
      login.close();
      game.close();
      assertThrows(IllegalStateException.class, () -> login.start(0));
      assertThrows(IllegalStateException.class, () -> game.start(0, 0));
    }
  }

  /** 真正绑定的入口关闭后端口立即可再次绑定。 */
  @Test void closedEndpointReleasesListenerPort() throws Exception {
    int port;
    try (ServerSocket reservation = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) {
      port = reservation.getLocalPort();
    }
    try (ServerEndpoint endpoint = new ServerEndpoint()) {
      endpoint.start(port, (request, channel) -> CompletableFuture.completedFuture(Protocol.ok("probe", null)));
      endpoint.close();
      try (ServerSocket rebound = new ServerSocket(port, 1, InetAddress.getLoopbackAddress())) {
        assertEquals(port, rebound.getLocalPort());
      }
    }
  }

  /** classpath 必须只有一个匹配绑定，而且诊断真正写入 stderr。 */
  @Test void diagnosticBindingActuallyWritesToStderr() throws Exception {
    assertEquals("org.slf4j.impl.SimpleLoggerFactory", LoggerFactory.getILoggerFactory().getClass().getName());
    var binders = LoggerFactory.class.getClassLoader().getResources("org/slf4j/impl/StaticLoggerBinder.class");
    assertEquals(1, Collections.list(binders).size());
    PrintStream original = System.err;
    var bytes = new ByteArrayOutputStream();
    try (PrintStream captured = new PrintStream(bytes, true, StandardCharsets.UTF_8)) {
      System.setErr(captured);
      LoggerFactory.getLogger("group.zn.zero.diagnostic-probe").warn("DELIVERY_DIAGNOSTIC_MARKER");
    } finally { System.setErr(original); }
    String output = bytes.toString(StandardCharsets.UTF_8);
    assertTrue(output.contains("DELIVERY_DIAGNOSTIC_MARKER"));
    assertFalse(output.contains("Failed to load class"));
    assertFalse(output.contains("multiple SLF4J bindings"));
  }
}
''';
