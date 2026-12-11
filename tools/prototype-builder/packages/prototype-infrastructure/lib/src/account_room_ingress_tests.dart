/// 独立产物的真实 WebSocket/HTTP 验收；不依赖数据库或仓库类路径。
const accountRoomIngressTestTemplate = r'''package group.zn.zero.prototype;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import group.zn.zero.prototype.monitor.GameIngressMetrics;
import group.zn.zero.prototype.monitor.GameMonitor;
import io.netty.channel.Channel;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.net.http.WebSocket;
import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.function.BiFunction;
import java.util.function.BooleanSupplier;
import org.junit.jupiter.api.Test;

/** 固定六序列的真实接入验收；所有端口临时分配，资源在测试内关闭。 @author zn */
final class GameIngressContractTest {
  /** 测试合成凭据，与运行凭据无关。 */
  private static final String TOKEN = "synthetic-ingress-test-token-000000000";
  /** 只读配置的 JSON codec。 */
  private static final ObjectMapper JSON = new ObjectMapper();

  /** 每个解码请求恰好一个结果；在途拒绝、非法信封和业务错误分开。 */
  @Test void countsOutcomesThroughAuthenticatedMonitor() throws Exception {
    GameIngressMetrics metrics = new GameIngressMetrics();
    CompletableFuture<ObjectNode> held = new CompletableFuture<>();
    try (ServerEndpoint endpoint = new ServerEndpoint(metrics);
        GameMonitor monitor = new GameMonitor(0, TOKEN, metrics); HttpClient http = HttpClient.newHttpClient()) {
      int port = start(endpoint, (request, channel) -> dispatch(request, held));
      monitor.start();
      await(monitor::ready);
      assertEquals(401, scrape(http, monitor, false).statusCode());
      try (Wire client = new Wire(http, port)) {
        await(() -> value(metrics, "zero_game_connections", null) == 1);
        for (String invalid : List.of("not-json", "null", "{}", "[]", "")) {
          client.send(invalid);
          assertEquals("INVALID_COMMAND", client.next().path("code").asText());
        }
        client.command("hold", "held");
        await(() -> value(metrics, "zero_game_requests_in_flight", null) == 1);
        client.command("echo", "busy");
        assertEquals("SERVER_BUSY", client.next().path("code").asText());
        client.send("{}");
        assertEquals("INVALID_COMMAND", client.next().path("code").asText());
        held.complete(Protocol.ok("hold", null));
        assertTrue(client.next().path("ok").asBoolean());
        for (String type : List.of("denied", "throw", "failed", "null-stage", "null-response")) {
          client.command(type, type);
          assertFalse(client.next().path("ok").asBoolean());
          assertEquals(0, value(metrics, "zero_game_requests_in_flight", null));
        }
        client.socket.sendPing(ByteBuffer.wrap(new byte[]{1})).get(5, TimeUnit.SECONDS);
        client.command("echo", "after-ping");
        assertTrue(client.next().path("ok").asBoolean());
        String text = scrape(http, monitor, true).body();
        assertTrue(text.contains("zero_game_requests_total{outcome=\"success\"} 2.0"));
        assertTrue(text.contains("zero_game_requests_total{outcome=\"error\"} 5.0"));
        assertTrue(text.contains("zero_game_requests_total{outcome=\"busy\"} 1.0"));
        assertTrue(text.contains("zero_game_requests_total{outcome=\"invalid\"} 6.0"));
        assertTrue(text.contains("zero_monitor_additional_metrics_up 1.0"));
        assertEquals(6, text.lines().filter(line -> line.startsWith("zero_game_")).count());
        assertFalse(text.contains(TOKEN));
        assertFalse(text.contains("requestId="));
      }
      await(() -> value(metrics, "zero_game_connections", null) == 0);
      try (Socket raw = new Socket("127.0.0.1", port)) {
        assertTrue(raw.isConnected());
        await(() -> value(metrics, "zero_game_connections", null) == 1);
        assertEquals(6, value(metrics, "zero_game_requests_total", "invalid"));
      }
      await(() -> value(metrics, "zero_game_connections", null) == 0);
      assertTrue(monitor.ready());
    }
  }

  /** 断连不能冒充业务完成；迟到完成只减少一次在途，关闭幂等。 */
  @Test void disconnectRetainsPendingWorkUntilCompletion() throws Exception {
    GameIngressMetrics metrics = new GameIngressMetrics();
    CompletableFuture<ObjectNode> held = new CompletableFuture<>();
    try (ServerEndpoint endpoint = new ServerEndpoint(metrics); HttpClient http = HttpClient.newHttpClient()) {
      int port = start(endpoint, (request, channel) -> held);
      try (Wire client = new Wire(http, port)) {
        client.command("hold", "disconnected");
        await(() -> value(metrics, "zero_game_requests_in_flight", null) == 1);
      }
      await(() -> value(metrics, "zero_game_connections", null) == 0);
      assertEquals(1, value(metrics, "zero_game_requests_in_flight", null));
      held.completeExceptionally(new IllegalStateException("sensitive-canary"));
      await(() -> value(metrics, "zero_game_requests_in_flight", null) == 0);
      assertEquals(1, value(metrics, "zero_game_requests_total", "error"));
      endpoint.close();
      endpoint.close();
      assertEquals(0, value(metrics, "zero_game_connections", null));
    }
  }

  /** 多连接独立准入，关闭入口回收全部连接，默认登录入口不污染游戏实例。 */
  @Test void concurrentConnectionsAndClosePreserveBoundedCounters() throws Exception {
    GameIngressMetrics metrics = new GameIngressMetrics();
    try (ServerEndpoint endpoint = new ServerEndpoint(metrics); ServerEndpoint login = new ServerEndpoint();
        HttpClient http = HttpClient.newHttpClient()) {
      int port = start(endpoint, (request, channel) -> CompletableFuture.completedFuture(Protocol.ok("echo", null)));
      int loginPort = start(login, (request, channel) -> CompletableFuture.completedFuture(Protocol.ok("login", null)));
      List<Wire> clients = new ArrayList<>();
      try (Wire loginClient = new Wire(http, loginPort)) {
        loginClient.command("echo", "login");
        assertTrue(loginClient.next().path("ok").asBoolean());
        assertEquals(0, value(metrics, "zero_game_connections", null));
        for (int i = 0; i < 12; i++) clients.add(new Wire(http, port));
        await(() -> value(metrics, "zero_game_connections", null) == 12);
        for (int round = 0; round < 10; round++) {
          for (Wire client : clients) client.command("echo", "concurrent-" + round);
          for (Wire client : clients) assertTrue(client.next().path("ok").asBoolean());
          assertEquals(0, value(metrics, "zero_game_requests_in_flight", null));
          assertEquals((round + 1) * 12, value(metrics, "zero_game_requests_total", "success"));
        }
        endpoint.close();
        endpoint.close();
        assertEquals(0, value(metrics, "zero_game_connections", null));
        assertEquals(0, value(metrics, "zero_game_requests_total", "error"));
        assertEquals(0, value(metrics, "zero_game_requests_total", "busy"));
        assertEquals(0, value(metrics, "zero_game_requests_total", "invalid"));
      } finally { for (Wire client : clients) client.close(); }
    }
  }

  /** 解码前超限帧导致断连，不归入已解码请求的四类结果。 */
  @Test void oversizedFramesAreExcludedFromDecodedRequestCounts() throws Exception {
    GameIngressMetrics metrics = new GameIngressMetrics();
    try (ServerEndpoint endpoint = new ServerEndpoint(metrics); HttpClient http = HttpClient.newHttpClient()) {
      int port = start(endpoint, (request, channel) -> CompletableFuture.completedFuture(Protocol.ok("echo", null)));
      try (Wire client = new Wire(http, port)) {
        client.send("x".repeat(9000));
        await(() -> client.socket.isInputClosed());
        await(() -> value(metrics, "zero_game_connections", null) == 0);
        assertTrue(metrics.snapshot().stream().allMatch(sample -> sample.value() == 0));
      }
    }
  }

  /** 异常 CompletionStage 在回调后再抛异常也不能重复完成或释放在途。 */
  @Test void callbackRegistrationFailureDoesNotDoubleCount() throws Exception {
    GameIngressMetrics metrics = new GameIngressMetrics();
    CompletableFuture<ObjectNode> unusual = new CompletableFuture<>() {
      /** 测试故障注入：已调用完成回调后再报告注册失败。 */
      @Override public CompletableFuture<ObjectNode> whenComplete(
          java.util.function.BiConsumer<? super ObjectNode, ? super Throwable> action) {
        super.whenComplete(action);
        throw new IllegalStateException("registration failed after completion");
      }
    };
    unusual.complete(Protocol.ok("echo", null));
    try (ServerEndpoint endpoint = new ServerEndpoint(metrics); HttpClient http = HttpClient.newHttpClient()) {
      int port = start(endpoint, (request, channel) -> unusual);
      try (Wire client = new Wire(http, port)) {
        client.command("echo", "once");
        assertTrue(client.next().path("ok").asBoolean());
        assertEquals(1, value(metrics, "zero_game_requests_total", "success"));
        assertEquals(0, value(metrics, "zero_game_requests_in_flight", null));
        assertEquals(0, value(metrics, "zero_game_requests_total", "error"));
      }
    }
  }

  private static CompletionStage<ObjectNode> dispatch(JsonNode request, CompletableFuture<ObjectNode> held) {
    return switch (request.path("type").asText()) {
      case "hold" -> held;
      case "denied" -> CompletableFuture.completedFuture(Protocol.error("DENIED", "denied"));
      case "throw" -> throw new IllegalStateException("sensitive-canary");
      case "failed" -> CompletableFuture.failedFuture(new IllegalStateException("sensitive-canary"));
      case "null-stage" -> null;
      case "null-response" -> CompletableFuture.completedFuture(null);
      default -> CompletableFuture.completedFuture(Protocol.ok("echo", null));
    };
  }

  private static int start(ServerEndpoint endpoint,
      BiFunction<JsonNode, Channel, CompletionStage<ObjectNode>> handler) throws Exception {
    int port;
    try (ServerSocket reservation = new ServerSocket(0)) { port = reservation.getLocalPort(); }
    endpoint.start(port, handler);
    return port;
  }

  private static long value(GameIngressMetrics metrics, String name, String outcome) {
    return (long) metrics.snapshot().stream().filter(sample -> sample.name().equals(name)
        && (outcome == null || outcome.equals(sample.labels().get("outcome"))))
        .findFirst().orElseThrow().value();
  }

  private static HttpResponse<String> scrape(HttpClient http, GameMonitor monitor, boolean authenticated) throws Exception {
    HttpRequest.Builder request = HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + monitor.port() + "/metrics"));
    if (authenticated) request.header("Authorization", "Bearer " + TOKEN);
    return http.send(request.build(), HttpResponse.BodyHandlers.ofString());
  }

  private static void await(BooleanSupplier condition) throws Exception {
    long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5);
    while (!condition.getAsBoolean() && System.nanoTime() < deadline) Thread.sleep(10);
    assertTrue(condition.getAsBoolean(), "condition timed out");
  }

  /** 真实 WebSocket 客户端；队列只收本测试有限请求的响应。 */
  private static final class Wire implements WebSocket.Listener, AutoCloseable {
    /** 当前连接，由测试独占关闭。 */
    private final WebSocket socket;
    /** 完整文本消息。 */
    private final LinkedBlockingQueue<String> messages = new LinkedBlockingQueue<>(32);
    /** 回调串行组帧缓冲。 */
    private final StringBuilder partial = new StringBuilder();
    private Wire(HttpClient http, int port) throws Exception {
      socket = http.newWebSocketBuilder().buildAsync(URI.create("ws://127.0.0.1:" + port + "/ws"), this)
          .get(5, TimeUnit.SECONDS);
    }
    /** 请求下一帧；HTTP 客户端串行调用。 */
    @Override public void onOpen(WebSocket webSocket) { webSocket.request(1); }
    /** 重组响应；仅客户端回调线程修改缓冲。 */
    @Override public CompletionStage<?> onText(WebSocket webSocket, CharSequence data, boolean last) {
      partial.append(data);
      if (last) { messages.add(partial.toString()); partial.setLength(0); }
      webSocket.request(1);
      return null;
    }
    private void send(String text) throws Exception { socket.sendText(text, true).get(5, TimeUnit.SECONDS); }
    private void command(String type, String id) throws Exception {
      ObjectNode request = JSON.createObjectNode();
      request.put("protocolVersion", 1).put("requestId", id).put("type", type);
      send(request.toString());
    }
    private JsonNode next() throws Exception {
      String text = messages.poll(5, TimeUnit.SECONDS);
      assertNotNull(text, "missing response");
      assertFalse(text.contains("sensitive-canary"));
      return JSON.readTree(text);
    }
    /** 中断客户端连接；服务端 close future 异步回收。 */
    @Override public void close() { socket.abort(); }
  }
}
''';
