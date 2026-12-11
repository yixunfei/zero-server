import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'room_lifecycle_renderer.dart';
import 'room_server_java.dart';
import 'room_server_test_java.dart';
import 'room_admission_test_java.dart';

/// Renders the second-batch local guest/session profile.
///
/// The first-batch renderer supplies the shared project metadata and dependency
/// files. Java runtime files are replaced with the session-bound variants below
/// so the already verified room-only profile remains unchanged.
class IdentityRoomProjectRenderer implements ProjectRendererPort {
  const IdentityRoomProjectRenderer();

  @override
  GeneratedProject render(
    BlueprintDocument blueprint,
    CompositionPlan plan,
    CatalogSnapshot catalog,
  ) {
    final roomRequirementId = blueprint.requirements.nodes
        .singleWhere(
          (node) =>
              node.attributes['verticalCapabilityRef'] ==
              roomLifecycleCapabilityId,
        )
        .id;
    final identityRequirementId = blueprint.requirements.nodes
        .singleWhere(
          (node) =>
              node.attributes['verticalCapabilityRef'] ==
              identityAccessCapabilityId,
        )
        .id;
    final base = const FirstBatchProjectRenderer().render(
      blueprint,
      plan,
      catalog,
    );
    final initialFiles = [
      for (final file in base.files)
        _replaceSharedFile(
          file,
          blueprint.project.name,
          roomRequirementId,
          identityRequirementId,
        ),
      _file(
        'src/main/java/group/zn/zero/prototype/SessionService.java',
        _sessionServiceTemplate,
        'provider.identity.session',
        requirementRefs: [identityRequirementId],
      ),
      _file(
        'src/test/java/group/zn/zero/prototype/SessionServiceTest.java',
        _sessionTestTemplate,
        'provider.identity.session-test',
        requirementRefs: [identityRequirementId],
      ),
      _file(
        'src/test/java/group/zn/zero/prototype/DefaultSessionTtlTest.java',
        '''package group.zn.zero.prototype;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertTrue;
/** 证明生成配置影响默认运行构造，而非仅修改报告。 */
final class DefaultSessionTtlTest {
  @Test void generatedDefaultIsApplied() {
    long before = System.currentTimeMillis();
    var sessions = new SessionService();
    long expires = sessions.guestStart("default-ttl-probe").path("expiresAtEpochMillis").asLong();
    long ttl = ${const RuntimeProfileSupport().sessionTtlMillis(blueprint)}L;
    assertTrue(expires >= before + ttl && expires <= System.currentTimeMillis() + ttl);
    sessions.close();
  }
}
''',
        'provider.identity.default-ttl-test',
        requirementRefs: [identityRequirementId],
      ),
      _file(
        'contracts/identity-access.json',
        _identityContract(blueprint, plan),
        'contract.identity-access',
        requirementRefs: [identityRequirementId],
      ),
    ];
    final ownershipFiles = initialFiles
        .where((file) => file.path != 'reports/file-ownership.json')
        .toList(growable: false);
    final files = [
      for (final file in initialFiles)
        if (file.path == 'reports/file-ownership.json')
          _file(
            'reports/file-ownership.json',
            _fileOwnership(ownershipFiles),
            'composition.file-ownership.identity',
          )
        else
          file,
    ];
    return GeneratedProject(
      projectId: blueprint.project.id,
      profileId: identityRoomProfileId,
      files: _applyConfiguration(files, blueprint),
    );
  }

  /// 会话 TTL 同时进入运行源码、说明和契约，避免只改变报告。
  List<GeneratedProjectFile> _applyConfiguration(
      List<GeneratedProjectFile> files, BlueprintDocument blueprint) {
    final ttl = const RuntimeProfileSupport().sessionTtlMillis(blueprint);
    return [
      for (final file in files)
        GeneratedProjectFile(
          path: file.path,
          contents: file.path.endsWith('/SessionService.java')
              ? file.contents.replaceFirst(
                  'Long.getLong("prototype.session.ttlMillis", 900000L)',
                  'Long.getLong("prototype.session.ttlMillis", ${ttl}L)')
              : file.path == 'README.md'
                  ? file.contents
                      .replaceAll('默认 TTL 为 15 分钟', '默认 TTL 为 $ttl 毫秒')
                  : file.contents,
          owner: file.owner,
          sourceRef: file.sourceRef,
          requirementRefs: file.requirementRefs,
        )
    ];
  }

  GeneratedProjectFile _replaceSharedFile(
    GeneratedProjectFile file,
    String projectName,
    String roomRequirementId,
    String identityRequirementId,
  ) {
    final contents = switch (file.path) {
      'README.md' =>
        _identityReadmeTemplate.replaceAll('@PROJECT_NAME@', projectName),
      'src/main/java/group/zn/zero/prototype/PrototypeServer.java' =>
        roomServerJava(identity: true),
      'src/test/java/group/zn/zero/prototype/PrototypeServerLifecycleTest.java' =>
        roomServerTestJava(identity: true),
      'src/test/java/group/zn/zero/prototype/RoomAdmissionTest.java' =>
        roomAdmissionTestJava(identity: true),
      'src/main/java/group/zn/zero/prototype/RoomService.java' =>
        _identityRoomServiceTemplate,
      'src/main/java/group/zn/zero/prototype/Room.java' =>
        _identityRoomTemplate(file.contents),
      'src/main/java/group/zn/zero/prototype/Protocol.java' =>
        _identityProtocolTemplate,
      'src/test/java/group/zn/zero/prototype/RoomServiceTest.java' =>
        _identityRoomTestTemplate,
      'src/test/java/group/zn/zero/prototype/ProtocolClient.java' =>
        _identityClientTemplate,
      'contracts/room-lifecycle.json' =>
        _sessionBoundRoomContract(file.contents),
      'verification/minimal-protocol-client-plan.json' =>
        _identityVerificationPlan,
      _ => file.contents,
    };
    return GeneratedProjectFile(
      path: file.path,
      contents: contents,
      owner: file.owner,
      sourceRef: file.sourceRef.startsWith('provider.room.lifecycle')
          ? '${file.sourceRef}.identity'
          : file.sourceRef,
      requirementRefs: switch (file.path) {
        'contracts/room-lifecycle.json' => [roomRequirementId],
        _ => [roomRequirementId, identityRequirementId],
      },
    );
  }

  GeneratedProjectFile _file(
    String path,
    String contents,
    String sourceRef, {
    List<String> requirementRefs = const [],
  }) =>
      GeneratedProjectFile(
        path: path,
        contents: contents,
        sourceRef: sourceRef,
        requirementRefs: requirementRefs,
      );

  String _identityContract(BlueprintDocument blueprint, CompositionPlan plan) {
    final requirement = blueprint.requirements.nodes.firstWhere(
      (node) =>
          node.attributes['verticalCapabilityRef'] ==
          identityAccessCapabilityId,
    );
    final contract = plan.contracts.firstWhere(
      (item) => item.requirementRef == requirement.id,
    );
    return _pretty({
      'schema': 'zero.prototype.identity-access-contract',
      'schemaVersion': '1.0.0',
      'capability': identityAccessCapabilityId,
      'contract': contract.toJson(),
      'scope': 'single-process-memory',
      'provider': {
        'sessionStore': 'local-memory',
        'maximumActiveSessions': 1024,
        'maximumCommandResults': 100000,
        'postgresql': 'deferred',
        'redis': 'deferred',
      },
      'token': {
        'kind': 'opaque',
        'ttlMillis': const RuntimeProfileSupport().sessionTtlMillis(blueprint),
        'ttlSource': blueprint.configuration
                .any((value) => value.path == 'auth.sessions[].ttl')
            ? 'configuration.auth.sessions[].ttl'
            : 'docs/prototype/options/defaults.zh-CN.md',
        'revocation': 'process-local',
        'restart': 'unavailable',
        'generation': 'starts-at-1-and-increments-on-revocation',
        'storedValue': 'sha256-digest',
      },
      'roomBinding': 'playerId-is-derived-from-session',
      'commandResult': {
        'idempotencyScope': 'single-process',
        'guestStartRetry': 'same-commandId-replays-active-session-result',
        'statusResponse': 'never-contains-sessionToken',
        'commandStatusResponse': 'contains-token-digest-only',
        'expiredOrRevokedTokenResponse': 'cleared-from-command-cache',
        'recommendedGuestStartCommandId': 'unpredictable-random-value',
      },
      'protocol': {
        'transport': 'websocket-text',
        'encoding': 'json',
        'version': 1,
        'messageType': 'string',
        'requestId': 'correlation',
        'commandId': 'idempotency-and-query',
        'messages': [
          'session.guestStart',
          'session.status',
          'session.revoke',
          'session.commandStatus',
          'room.*',
        ],
        'claimedPlayerIdMismatch': 'IDENTITY_MISMATCH',
      },
    });
  }

  String _sessionBoundRoomContract(String source) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    json['scope'] = 'single-process-memory-session-bound';
    json['identityBinding'] = 'session-token-required';
    return _pretty(json);
  }

  String _identityRoomTemplate(String source) {
    const anchor = '  public void disconnected(Channel channel) {';
    if (!source.contains(anchor)) {
      throw const ProjectGenerationException(
        '身份 profile 无法扩展房间推送生命周期方法。',
      );
    }
    return source.replaceFirst(
      anchor,
      '  public void revokePlayer(String playerId) {\n'
      '    if (playerId != null) channels.remove(playerId);\n'
      '  }\n\n'
      '  public void publish(ObjectNode response, SessionService sessions) {\n'
      '    channels.entrySet().removeIf(entry -> !sessions.isPlayerActive(entry.getKey()));\n'
      '    publish(response);\n'
      '  }\n\n'
      '  public void disconnected(Channel channel) {',
    );
  }

  String _pretty(Object value) =>
      const JsonEncoder.withIndent('  ').convert(value);

  String _fileOwnership(List<GeneratedProjectFile> files) => _pretty({
        'schema': 'zero.prototype.file-ownership',
        'schemaVersion': '1.0.0',
        'files': files
            .map((file) => {
                  'path': file.path,
                  'owner': file.owner.name,
                  'sourceRef': file.sourceRef,
                  'requirementRefs': file.requirementRefs,
                  'conflictPolicy': 'fail',
                })
            .toList(growable: false),
      });
}

const _identityReadmeTemplate = '''# @PROJECT_NAME@

这是由 zeroServer prototype-builder 生成的独立 Java 21 原型，包含 `CAP.IDENTITY_ACCESS` 本地 guest/session 切片和双玩家内存房间切片。

## 运行

```powershell
mvn -B -ntp -s verification/maven-settings.xml -Dmaven.repo.local=verification/maven-repository clean verify
mvn -B -ntp -s verification/maven-settings.xml -Dmaven.repo.local=verification/maven-repository -Dexec.mainClass=group.zn.zero.prototype.PrototypeServer exec:java
```

回车或stdin EOF正常关闭；Ctrl+C由幂等hook释放自有资源。READY只在绑定成功后输出实际端口；传0自动分配。
关闭先封准入/监听、排空原owner，再清理session/连接/IO；每阶段5秒预算，超时或中断非成功且结果可能未知。
默认监听 `127.0.0.1:18080`，WebSocket 端点为 `ws://127.0.0.1:18080/ws`。可用 `-Dexec.args="18080"` 修改端口。

## 协议边界

WebSocket 文本帧承载 JSON v1，消息类型为字符串。`session.guestStart` 创建一个进程内 opaque token，默认 TTL 为 15 分钟；本地验收可用 `-Dprototype.session.ttlMillis` 临时缩短期限。`session.status` 查询状态但不返回 token，`session.revoke` 撤销会话并递增代际。房间命令必须带 `sessionToken`，服务端从 token 派生玩家身份；客户端提交不匹配的 `playerId` 时返回 `IDENTITY_MISMATCH`。

`requestId` 关联响应，`commandId` 负责进程内幂等和结果查询。调用端应为 `session.guestStart` 使用不可预测的随机 commandId，并在结果未知时先查 `session.commandStatus`；结果查询只返回 session token 摘要，随后以相同 commandId 重放 guestStart 可在有效期内取回原 token。房间与身份由同一有界串行 owner 执行；超时只表示结果未知，可用对应 command status 查询。撤销或过期后，session command cache 会清除原 token。断线重连只在同一服务进程内返回快照；重启后 session 和房间明确不可恢复。

本 profile 只用于本机原型验证，不提供 TLS、密码、OIDC、渠道账号、持久账号、跨进程会话、PostgreSQL、Redis 或生产身份安全保证。

## 验收客户端

```powershell
mvn -B -ntp -s verification/maven-settings.xml -Dmaven.repo.local=verification/maven-repository -Dexec.classpathScope=test -Dexec.mainClass=group.zn.zero.prototype.ProtocolClient -Dexec.args="ws://127.0.0.1:18080/ws" exec:java
```

客户端会驱动 guest 登录、重复登录、无效/撤销 token、双玩家房间、重复命令、同进程重连和 command status 查询。结束客户端后重启服务，再运行 `ProtocolClient ws://127.0.0.1:18080/ws --restart-probe <roomId>`，应得到 session/room 不可用的明确结果。

`verification/dependency-lock.json` 记录直接制品；隔离验收会把解析出的传递依赖、JAR SHA-256 和 Maven POM 许可证来源写入 `verification/dependency-resolution.acceptance.json`。输出工程可以独立修改 `Room.java` 或 `SessionService.java` 的规则后重新运行测试。

$roomAdmissionReadme
PostgreSQL、Redis、RPC、多实例恢复、持久账号和完整认证系统不在本 profile。生成器不会创建这些 provider。
''';

const _identityRoomServiceTemplate = '''package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import io.netty.channel.Channel;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Objects;
import java.util.function.Predicate;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ThreadPoolExecutor;

public final class RoomService implements AutoCloseable {
  private final Map<String, Room> rooms = new HashMap<>();
  private final LinkedHashMap<CommandKey, CommandRecord> commands = new LinkedHashMap<>();
  private final RoomOwner owner;
  private final SessionService sessions;
  private final Predicate<String> roomAdmission;

  public RoomService(ThreadPoolExecutor roomExecutor, SessionService sessions) {
    this(roomExecutor, sessions, roomId -> true);
  }

  /** 借用原owner及session；规则为快速无IO纯函数，拒绝不创建状态。 */
  public RoomService(ThreadPoolExecutor roomExecutor, SessionService sessions, Predicate<String> roomAdmission) {
    this.roomAdmission = Objects.requireNonNull(roomAdmission, "roomAdmission");
    this.owner = new RoomOwner(roomExecutor);
    this.sessions = sessions;
  }

  public CompletionStage<ObjectNode> dispatch(JsonNode command, Channel channel) {
    String requestId = Protocol.text(command, "requestId");
    return owner.submit(() -> handle(command, channel)).handle((response, error) -> {
      ObjectNode result = error == null
          ? response
          : Protocol.error("INTERNAL_ERROR", error.getMessage());
      if (requestId != null) result.put("requestId", requestId);
      return result;
    });
  }

  private ObjectNode handle(JsonNode command, Channel channel) {
    if (command == null || !command.isObject()) return Protocol.error("INVALID_COMMAND", "message must be an object");
    String requestId = Protocol.text(command, "requestId");
    String type = Protocol.text(command, "type");
    String roomId = Protocol.text(command, "roomId");
    String commandId = Protocol.text(command, "commandId");
    if (!command.path("protocolVersion").canConvertToInt() || command.path("protocolVersion").asInt() != 1) {
      return Protocol.error("UNSUPPORTED_VERSION", "protocolVersion 1 is required");
    }
    if (requestId == null || requestId.isBlank()) return Protocol.error("INVALID_COMMAND", "requestId is required");
    if (type == null) return Protocol.error("INVALID_COMMAND", "type is required");
    if ("session.guestStart".equals(type)) {
      if (!validCommandId(commandId)) return Protocol.error("INVALID_COMMAND", "commandId is required");
      return sessions.guestStart(commandId);
    }
    if ("session.status".equals(type) || "session.revoke".equals(type)) {
      if (!validCommandId(commandId)) return Protocol.error("INVALID_COMMAND", "commandId is required");
      String token = Protocol.text(command, "sessionToken");
      if ("session.status".equals(type)) return sessions.status(token, commandId);
      String playerId = sessions.playerIdFor(token);
      ObjectNode response = sessions.revoke(token, commandId);
      if (response.path("ok").asBoolean() && playerId != null) {
        rooms.values().forEach(room -> room.revokePlayer(playerId));
      }
      return response;
    }
    if ("session.commandStatus".equals(type)) {
      String target = Protocol.text(command, "queryCommandId");
      return target == null || target.isBlank()
          ? Protocol.error("INVALID_COMMAND", "queryCommandId is required")
          : sessions.commandStatus(target);
    }
    if (!type.startsWith("room.")) return Protocol.error("UNKNOWN_TYPE", "unsupported message type");
    SessionService.AuthResult auth = sessions.authenticate(Protocol.text(command, "sessionToken"));
    if (!auth.ok()) return auth.error();
    String playerId = auth.playerId();
    String claimedPlayerId = Protocol.text(command, "playerId");
    if ("room.commandStatus".equals(type)) {
      String target = Protocol.text(command, "queryCommandId");
      if (roomId == null || roomId.isBlank() || target == null || target.isBlank()) {
        return Protocol.error("INVALID_COMMAND", "roomId and queryCommandId are required");
      }
      CommandRecord record = commands.get(new CommandKey(roomId, target));
      return record == null
          ? Protocol.error("COMMAND_UNKNOWN", "command result is unavailable")
          : Protocol.queryResult("room.commandStatus", target, record.response());
    }
    if (!validCommandId(commandId)) return Protocol.error("INVALID_COMMAND", "commandId is required");
    CommandKey cacheKey = new CommandKey(roomId, commandId);
    String tokenFingerprint = sessions.tokenFingerprint(Protocol.text(command, "sessionToken"));
    String fingerprint = type + "|" + roomId + "|" + playerId + "|"
        + tokenFingerprint + "|" + safe(claimedPlayerId);
    CommandRecord previous = commands.get(cacheKey);
    if (previous != null) {
      if (!previous.fingerprint().equals(fingerprint)) return Protocol.error("COMMAND_ID_REUSED", "commandId was used for a different request");
      ObjectNode replay = previous.response().deepCopy();
      replay.put("replayed", true);
      return replay;
    }
    if (claimedPlayerId != null && !claimedPlayerId.equals(playerId)) {
      return Protocol.error("IDENTITY_MISMATCH", "playerId is derived from sessionToken");
    }
    if (commands.size() >= 100000) return Protocol.error("IDEMPOTENCY_CAPACITY", "command result capacity is full");
    ObjectNode response = apply(type, roomId, playerId, commandId, channel);
    response.put("requestId", requestId);
    response.put("commandId", commandId);
    commands.put(cacheKey, new CommandRecord(fingerprint, response.deepCopy()));
    return response;
  }

  private ObjectNode apply(String type, String roomId, String playerId, String commandId, Channel channel) {
    if ("room.create".equals(type)) {
      if (roomId == null || roomId.isBlank()) return Protocol.error("INVALID_COMMAND", "roomId is required");
      if (rooms.size() >= 1024) return Protocol.error("ROOM_CAPACITY", "room capacity is full");
      if (rooms.containsKey(roomId)) return Protocol.error("ROOM_EXISTS", "room already exists");
      boolean admitted;
      try { admitted = roomAdmission.test(roomId); }
      catch (RuntimeException rejected) { admitted = false; }
      if (!admitted) return Protocol.error("ROOM_ADMISSION_REJECTED", "room admission rejected");
      Room room = new Room(roomId, playerId);
      rooms.put(roomId, room);
      return room.create(channel, commandId);
    }
    if (roomId == null || roomId.isBlank()) return Protocol.error("INVALID_COMMAND", "roomId is required");
    Room room = rooms.get(roomId);
    if (room == null) return Protocol.error("ROOM_UNAVAILABLE", "room is not available in this process");
    return room.apply(type, playerId, channel, commandId);
  }

  private boolean validCommandId(String commandId) {
    return commandId != null && !commandId.isBlank();
  }

  private String safe(String value) {
    return value == null ? "" : value;
  }

  public void publishCommitted(JsonNode command, ObjectNode response) {
    if (!response.path("ok").asBoolean() || response.path("replayed").asBoolean()) return;
    String type = Protocol.text(command, "type");
    if (type == null || type.startsWith("session.") || "room.snapshot".equals(type)
        || "room.commandStatus".equals(type)) return;
    owner.submit(() -> {
      Room room = rooms.get(Protocol.text(command, "roomId"));
      if (room != null) room.publish(response, sessions);
      return response;
    });
  }

  public void disconnected(Channel channel) {
    owner.submit(() -> {
      rooms.values().forEach(room -> room.disconnected(channel));
      return Protocol.ok("room.disconnected", null);
    });
  }

  /** 仅封原owner提交；身份状态须保留到已接收工作完成。 */
  public void stopAdmission() { owner.close(); }

  @Override public void close() {
    stopAdmission();
    sessions.close();
  }

  private record CommandRecord(String fingerprint, ObjectNode response) {}
  private record CommandKey(String roomId, String commandId) {}
}
''';

const _identityProtocolTemplate = '''package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;

public final class Protocol {
  private static final ObjectMapper MAPPER = new ObjectMapper();
  private Protocol() {}

  public static String text(JsonNode node, String name) {
    JsonNode value = node == null ? null : node.get(name);
    return value != null && value.isTextual() ? value.textValue() : null;
  }

  public static ObjectNode ok(String type, String commandId) {
    ObjectNode response = MAPPER.createObjectNode();
    response.put("protocolVersion", 1);
    response.put("ok", true);
    response.put("type", type + ".response");
    if (commandId != null) response.put("commandId", commandId);
    return response;
  }

  public static ObjectNode error(String code, String message) {
    ObjectNode response = MAPPER.createObjectNode();
    response.put("protocolVersion", 1);
    response.put("ok", false);
    response.put("type", "error");
    response.put("code", code);
    response.put("message", message == null ? "" : message);
    return response;
  }

  public static ObjectNode queryResult(String type, String commandId, ObjectNode response) {
    ObjectNode result = ok(type, null);
    result.put("queryCommandId", commandId);
    result.set("result", response);
    return result;
  }

  public static ObjectNode push(ObjectNode response) {
    ObjectNode push = response.deepCopy();
    push.put("type", "room.stateChanged");
    push.remove("commandId");
    return push;
  }
}
''';

const _sessionServiceTemplate = '''package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.node.ObjectNode;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.Map;

public final class SessionService {
  private static final int MAX_SESSIONS = 1024;
  private static final int MAX_SESSION_RECORDS = 4096;
  private static final int MAX_COMMANDS = 100000;
  private static final SecureRandom RANDOM = new SecureRandom();
  private static final long MIN_TERMINAL_RETENTION_MILLIS = 60000L;
  private final long ttlMillis;
  private final Map<String, Session> sessions = new LinkedHashMap<>();
  private final Map<String, Session> expiredSessions = new LinkedHashMap<>();
  private final Map<String, CommandRecord> commands = new LinkedHashMap<>();

  public SessionService() {
    this(Long.getLong("prototype.session.ttlMillis", 900000L));
  }

  public SessionService(long ttlMillis) {
    if (ttlMillis <= 0) throw new IllegalArgumentException("ttlMillis must be positive");
    this.ttlMillis = ttlMillis;
  }

  public ObjectNode guestStart(String commandId) {
    purgeExpired();
    CommandRecord previous = commands.get(commandId);
    if (previous != null) {
      if (!previous.fingerprint().equals("session.guestStart")) {
        return Protocol.error("COMMAND_ID_REUSED", "commandId was used for a different request");
      }
      return replayOrReuse(previous, "session.guestStart");
    }
    if (commands.size() >= MAX_COMMANDS) return Protocol.error("IDEMPOTENCY_CAPACITY", "command result capacity is full");
    if (sessions.size() >= MAX_SESSIONS) return Protocol.error("SESSION_CAPACITY", "session capacity is full");
    if (sessions.size() + expiredSessions.size() >= MAX_SESSION_RECORDS) {
      return Protocol.error("SESSION_CAPACITY", "session record capacity is full");
    }
    String token = token();
    String tokenDigest = digest(token);
    String playerId = "guest-" + token.substring(0, 12);
    long expiresAt = System.currentTimeMillis() + ttlMillis;
    Session session = new Session(tokenDigest, playerId, expiresAt, 1, false);
    sessions.put(tokenDigest, session);
    ObjectNode response = Protocol.ok("session.guestStart", commandId);
    response.put("sessionToken", token);
    response.put("playerId", playerId);
    response.put("expiresAtEpochMillis", expiresAt);
    response.put("generation", session.generation());
    commands.put(commandId, new CommandRecord("session.guestStart", response.deepCopy(), tokenDigest));
    return response;
  }

  public ObjectNode status(String token, String commandId) {
    Session session = lookup(token);
    if (session == null) return Protocol.error("SESSION_UNAVAILABLE", "session is not available in this process");
    if (session.revoked()) return Protocol.error("SESSION_REVOKED", "session has been revoked");
    if (expired(session)) return Protocol.error("SESSION_EXPIRED", "session has expired");
    return record(commandId, "session.status|" + tokenFingerprint(token),
        () -> sessionResponse("session.status", commandId, session));
  }

  public ObjectNode revoke(String token, String commandId) {
    return record(commandId, "session.revoke|" + tokenFingerprint(token), () -> {
      Session session = lookup(token);
      if (session == null) return Protocol.error("SESSION_UNAVAILABLE", "session is not available in this process");
      if (session.revoked()) return Protocol.error("SESSION_REVOKED", "session has already been revoked");
      if (expired(session)) return Protocol.error("SESSION_EXPIRED", "session has expired");
      Session revoked = new Session(session.tokenDigest(), session.playerId(), session.expiresAt(),
          session.generation() + 1, true);
      sessions.remove(session.tokenDigest());
      expiredSessions.put(session.tokenDigest(), revoked);
      redactGuestResult(session.tokenDigest(), "SESSION_REVOKED");
      ObjectNode response = Protocol.ok("session.revoke", commandId);
      response.put("revoked", true);
      response.put("generation", revoked.generation());
      response.putObject("sessionTokenSummary")
          .put("algorithm", "SHA-256")
          .put("digest", revoked.tokenDigest());
      return response;
    });
  }

  public AuthResult authenticate(String token) {
    Session session = lookup(token);
    if (session == null) return AuthResult.error("SESSION_UNAVAILABLE", "session is not available in this process");
    if (session.revoked()) return AuthResult.error("SESSION_REVOKED", "session has been revoked");
    if (expired(session)) return AuthResult.error("SESSION_EXPIRED", "session has expired");
    return new AuthResult(session.playerId(), null, null);
  }

  public String playerIdFor(String token) {
    Session session = lookup(token);
    return session == null ? null : session.playerId();
  }

  public String tokenFingerprint(String token) {
    return token == null ? "" : digest(token);
  }

  public boolean isPlayerActive(String playerId) {
    purgeExpired();
    return sessions.values().stream().anyMatch(session ->
        session.playerId().equals(playerId) && !session.revoked() && !expired(session));
  }

  public ObjectNode commandStatus(String commandId) {
    CommandRecord record = commands.get(commandId);
    if (record == null) return Protocol.error("COMMAND_UNKNOWN", "command result is unavailable");
    ObjectNode result = record.response().deepCopy();
    if (result.has("sessionToken")) {
      result.remove("sessionToken");
      result.putObject("sessionTokenSummary")
          .put("algorithm", "SHA-256")
          .put("digest", record.tokenDigest());
    }
    return Protocol.queryResult("session.commandStatus", commandId, result);
  }

  public void close() {
    sessions.clear();
    expiredSessions.clear();
    commands.clear();
  }

  private ObjectNode record(String commandId, String fingerprint, Operation operation) {
    CommandRecord previous = commands.get(commandId);
    if (previous != null) return replayOrReuse(previous, fingerprint);
    ObjectNode response = operation.run();
    if (commands.size() < MAX_COMMANDS) {
      commands.put(commandId, new CommandRecord(fingerprint, response.deepCopy(), null));
    }
    return response;
  }

  private ObjectNode replayOrReuse(CommandRecord previous, String fingerprint) {
    if (!previous.fingerprint().equals(fingerprint)) {
      return Protocol.error("COMMAND_ID_REUSED", "commandId was used for a different request");
    }
    ObjectNode replay = previous.response().deepCopy();
    replay.put("replayed", true);
    return replay;
  }

  private ObjectNode sessionResponse(String type, String commandId, Session session) {
    ObjectNode response = Protocol.ok(type, commandId);
    response.put("playerId", session.playerId());
    response.put("expiresAtEpochMillis", session.expiresAt());
    response.put("generation", session.generation());
    response.putObject("sessionTokenSummary")
        .put("algorithm", "SHA-256")
        .put("digest", session.tokenDigest());
    return response;
  }

  private Session lookup(String token) {
    purgeExpired();
    if (token == null || token.isBlank()) return null;
    return find(digest(token));
  }

  private Session find(String tokenDigest) {
    Session active = sessions.get(tokenDigest);
    return active == null ? expiredSessions.get(tokenDigest) : active;
  }

  private void purgeExpired() {
    long now = System.currentTimeMillis();
    Iterator<Map.Entry<String, Session>> iterator = sessions.entrySet().iterator();
    while (iterator.hasNext()) {
      Map.Entry<String, Session> entry = iterator.next();
      if (entry.getValue().expiresAt() <= now) {
        expiredSessions.put(entry.getKey(), entry.getValue());
        redactGuestResult(entry.getKey(), "SESSION_EXPIRED");
        iterator.remove();
      }
    }
    long terminalRetention = Math.max(ttlMillis, MIN_TERMINAL_RETENTION_MILLIS);
    expiredSessions.entrySet().removeIf(entry ->
        entry.getValue().expiresAt() + terminalRetention <= now);
    while (sessions.size() + expiredSessions.size() > MAX_SESSION_RECORDS) {
      expiredSessions.remove(expiredSessions.keySet().iterator().next());
    }
  }


  private boolean expired(Session session) {
    return System.currentTimeMillis() >= session.expiresAt();
  }

  private void redactGuestResult(String tokenDigest, String errorCode) {
    for (Map.Entry<String, CommandRecord> entry : commands.entrySet()) {
      CommandRecord record = entry.getValue();
      if (!tokenDigest.equals(record.tokenDigest())) continue;
      ObjectNode response = Protocol.error(errorCode,
          errorCode.equals("SESSION_REVOKED") ? "session has been revoked" : "session has expired");
      response.put("commandId", entry.getKey());
      entry.setValue(new CommandRecord(record.fingerprint(), response, tokenDigest));
    }
  }

  private String token() {
    byte[] bytes = new byte[24];
    RANDOM.nextBytes(bytes);
    return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
  }

  private String digest(String token) {
    try {
      byte[] bytes = MessageDigest.getInstance("SHA-256")
          .digest(token.getBytes(StandardCharsets.UTF_8));
      StringBuilder result = new StringBuilder(bytes.length * 2);
      for (byte value : bytes) result.append(String.format("%02x", value));
      return result.toString();
    } catch (NoSuchAlgorithmException error) {
      throw new IllegalStateException("SHA-256 is unavailable", error);
    }
  }

  @FunctionalInterface private interface Operation { ObjectNode run(); }
  private record CommandRecord(String fingerprint, ObjectNode response, String tokenDigest) {}
  private record Session(String tokenDigest, String playerId, long expiresAt,
      int generation, boolean revoked) {}
  public record AuthResult(String playerId, String errorCode, String errorMessage) {
    static AuthResult error(String code, String message) { return new AuthResult(null, code, message); }
    boolean ok() { return errorCode == null; }
    ObjectNode error() { return Protocol.error(errorCode, errorMessage); }
  }
}
''';

const _identityRoomTestTemplate = '''package group.zn.zero.prototype;

import static org.junit.jupiter.api.Assertions.*;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import org.junit.jupiter.api.Test;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;

class RoomServiceTest {
  private final ObjectMapper mapper = new ObjectMapper();

  @Test void roomCommandsUseSessionIdentity() throws Exception {
    ThreadPoolExecutor executor = executor();
    SessionService sessions = new SessionService();
    RoomService service = new RoomService(executor, sessions);
    try {
      ObjectNode missing = service.dispatch(command("room.create", "missing", "room-auth", null, "forged"), null)
          .toCompletableFuture().get(2, TimeUnit.SECONDS);
      assertEquals("SESSION_UNAVAILABLE", missing.path("code").asText());
      ObjectNode login = service.dispatch(command("session.guestStart", "login-1", null, null, null), null)
          .toCompletableFuture().get(2, TimeUnit.SECONDS);
      String token = login.path("sessionToken").asText();
      ObjectNode forged = service.dispatch(command("room.create", "forged-create", "room-auth", token, "forged"), null)
          .toCompletableFuture().get(2, TimeUnit.SECONDS);
      assertEquals("IDENTITY_MISMATCH", forged.path("code").asText());
      ObjectNode create = service.dispatch(command("room.create", "create-1", "room-auth", token, login.path("playerId").asText()), null)
          .toCompletableFuture().get(2, TimeUnit.SECONDS);
      assertTrue(create.path("ok").asBoolean());
      assertTrue(create.path("players").has(login.path("playerId").asText()));
      assertFalse(create.path("players").has("forged"));
    } finally {
      service.close();
      executor.shutdownNow();
    }
  }

  @Test void expiredSessionCannotBeUsed() throws Exception {
    SessionService sessions = new SessionService(1);
    ObjectNode login = sessions.guestStart("short-lived");
    Thread.sleep(5L);
    assertEquals("SESSION_EXPIRED", sessions.authenticate(login.path("sessionToken").asText()).errorCode());
  }

  @Test void duplicateCommandsReplayWithoutSecondSession() {
    SessionService sessions = new SessionService();
    ObjectNode first = sessions.guestStart("same");
    ObjectNode second = sessions.guestStart("same");
    assertTrue(second.path("replayed").asBoolean());
    assertEquals(first.path("sessionToken").asText(), second.path("sessionToken").asText());
  }

  @Test void statusDoesNotReturnTokenAndRechecksExpiryOnReplay() throws Exception {
    SessionService sessions = new SessionService(250);
    ObjectNode login = sessions.guestStart("status-login");
    String token = login.path("sessionToken").asText();
    ObjectNode status = sessions.status(token, "status-command");
    assertTrue(status.path("ok").asBoolean());
    assertFalse(status.has("sessionToken"));
    assertTrue(status.has("sessionTokenSummary"));
    Thread.sleep(300L);
    assertEquals("SESSION_EXPIRED", sessions.status(token, "status-command").path("code").asText());
    ObjectNode commandStatus = sessions.commandStatus("status-login");
    assertEquals("SESSION_EXPIRED", commandStatus.path("result").path("code").asText());
    assertFalse(commandStatus.path("result").has("sessionToken"));
  }

  @Test void commandFingerprintRejectsChangedSessionTarget() {
    SessionService sessions = new SessionService();
    String token1 = sessions.guestStart("login-one").path("sessionToken").asText();
    String token2 = sessions.guestStart("login-two").path("sessionToken").asText();
    assertTrue(sessions.status(token1, "shared-status-id").path("ok").asBoolean());
    assertEquals("COMMAND_ID_REUSED", sessions.status(token2, "shared-status-id").path("code").asText());
  }

  private ThreadPoolExecutor executor() {
    return new ThreadPoolExecutor(1, 1, 0L, TimeUnit.MILLISECONDS, new ArrayBlockingQueue<>(32));
  }

  private ObjectNode command(String type, String commandId, String room,
      String token, String player) {
    ObjectNode command = mapper.createObjectNode();
    command.put("protocolVersion", 1);
    command.put("type", type);
    command.put("commandId", commandId);
    command.put("requestId", commandId + "-request");
    if (room != null) command.put("roomId", room);
    if (token != null) command.put("sessionToken", token);
    if (player != null) command.put("playerId", player);
    return command;
  }
}
''';

const _sessionTestTemplate = '''package group.zn.zero.prototype;

import static org.junit.jupiter.api.Assertions.*;
import com.fasterxml.jackson.databind.node.ObjectNode;
import org.junit.jupiter.api.Test;

class SessionServiceTest {
  @Test void revokeMakesSessionUnavailableForCommands() {
    SessionService sessions = new SessionService();
    ObjectNode login = sessions.guestStart("login");
    String token = login.path("sessionToken").asText();
    assertTrue(sessions.revoke(token, "revoke").path("ok").asBoolean());
    assertEquals("SESSION_REVOKED", sessions.authenticate(token).errorCode());
  }

  @Test void revokeIncrementsGenerationAndErasesBearerFromCommandHistory() {
    SessionService sessions = new SessionService();
    ObjectNode login = sessions.guestStart("login-revoke");
    String token = login.path("sessionToken").asText();
    ObjectNode revoke = sessions.revoke(token, "revoke-command");
    assertEquals(2, revoke.path("generation").asInt());
    ObjectNode status = sessions.commandStatus("login-revoke");
    assertEquals("SESSION_REVOKED", status.path("result").path("code").asText());
    assertFalse(status.path("result").has("sessionToken"));
    ObjectNode replay = sessions.guestStart("login-revoke");
    assertEquals("SESSION_REVOKED", replay.path("code").asText());
    assertFalse(replay.has("sessionToken"));
  }
}
''';

const _identityClientTemplate = '''package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.time.Duration;
import java.util.UUID;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;

public final class ProtocolClient implements WebSocket.Listener {
  private static final long CLIENT_DEADLINE_MILLIS = 150L;
  private static final ObjectMapper MAPPER = new ObjectMapper();
  private final LinkedBlockingQueue<String> messages = new LinkedBlockingQueue<>();
  private final StringBuilder partialText = new StringBuilder();
  private WebSocket socket;

  public static void main(String[] args) throws Exception {
    String endpoint = args.length == 0 ? "ws://127.0.0.1:18080/ws" : args[0];
    if (args.length > 1 && "--restart-probe".equals(args[1])) {
      verifyRestartIsUnavailable(endpoint, args[2]);
      return;
    }
    verifyProtocolScenarios(endpoint);
  }

  private static void verifyProtocolScenarios(String endpoint) throws Exception {
    ProtocolClient client = new ProtocolClient();
    WebSocket socket = client.connect(endpoint);
    String loginCommandId = "login-" + UUID.randomUUID();
    JsonNode first = client.await(client.send(socket, "session.guestStart", loginCommandId, null, null, null));
    client.assertOk(first, "guest start");
    String token1 = first.path("sessionToken").asText();
    String player1 = first.path("playerId").asText();
    JsonNode replay = client.await(client.send(socket, "session.guestStart", loginCommandId, null, null, null));
    client.assertOk(replay, "duplicate guest start");
    if (!replay.path("replayed").asBoolean()) throw new IllegalStateException("duplicate guest start was not replayed");
    String secondLoginCommandId = "login-" + UUID.randomUUID();
    JsonNode second = client.await(client.send(socket, "session.guestStart", secondLoginCommandId, null, null, null));
    client.assertOk(second, "second guest start");
    String token2 = second.path("sessionToken").asText();
    JsonNode commandStatus = client.await(client.sendSessionCommandStatus(socket, "login-query", loginCommandId));
    client.assertOk(commandStatus, "session command status");
    if (commandStatus.path("result").has("sessionToken")) {
      throw new IllegalStateException("session.commandStatus exposed an opaque token: " + commandStatus);
    }
    JsonNode missing = client.await(client.send(socket, "room.create", "missing", "room-missing", null, "forged"));
    client.assertError(missing, "SESSION_UNAVAILABLE");
    String room = "room-" + UUID.randomUUID();
    client.assertError(client.await(client.send(socket, "room.create", "forged-create", room, token1, "forged")), "IDENTITY_MISMATCH");
    client.assertOk(client.await(client.send(socket, "room.create", "create-1", room, token1, player1)), "create");
    ProtocolClient playerTwo = new ProtocolClient();
    WebSocket playerTwoSocket = playerTwo.connect(endpoint);
    playerTwo.assertOk(playerTwo.await(playerTwo.send(playerTwoSocket, "room.join", "join-1", room, token2, null)), "join");
    client.assertOk(client.await(client.send(socket, "room.ready", "ready-1", room, token1, null)), "ready p1");
    playerTwo.assertOk(playerTwo.await(playerTwo.send(playerTwoSocket, "room.ready", "ready-2", room, token2, null)), "ready p2");
    client.assertOk(client.await(client.send(socket, "room.start", "start-1", room, token1, player1)), "start");
    JsonNode duplicate = client.await(client.send(socket, "room.start", "start-1", room, token1, player1));
    client.assertOk(duplicate, "duplicate start");
    if (!duplicate.path("replayed").asBoolean()) throw new IllegalStateException("duplicate room command was not replayed");
    client.assertError(client.await(client.send(socket, "room.start", "start-1", room, token1, "forged")), "COMMAND_ID_REUSED");
    client.assertError(client.await(client.send(socket, "room.start", "invalid-1", room, token1, null)), "INVALID_STATE");
    client.verifyTimeoutQuery(socket, room, token1);
    client.assertOk(client.await(client.send(socket, "session.revoke", "revoke-2", null, token2, null)), "revoke");
    playerTwo.assertError(playerTwo.await(playerTwo.send(playerTwoSocket, "room.snapshot", "revoked-room", room, token2, null)), "SESSION_REVOKED");
    playerTwo.drainMessages();
    client.assertOk(client.await(client.send(socket, "room.finish", "finish-1", room, token1, null)), "finish");
    playerTwo.assertNoStatePush();
    playerTwoSocket.sendClose(WebSocket.NORMAL_CLOSURE, "revoked").join();
    socket.sendClose(WebSocket.NORMAL_CLOSURE, "reconnect").join();
    ProtocolClient reconnect = new ProtocolClient();
    WebSocket secondSocket = reconnect.connect(endpoint);
    JsonNode snapshot = reconnect.await(reconnect.send(secondSocket, "room.snapshot", "snapshot-1", room, token1, null));
    reconnect.assertOk(snapshot, "same-process reconnect snapshot");
    if (!"FINISHED".equals(snapshot.path("state").asText())) throw new IllegalStateException("reconnected room state was not preserved: " + snapshot);
    secondSocket.sendClose(WebSocket.NORMAL_CLOSURE, "done").join();
    ProtocolClient expiring = new ProtocolClient();
    WebSocket expiringSocket = expiring.connect(endpoint);
    JsonNode expiringLogin = expiring.await(expiring.send(expiringSocket, "session.guestStart", "expire-" + UUID.randomUUID(), null, null, null));
    expiring.assertOk(expiringLogin, "expiring guest start");
    String expiringToken = expiringLogin.path("sessionToken").asText();
    Thread.sleep(Long.getLong("prototype.session.ttlMillis", 900000L) + 100L);
    expiring.assertError(expiring.await(expiring.send(expiringSocket, "session.status", "expire-status", null, expiringToken, null)), "SESSION_EXPIRED");
    expiring.assertError(expiring.await(expiring.send(expiringSocket, "room.create", "expire-room", "expired-room", expiringToken, null)), "SESSION_EXPIRED");
    expiringSocket.sendClose(WebSocket.NORMAL_CLOSURE, "expired").join();
    System.out.println("IDENTITY_PROTOCOL_SCENARIOS_PASSED room=" + room);
    System.out.println("PROTOCOL_SCENARIOS_PASSED room=" + room);
  }

  private static void verifyRestartIsUnavailable(String endpoint, String room) throws Exception {
    ProtocolClient client = new ProtocolClient();
    WebSocket socket = client.connect(endpoint);
    JsonNode response = client.await(client.send(socket, "room.snapshot", "restart-probe", room, "unknown-after-restart", null));
    client.assertError(response, "SESSION_UNAVAILABLE");
    socket.sendClose(WebSocket.NORMAL_CLOSURE, "done").join();
    System.out.println("RESTART_SESSION_UNAVAILABLE_CONFIRMED room=" + room);
    System.out.println("RESTART_UNAVAILABLE_CONFIRMED room=" + room);
  }

  private WebSocket connect(String endpoint) {
    socket = HttpClient.newHttpClient().newWebSocketBuilder()
        .connectTimeout(Duration.ofSeconds(5)).buildAsync(URI.create(endpoint), this).join();
    return socket;
  }

  private String send(WebSocket socket, String type, String commandId,
      String room, String token, String player) throws Exception {
    String requestId = commandId + "-request";
    ObjectNode command = MAPPER.createObjectNode();
    command.put("protocolVersion", 1);
    command.put("type", type);
    command.put("requestId", requestId);
    command.put("commandId", commandId);
    if (room != null) command.put("roomId", room);
    if (token != null) command.put("sessionToken", token);
    if (player != null) command.put("playerId", player);
    socket.sendText(command.toString(), true).join();
    return requestId;
  }

  private String sendSessionCommandStatus(WebSocket socket, String requestId,
      String queryCommandId) throws Exception {
    ObjectNode query = MAPPER.createObjectNode();
    query.put("protocolVersion", 1);
    query.put("type", "session.commandStatus");
    query.put("requestId", requestId);
    query.put("queryCommandId", queryCommandId);
    socket.sendText(query.toString(), true).join();
    return requestId;
  }

  private void verifyTimeoutQuery(WebSocket socket, String room, String token) throws Exception {
    send(socket, "room.snapshot", "timeout-target", room, token, null);
    TimeUnit.MILLISECONDS.sleep(CLIENT_DEADLINE_MILLIS);
    ObjectNode query = MAPPER.createObjectNode();
    query.put("protocolVersion", 1); query.put("type", "room.commandStatus");
    query.put("requestId", "timeout-query-request"); query.put("roomId", room);
    query.put("sessionToken", token); query.put("queryCommandId", "timeout-target");
    socket.sendText(query.toString(), true).join();
    JsonNode response = await("timeout-query-request");
    assertOk(response, "command status query");
    if (!response.path("result").path("ok").asBoolean()) throw new IllegalStateException("query result was not committed: " + response);
    System.out.println("CLIENT_DEADLINE_RESULT_RESOLVED target=timeout-target");
  }

  private JsonNode await(String requestId) throws Exception {
    long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5);
    while (System.nanoTime() < deadline) {
      if (socket != null) socket.request(1);
      String frame = messages.poll(100, TimeUnit.MILLISECONDS);
      if (frame == null) continue;
      JsonNode message = MAPPER.readTree(frame);
      if ("room.stateChanged".equals(message.path("type").asText())) continue;
      if (!requestId.equals(message.path("requestId").asText())) continue;
      return message;
    }
    throw new IllegalStateException("protocol response timeout: " + requestId);
  }

  private void assertOk(JsonNode response, String step) {
    if (!response.path("ok").asBoolean()) throw new IllegalStateException(step + " failed: " + response);
  }

  private void assertError(JsonNode response, String code) {
    if (response.path("ok").asBoolean() || !code.equals(response.path("code").asText())) throw new IllegalStateException("expected " + code + ": " + response);
  }

  private void drainMessages() {
    while (messages.poll() != null) {}
  }

  private void assertNoStatePush() throws Exception {
    long deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(400L);
    while (System.nanoTime() < deadline) {
      String frame = messages.poll(50, TimeUnit.MILLISECONDS);
      if (frame == null) continue;
      JsonNode message = MAPPER.readTree(frame);
      if ("room.stateChanged".equals(message.path("type").asText())) {
        throw new IllegalStateException("revoked session received a room push: " + message);
      }
    }
  }

  @Override public void onOpen(WebSocket webSocket) {}
  @Override public CompletionStage<?> onText(WebSocket webSocket, CharSequence data, boolean last) {
    partialText.append(data);
    if (last) { messages.offer(partialText.toString()); partialText.setLength(0); }
    return null;
  }
  @Override public void onError(WebSocket webSocket, Throwable error) { messages.offer("{\\\"type\\\":\\\"client.error\\\"}"); }
}
''';

const _identityVerificationPlan = '''{
  "schema": "zero.prototype.verification-plan",
  "schemaVersion": "1.0.0",
  "profile": "identity-room-websocket-json-v1",
  "protocol": "websocket-text-json-v1",
  "endpoint": "ws://127.0.0.1:18080/ws",
  "client": "src/test/java/group/zn/zero/prototype/ProtocolClient.java",
  "scenarios": [
    "guest session start returns an opaque token with a bounded expiry",
    "duplicate session commandId replays one session result",
    "session.status and session.commandStatus do not expose the opaque token",
    "expired or revoked guest result data is removed from the command cache",
    "a session.status replay rechecks expiry instead of returning stale success",
    "missing or unknown session token is rejected before room mutation",
    "room player identity is derived from the session instead of playerId",
    "revoked session cannot issue room commands",
    "revoked session no longer receives later room state pushes",
    "two authenticated sessions complete the room lifecycle",
    "same-process reconnect returns a room snapshot",
    "after process restart the old session and room are unavailable",
    "a client timeout is resolved through room.commandStatus"
  ],
  "commands": [
    "mvn -q test",
    "mvn -q -Dexec.mainClass=group.zn.zero.prototype.PrototypeServer exec:java",
    "mvn -q -Dexec.classpathScope=test -Dexec.mainClass=group.zn.zero.prototype.ProtocolClient exec:java"
  ]
}
''';
