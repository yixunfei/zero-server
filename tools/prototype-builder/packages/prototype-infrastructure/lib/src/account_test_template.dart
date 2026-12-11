/// 独立工程无需数据库即可运行的房间准入回归；真实依赖另由验收驱动验证。
const accountRoomTestTemplate = r'''package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import group.zn.zero.auth.AuthErrorCode;
import group.zn.zero.auth.TokenIdentity;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 验证逐请求校验、身份绑定和进程内幂等。 @author zn */
final class AccountRoomTest {
  /** Redis 失效后不能命中本地缓存或幂等响应旁路。 */
  @Test void everyRequestRechecksIdentityBeforeStateOrReplay() {
    ThreadPoolExecutor owner = RuntimeResources.pool("test-owner", 1);
    ThreadPoolExecutor io = RuntimeResources.pool("test-token", 1);
    AtomicBoolean active = new AtomicBoolean(true);
    AtomicInteger calls = new AtomicInteger();
    try (RoomService service = new RoomService(owner, io, token -> {
      assertTrue(Thread.currentThread().getName().startsWith("test-token"));
      calls.incrementAndGet();
      if (!active.get()) throw AuthErrorCode.SESSION_UNAVAILABLE.failure();
      return new TokenIdentity("player-one", Long.MAX_VALUE);
    })) {
      ObjectNode create = command("room.create", "create");
      ObjectNode first = service.dispatch(create, null).toCompletableFuture().join();
      assertTrue(first.path("ok").asBoolean());
      assertTrue(service.dispatch(create, null).toCompletableFuture().join().path("replayed").asBoolean());
      active.set(false);
      assertEquals("SESSION_UNAVAILABLE", service.dispatch(create, null).toCompletableFuture().join().path("code").asText());
      assertEquals(3, calls.get());
    } finally { RuntimeResources.close(io); RuntimeResources.close(owner); }
  }

  /** 伪造玩家不能创建房间，另一个玩家不能查询幂等结果。 */
  @Test void identityCannotBeForgedOrReadOtherPlayersCommandResult() {
    ThreadPoolExecutor owner = RuntimeResources.pool("test-owner", 1);
    ThreadPoolExecutor io = RuntimeResources.pool("test-token", 1);
    try (RoomService service = new RoomService(owner, io, token -> new TokenIdentity(token, Long.MAX_VALUE))) {
      ObjectNode create = command("room.create", "create");
      create.put("playerId", "forged");
      assertEquals("IDENTITY_MISMATCH", service.dispatch(create, null).toCompletableFuture().join().path("code").asText());
      create.remove("playerId");
      assertTrue(service.dispatch(create, null).toCompletableFuture().join().path("ok").asBoolean());
      ObjectNode query = command("room.commandStatus", "query");
      query.put("queryCommandId", "create"); query.put("sessionToken", "another-player");
      assertEquals("COMMAND_UNKNOWN", service.dispatch(query, null).toCompletableFuture().join().path("code").asText());
    } finally { RuntimeResources.close(io); RuntimeResources.close(owner); }
  }

  private ObjectNode command(String type, String id) {
    ObjectNode node = new ObjectMapper().createObjectNode();
    node.put("protocolVersion", 1); node.put("requestId", id); node.put("type", type);
    node.put("roomId", "test-room"); node.put("commandId", id); node.put("sessionToken", "player-one");
    return node;
  }
}
''';
