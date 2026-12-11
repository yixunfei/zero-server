/// 两个内存房间入口共用真实WebSocket业务准入契约；不连接外部provider。
String roomAdmissionTestJava({required bool identity}) =>
    _template.replaceAll('@IDENTITY@', '$identity').replaceAll(
        '@OWNER_NAME@', identity ? 'identity-room-owner' : 'room-owner');

const _template = r'''package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import java.lang.reflect.InvocationTargetException;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.time.Duration;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.Predicate;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 通过真实WS证明规则在原owner执行，拒绝无状态、异常脱敏且默认行为不变。 @author zn */
final class RoomAdmissionTest {
  private static final boolean IDENTITY = @IDENTITY@;
  private static final ObjectMapper JSON = new ObjectMapper();

  @Test void rejectedOrThrowingRuleDoesNotCreateAndReplayDoesNotReevaluate() throws Exception {
    var calls = new AtomicInteger();
    var wrongOwner = new AtomicReference<String>();
    Predicate<String> rule = roomId -> {
      calls.incrementAndGet();
      if (!"@OWNER_NAME@".equals(Thread.currentThread().getName())) wrongOwner.set("wrong owner");
      if (roomId.startsWith("throw-")) throw new IllegalStateException("private-rule-detail");
      return !roomId.startsWith("deny-");
    };
    int port;
    try (var app = server(rule)) {
      app.start(0); port = app.port();
      try (var wire = new Wire(port)) {
        wire.login();
        JsonNode denied = wire.room("room.create", "deny-room", "denied");
        error(denied, "ROOM_ADMISSION_REJECTED"); assertEquals(1, calls.get());
        JsonNode replay = wire.room("room.create", "deny-room", "denied");
        error(replay, "ROOM_ADMISSION_REJECTED"); assertTrue(replay.path("replayed").asBoolean());
        assertEquals(1, calls.get());
        JsonNode known = wire.query("deny-room", "denied");
        assertTrue(known.path("ok").asBoolean()); error(known.path("result"), "ROOM_ADMISSION_REJECTED");
        error(wire.room("room.snapshot", "deny-room", "denied-snapshot"), "ROOM_UNAVAILABLE");
        JsonNode failed = wire.room("room.create", "throw-room", "throwing");
        error(failed, "ROOM_ADMISSION_REJECTED");
        assertFalse(failed.toString().contains("private-rule-detail"));
        error(wire.room("room.snapshot", "throw-room", "throw-snapshot"), "ROOM_UNAVAILABLE");
        assertTrue(wire.room("room.create", "allowed-room", "allowed").path("ok").asBoolean());
        error(wire.room("room.create", "allowed-room", "exists"), "ROOM_EXISTS");
        assertEquals(3, calls.get()); assertEquals(null, wrongOwner.get());
      }
      app.close(); app.close();
    }
    released(port);
  }

  @Test void invalidInputAndGuestAuthenticationCannotReachBusinessRule() throws Exception {
    var calls = new AtomicInteger();
    try (var app = server(roomId -> { calls.incrementAndGet(); return true; })) {
      app.start(0);
      try (var wire = new Wire(app.port())) {
        if (IDENTITY) {
          error(wire.room("room.create", "auth-before-rule", "invalid-session"), "SESSION_UNAVAILABLE");
        }
        wire.login();
        error(wire.room("room.create", " ", "invalid-room"), "INVALID_COMMAND");
        ObjectNode invalid = wire.command("room.create", "invalid-player-room", "invalid-player");
        invalid.put("playerId", IDENTITY ? "unrelated-player" : "");
        error(wire.send(invalid), IDENTITY ? "IDENTITY_MISMATCH" : "INVALID_PLAYER");
        assertEquals(0, calls.get());
        assertTrue(wire.room("room.create", "valid-room", "valid").path("ok").asBoolean());
        assertEquals(1, calls.get());
      }
    }
  }

  @Test void defaultConstructorStillAllowsUnrestrictedRoomNames() throws Exception {
    try (var app = new PrototypeServer()) {
      app.start(0);
      try (var wire = new Wire(app.port())) {
        wire.login();
        assertTrue(wire.room("room.create", "deny-default-still-allowed", "default").path("ok").asBoolean());
      }
    }
  }

  @Test void nullRuleIsRejectedBeforeIdentityConfigurationAndResourceAcquisition() throws Exception {
    String previous = System.getProperty("prototype.session.ttlMillis");
    System.setProperty("prototype.session.ttlMillis", "invalid-before-resources");
    try {
      var constructor = PrototypeServer.class.getConstructor(Predicate.class);
      var failure = assertThrows(InvocationTargetException.class, () -> constructor.newInstance((Object) null));
      assertInstanceOf(NullPointerException.class, failure.getCause());
    } finally {
      if (previous == null) System.clearProperty("prototype.session.ttlMillis");
      else System.setProperty("prototype.session.ttlMillis", previous);
    }
  }

  private static PrototypeServer server(Predicate<String> rule) throws Exception {
    return (PrototypeServer) PrototypeServer.class.getConstructor(Predicate.class).newInstance(rule);
  }
  private static void error(JsonNode response, String code) {
    assertFalse(response.path("ok").asBoolean()); assertEquals(code, response.path("code").asText());
  }
  private static void released(int port) throws Exception {
    try (var socket = new ServerSocket(port, 1, InetAddress.getLoopbackAddress())) { assertTrue(socket.isBound()); }
  }

  /** 测试本身也只保留有界帧队列，每次响应等待至多5秒。 */
  private static final class Wire implements WebSocket.Listener, AutoCloseable {
    private final ArrayBlockingQueue<JsonNode> received = new ArrayBlockingQueue<>(64);
    private final AtomicReference<Throwable> failed = new AtomicReference<>();
    private final StringBuilder partial = new StringBuilder();
    private final HttpClient client = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(5)).build();
    private final WebSocket socket;
    private String token;
    private int sequence;
    Wire(int port) throws Exception {
      socket = client.newWebSocketBuilder().connectTimeout(Duration.ofSeconds(5))
          .buildAsync(URI.create("ws://127.0.0.1:" + port + "/ws"), this).get(5, TimeUnit.SECONDS);
    }
    void login() throws Exception {
      if (!IDENTITY) return;
      JsonNode result = send(command("session.guestStart", null, "guest-start"));
      assertTrue(result.path("ok").asBoolean()); token = result.path("sessionToken").asText();
      assertFalse(token.isBlank());
    }
    ObjectNode command(String type, String room, String commandId) {
      ObjectNode value = JSON.createObjectNode();
      value.put("protocolVersion", 1); value.put("type", type);
      value.put("requestId", "admission-" + (++sequence)); value.put("commandId", commandId);
      if (room != null) value.put("roomId", room);
      if (IDENTITY) { if (token != null) value.put("sessionToken", token); }
      else value.put("playerId", "admission-player");
      return value;
    }
    JsonNode room(String type, String room, String command) throws Exception { return send(command(type, room, command)); }
    JsonNode query(String room, String target) throws Exception {
      ObjectNode value = command("room.commandStatus", room, "status"); value.put("queryCommandId", target);
      return send(value);
    }
    JsonNode send(ObjectNode value) throws Exception {
      socket.sendText(value.toString(), true).get(5, TimeUnit.SECONDS);
      long end = System.nanoTime() + TimeUnit.SECONDS.toNanos(5);
      while (System.nanoTime() < end) {
        if (failed.get() != null) throw new IllegalStateException("WS listener failed", failed.get());
        JsonNode next = received.poll(100, TimeUnit.MILLISECONDS);
        if (next != null && next.path("requestId").asText().equals(value.path("requestId").asText())) return next;
      }
      throw new IllegalStateException("admission response deadline");
    }
    @Override public void onOpen(WebSocket ws) { ws.request(1); }
    @Override public java.util.concurrent.CompletionStage<?> onText(WebSocket ws, CharSequence part, boolean last) {
      try {
        if (partial.length() + part.length() > 65536) throw new IllegalStateException("frame budget");
        partial.append(part);
        if (last) {
          if (!received.offer(JSON.readTree(partial.toString()))) throw new IllegalStateException("frame queue budget");
          partial.setLength(0);
        }
      } catch (Exception failure) { failed.set(failure); ws.abort(); }
      ws.request(1); return null;
    }
    @Override public void onError(WebSocket ws, Throwable failure) { failed.set(failure); }
    @Override public void close() { socket.abort(); client.close(); }
  }
}
''';
