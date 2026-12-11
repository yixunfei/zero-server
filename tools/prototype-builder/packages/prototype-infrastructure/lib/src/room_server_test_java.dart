/// 两种房间profile共享真实网络/EOF/回滚/排空测试；不需要外部provider。
String roomServerTestJava({required bool identity}) => _test
    .replaceAll(
        '@SESSION_SETUP@',
        identity
            ? r'''
    var sessions = (SessionService) field(field(app, "rooms"), "sessions");
'''
            : '')
    .replaceAll(
        '@SESSION_CREATE@',
        identity
            ? r'''
        String token = sessions.guestStart("drain-session").path("sessionToken").asText();
'''
            : '')
    .replaceAll(
        '@SESSION_ASSERT@',
        identity
            ? r'''
        assertTrue(sessions.status(token, "during-drain").path("ok").asBoolean());
'''
            : '');

const _test = r'''package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.PrintStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.regex.Pattern;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 真实绑定、非法JSON、EOF与原owner生命周期；只操作本测试的回环资源。 @author zn */
class PrototypeServerLifecycleTest {
  @Test void eofReportsActualPortAndClosesNaturally() throws Exception {
    var input = System.in; var output = System.out;
    var bytes = new ByteArrayOutputStream();
    try (var capture = new PrintStream(bytes, true, StandardCharsets.UTF_8)) {
      System.setIn(new ByteArrayInputStream(new byte[0])); System.setOut(capture);
      assertEquals(0, PrototypeServer.execute(new String[] {"0"}));
    } finally { System.setIn(input); System.setOut(output); }
    String text = bytes.toString(StandardCharsets.UTF_8);
    var match = Pattern.compile("READY port=(\\d+)").matcher(text);
    assertTrue(match.find()); int port = Integer.parseInt(match.group(1));
    assertTrue(port > 0 && port <= 65535);
    assertTrue(text.contains("PROTOTYPE_SERVER_CLOSED")); released(port);
  }
  @Test void invalidJsonAndIdempotentCloseReleaseRealListener() throws Exception {
    int port;
    try (var app = new PrototypeServer(); var client = HttpClient.newHttpClient()) {
      app.start(0); port = app.port(); assertTrue(port > 0);
      var received = new CompletableFuture<String>();
      var body = new StringBuilder();
      var socket = client.newWebSocketBuilder().buildAsync(URI.create("ws://127.0.0.1:" + port + "/ws"),
          new WebSocket.Listener() {
            @Override public void onOpen(WebSocket ws) { ws.request(1); }
            @Override public java.util.concurrent.CompletionStage<?> onText(WebSocket ws, CharSequence part, boolean last) {
              body.append(part); if (last) received.complete(body.toString()); ws.request(1); return null;
            }
            @Override public void onError(WebSocket ws, Throwable error) { received.completeExceptionally(error); }
          }).get(5, TimeUnit.SECONDS);
      try {
        socket.sendText("{", true).get(5, TimeUnit.SECONDS);
        assertEquals("INVALID_JSON", new ObjectMapper().readTree(received.get(5, TimeUnit.SECONDS)).path("code").asText());
      } finally { socket.abort(); }
      app.close(); app.close();
      assertEquals(port, app.port()); assertThrows(IllegalStateException.class, () -> app.start(0));
    }
    released(port);
  }
  @Test void bindFailureRollsBackOnlyOwnedResourcesAndCannotRestart() throws Exception {
    try (var occupied = new ServerSocket(0, 1, InetAddress.getLoopbackAddress()); var app = new PrototypeServer()) {
      assertThrows(IllegalStateException.class, () -> app.start(occupied.getLocalPort()));
      assertFalse(occupied.isClosed()); assertEquals(-1, app.port());
      assertThrows(IllegalStateException.class, () -> app.start(0));
      app.close();
    }
  }
  @Test void acceptedOwnerWorkDrainsBeforeStateAndIoAreClosed() throws Exception {
    var entered = new CountDownLatch(1); var release = new CountDownLatch(1);
    var work = new CompletableFuture<Void>();
    var app = new PrototypeServer(); app.start(0); int port = app.port();
    var executor = (ThreadPoolExecutor) field(app, "ownerExecutor");
@SESSION_SETUP@    executor.execute(() -> {
      try {
@SESSION_CREATE@        entered.countDown(); assertTrue(release.await(2, TimeUnit.SECONDS));
@SESSION_ASSERT@        assertFalse(Thread.currentThread().isInterrupted()); work.complete(null);
      } catch (Throwable failure) { work.completeExceptionally(failure); }
    });
    try {
      assertTrue(entered.await(2, TimeUnit.SECONDS));
      var closing = CompletableFuture.runAsync(app::close);
      try { Thread.sleep(100); assertFalse(closing.isDone()); }
      finally { release.countDown(); }
      work.get(5, TimeUnit.SECONDS); closing.get(5, TimeUnit.SECONDS);
    } finally { release.countDown(); app.close(); }
    assertTrue(executor.isTerminated()); released(port);
  }
  @Test void interruptedCloseStillReleasesAndRetainsInterrupt() throws Exception {
    var app = new PrototypeServer(); app.start(0); int port = app.port();
    Thread.currentThread().interrupt();
    try {
      assertThrows(IllegalStateException.class, app::close);
      assertTrue(Thread.currentThread().isInterrupted());
    } finally { Thread.interrupted(); app.close(); }
    released(port);
  }
  @Test void invalidMainArgumentsNeverReportReady() {
    assertEquals(1, PrototypeServer.execute(new String[] {"-1"}));
    assertEquals(1, PrototypeServer.execute(new String[] {"65536"}));
    assertEquals(1, PrototypeServer.execute(new String[] {"bad"}));
    assertEquals(1, PrototypeServer.execute(new String[] {"0", "extra"}));
  }
  private static Object field(Object instance, String name) throws Exception {
    var member = instance.getClass().getDeclaredField(name); member.setAccessible(true); return member.get(instance);
  }
  private static void released(int port) throws Exception {
    try (var socket = new ServerSocket(port, 1, InetAddress.getLoopbackAddress())) { assertTrue(socket.isBound()); }
  }
}
''';
