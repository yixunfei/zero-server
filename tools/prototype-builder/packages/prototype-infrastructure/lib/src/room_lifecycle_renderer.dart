import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'repository_source_snapshot.dart' show repositoryNettyVersion;
import 'room_server_java.dart';
import 'room_server_test_java.dart';
import 'room_admission_test_java.dart';

class FirstBatchProjectRenderer implements ProjectRendererPort {
  const FirstBatchProjectRenderer();

  @override
  GeneratedProject render(
    BlueprintDocument blueprint,
    CompositionPlan plan,
    CatalogSnapshot catalog,
  ) {
    final projectId = _javaIdentifier(blueprint.project.id);
    final files = <GeneratedProjectFile>[
      _file('pom.xml', _pom(projectId), 'provider.room.lifecycle.maven'),
      _file('README.md', _readme(blueprint.project.name),
          'provider.room.lifecycle.readme'),
      _file('.gitignore', _gitignore(), 'provider.room.lifecycle.gitignore'),
      _file('src/main/java/group/zn/zero/prototype/PrototypeServer.java',
          roomServerJava(identity: false), 'provider.room.lifecycle.server'),
      _file('src/main/java/group/zn/zero/prototype/RoomService.java',
          _roomService(), 'provider.room.lifecycle.room'),
      _file('src/main/java/group/zn/zero/prototype/RoomOwner.java',
          _roomOwner(), 'provider.room.lifecycle.owner'),
      _file('src/main/java/group/zn/zero/prototype/Protocol.java', _protocol(),
          'provider.room.lifecycle.protocol'),
      _file('src/main/java/group/zn/zero/prototype/Room.java', _room(),
          'provider.room.lifecycle.state'),
      _file('src/test/java/group/zn/zero/prototype/RoomServiceTest.java',
          _unitTest(), 'provider.room.lifecycle.unit-test'),
      _file('src/test/java/group/zn/zero/prototype/ProtocolClient.java',
          _protocolClient(), 'provider.room.lifecycle.protocol-client'),
      _file(
          'src/test/java/group/zn/zero/prototype/PrototypeServerLifecycleTest.java',
          roomServerTestJava(identity: false),
          'provider.room.lifecycle.server-test'),
      _file('src/test/java/group/zn/zero/prototype/RoomAdmissionTest.java',
          roomAdmissionTestJava(identity: false),
          'provider.room.lifecycle.admission-test'),
      _file('contracts/room-lifecycle.json', _contractJson(blueprint, plan),
          'contract.room-lifecycle'),
      _file('catalog/catalog-snapshot.json', CatalogCodec().encode(catalog),
          'catalog.snapshot'),
      _file('plans/blueprint.json', BlueprintCodec().encode(blueprint),
          'blueprint.input'),
      _file(
          'plans/composition.json', _pretty(plan.toJson()), 'composition.plan'),
      _file('reports/dependencies.json', _pretty(plan.dependencies.toJson()),
          'composition.dependencies'),
      _file(
          'reports/gaps.json',
          _pretty(plan.gaps.map((gap) => gap.toJson()).toList()),
          'composition.gaps'),
      _file('verification/minimal-protocol-client-plan.json',
          _verificationPlan(), 'generated.protocol-client-plan'),
      _file('verification/dependency-lock.json', _dependencyLock(),
          'generated.dependency-lock'),
      _file('verification/maven-settings.xml', _mavenSettings(),
          'generated.maven-repository-policy'),
    ];
    files.add(_file(
      'reports/file-ownership.json',
      _fileOwnership(files),
      'composition.file-ownership',
    ));
    return GeneratedProject(
      projectId: blueprint.project.id,
      profileId: 'room-lifecycle-websocket-json-v1',
      files: files,
    );
  }

  GeneratedProjectFile _file(String path, String contents, String sourceRef) =>
      GeneratedProjectFile(
          path: path, contents: contents, sourceRef: sourceRef);

  String _contractJson(BlueprintDocument blueprint, CompositionPlan plan) {
    final contract = plan.contracts.firstWhere(
      (item) => item.requirementRef == _roomRequirement(blueprint).id,
    );
    return _pretty({
      'capability': roomLifecycleCapabilityId,
      'contract': contract.toJson(),
      'scope': 'single-process-memory',
      'restart': 'unavailable',
      'protocol': {
        'transport': 'websocket-text',
        'encoding': 'json',
        'version': 1,
        'messageType': 'string',
        'requestId': 'correlation',
        'commandId': 'idempotency-and-query',
        'sync': 'response-after-state-change; asynchronous-push',
      },
    });
  }

  RequirementNode _roomRequirement(BlueprintDocument blueprint) =>
      blueprint.requirements.nodes.firstWhere((node) =>
          node.attributes['verticalCapabilityRef'] ==
          roomLifecycleCapabilityId);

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

  String _javaIdentifier(String raw) {
    final normalized = raw.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_');
    final value = normalized.isEmpty ? 'prototype' : normalized;
    return RegExp(r'^[A-Za-z_]').hasMatch(value) ? value : 'p_$value';
  }

  String _pretty(Object value) =>
      const JsonEncoder.withIndent('  ').convert(value);

  String _pom(String artifactId) => _template(_pomTemplate, {
        'ARTIFACT_ID': artifactId,
      });

  String _readme(String name) =>
      _template(_readmeTemplate, {'PROJECT_NAME': name});

  String _template(String source, Map<String, String> values) {
    var result = source;
    values.forEach((key, value) => result = result.replaceAll('@$key@', value));
    return result;
  }

  String _gitignore() => _gitignoreTemplate;
  String _roomService() => _roomServiceTemplate;
  String _roomOwner() => _roomOwnerTemplate;
  String _protocol() => _protocolTemplate;
  String _room() => _roomTemplate;
  String _unitTest() => _unitTestTemplate;
  String _protocolClient() => _protocolClientTemplate;
  String _verificationPlan() => _verificationPlanTemplate;
  String _dependencyLock() => _dependencyLockTemplate;
  String _mavenSettings() => _mavenSettingsTemplate;
}

const _pomTemplate = '''<project xmlns="http://maven.apache.org/POM/4.0.0"
         xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
         xsi:schemaLocation="http://maven.apache.org/POM/4.0.0 https://maven.apache.org/xsd/maven-4.0.0.xsd">
  <modelVersion>4.0.0</modelVersion>
  <groupId>group.zn.zero.prototype</groupId>
  <artifactId>@ARTIFACT_ID@</artifactId>
  <version>0.1.0-SNAPSHOT</version>
  <properties>
    <maven.compiler.release>21</maven.compiler.release>
    <project.build.sourceEncoding>UTF-8</project.build.sourceEncoding>
    <netty.version>${repositoryNettyVersion}</netty.version>
    <jackson.version>2.22.4</jackson.version>
    <junit.version>6.1.3</junit.version>
  </properties>
  <dependencyManagement>
    <dependencies>
      <dependency><groupId>io.netty</groupId><artifactId>netty-bom</artifactId><version>\${netty.version}</version><type>pom</type><scope>import</scope></dependency>
      <dependency><groupId>com.fasterxml.jackson</groupId><artifactId>jackson-bom</artifactId><version>\${jackson.version}</version><type>pom</type><scope>import</scope></dependency>
    </dependencies>
  </dependencyManagement>
  <repositories><repository><id>central-only</id><url>https://repo.maven.apache.org/maven2/</url></repository></repositories>
  <pluginRepositories><pluginRepository><id>central-only</id><url>https://repo.maven.apache.org/maven2/</url></pluginRepository></pluginRepositories>
  <dependencies>
    <dependency>
      <groupId>io.netty</groupId><artifactId>netty-codec-http</artifactId>
    </dependency>
    <dependency>
      <groupId>com.fasterxml.jackson.core</groupId><artifactId>jackson-databind</artifactId>
    </dependency>
    <dependency>
      <groupId>org.junit.jupiter</groupId><artifactId>junit-jupiter</artifactId><version>\${junit.version}</version><scope>test</scope>
    </dependency>
  </dependencies>
  <build>
    <plugins>
      <plugin>
        <groupId>org.apache.maven.plugins</groupId><artifactId>maven-compiler-plugin</artifactId><version>3.14.1</version>
      </plugin>
      <plugin>
        <groupId>org.apache.maven.plugins</groupId><artifactId>maven-surefire-plugin</artifactId><version>3.5.3</version>
      </plugin>
      <plugin>
        <groupId>org.codehaus.mojo</groupId><artifactId>exec-maven-plugin</artifactId><version>3.5.0</version>
      </plugin>
      <plugin>
        <groupId>org.apache.maven.plugins</groupId><artifactId>maven-dependency-plugin</artifactId><version>3.11.0</version>
      </plugin>
    </plugins>
  </build>
</project>
''';

const _gitignoreTemplate = '''target/
.idea/
*.iml
.prototype-builder/
''';

const _readmeTemplate = '''# @PROJECT_NAME@

这是由 zeroServer prototype-builder 生成的独立 Java 21 原型，首批能力为 `CAP.ROOM_LIFECYCLE` 的双玩家内存房间切片。

## 运行

```powershell
mvn -B -ntp -s verification/maven-settings.xml -Dmaven.repo.local=verification/maven-repository clean verify
mvn -B -ntp -s verification/maven-settings.xml -Dmaven.repo.local=verification/maven-repository -Dexec.mainClass=group.zn.zero.prototype.PrototypeServer exec:java
```

回车或stdin EOF正常关闭；Ctrl+C由幂等hook释放自有资源。READY只在绑定成功后输出实际端口；传0自动分配。
关闭先封准入/监听、排空原owner，再关闭状态/连接/IO；每阶段5秒预算，超时或中断非成功且结果可能未知。
默认监听 `127.0.0.1:18080`，WebSocket 端点为 `ws://127.0.0.1:18080/ws`。可用 `-Dexec.args="18080"` 修改端口。

## 协议边界

WebSocket 文本帧承载 JSON v1，消息类型为字符串。`requestId` 关联响应，`commandId` 负责进程内幂等和结果查询。房间由单一有界串行 owner 执行；超时只表示结果未知，可用 `room.commandStatus` 查询。断线重连只在同一服务进程内返回快照；重启后房间明确不可恢复。

## 验收客户端

```powershell
mvn -B -ntp -s verification/maven-settings.xml -Dmaven.repo.local=verification/maven-repository -Dexec.classpathScope=test -Dexec.mainClass=group.zn.zero.prototype.ProtocolClient -Dexec.args="ws://127.0.0.1:18080/ws" exec:java
```

客户端会驱动成功、非法、重复命令、同进程重连快照和 `commandStatus` 查询。结束客户端后重启服务，再运行 `ProtocolClient ws://127.0.0.1:18080/ws --restart-probe <roomId>`，应收到 `ROOM_UNAVAILABLE`。完整步骤在 `verification/minimal-protocol-client-plan.json`。

`verification/dependency-lock.json` 记录直接制品。隔离验收会把解析出的传递依赖、JAR SHA-256 和 Maven POM 许可证来源写入 `verification/dependency-resolution.acceptance.json`。原型最多保留 1024 个房间和 100000 条进程内幂等结果，容量耗尽会显式拒绝；这些数字只用于首批试验。

$roomAdmissionReadme
输出工程可以独立修改 `Room.java` 的规则后重新运行 `mvn -q test`。持久回合、耐久结算、PostgreSQL、Redis、RPC 和多进程恢复不在本批次。
本原型按 profile 限制最多 1024 个房间、100000 条进程内幂等结果；达到上限时显式拒绝新操作，不静默淘汰数据。这是单进程试验上限，不是容量或生产承诺。生成器不会创建 PostgreSQL/Redis provider。
''';

const _roomServiceTemplate = '''package group.zn.zero.prototype;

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
  private final Predicate<String> roomAdmission;

  public RoomService(ThreadPoolExecutor roomExecutor) { this(roomExecutor, roomId -> true); }

  /** 借用原owner；规则为快速无IO纯函数，拒绝不创建状态。 */
  public RoomService(ThreadPoolExecutor roomExecutor, Predicate<String> roomAdmission) {
    this.roomAdmission = Objects.requireNonNull(roomAdmission, "roomAdmission");
    this.owner = new RoomOwner(roomExecutor);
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
    final String requestId = Protocol.text(command, "requestId");
    final String type = Protocol.text(command, "type");
    final String roomId = Protocol.text(command, "roomId");
    final String commandId = Protocol.text(command, "commandId");
    if (!command.path("protocolVersion").canConvertToInt() || command.path("protocolVersion").asInt() != 1) {
      return Protocol.error("UNSUPPORTED_VERSION", "protocolVersion 1 is required");
    }
    if (requestId == null || requestId.isBlank()) return Protocol.error("INVALID_COMMAND", "requestId is required");
    if (type == null) return Protocol.error("INVALID_COMMAND", "type is required");
    if ("room.commandStatus".equals(type)) {
      String target = Protocol.text(command, "queryCommandId");
      if (roomId == null || roomId.isBlank() || target == null || target.isBlank()) {
        return Protocol.error("INVALID_COMMAND", "roomId and queryCommandId are required");
      }
      CommandRecord record = commands.get(new CommandKey(roomId, target));
      ObjectNode response = record == null
          ? Protocol.error("COMMAND_UNKNOWN", "command result is unavailable")
          : Protocol.queryResult(target, record.response());
      return response;
    }
    if (!type.startsWith("room.")) return Protocol.error("UNKNOWN_TYPE", "unsupported message type");
    if (commandId == null || commandId.isBlank()) return Protocol.error("INVALID_COMMAND", "commandId is required");
    CommandKey cacheKey = new CommandKey(roomId, commandId);
    String fingerprint = type + "|" + command.path("roomId").asText("") + "|" + command.path("playerId").asText("");
    CommandRecord previous = commands.get(cacheKey);
    if (previous != null) {
      if (!previous.fingerprint().equals(fingerprint)) return Protocol.error("COMMAND_ID_REUSED", "commandId was used for a different request");
      ObjectNode replay = previous.response().deepCopy();
      replay.put("replayed", true);
      return replay;
    }
    if (commands.size() >= 100000) return Protocol.error("IDEMPOTENCY_CAPACITY", "command result capacity is full");
    ObjectNode response = apply(type, roomId, Protocol.text(command, "playerId"), commandId, channel);
    response.put("requestId", requestId);
    response.put("commandId", commandId);
    commands.put(cacheKey, new CommandRecord(fingerprint, response.deepCopy()));
    return response;
  }

  private ObjectNode apply(String type, String roomId, String playerId, String commandId, Channel channel) {
    if ("room.create".equals(type)) {
      if (roomId == null || roomId.isBlank()) return Protocol.error("INVALID_COMMAND", "roomId is required");
      if (playerId == null || playerId.isBlank()) return Protocol.error("INVALID_PLAYER", "playerId is required");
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

  public void publishCommitted(JsonNode command, ObjectNode response) {
    if (!response.path("ok").asBoolean() || response.path("replayed").asBoolean()) return;
    String type = Protocol.text(command, "type");
    if ("room.snapshot".equals(type) || "room.commandStatus".equals(type)) return;
    owner.submit(() -> {
      Room room = rooms.get(Protocol.text(command, "roomId"));
      if (room != null) room.publish(response);
      return response;
    });
  }

  public void disconnected(Channel channel) { owner.submit(() -> { rooms.values().forEach(room -> room.disconnected(channel)); return Protocol.ok("room.disconnected", null); }); }

  /** 停止新owner提交，已接收工作继续排空；不提前清理状态。 */
  public void stopAdmission() { owner.close(); }

  @Override public void close() { stopAdmission(); }

  private record CommandRecord(String fingerprint, ObjectNode response) {}
  private record CommandKey(String roomId, String commandId) {}
}
''';

const _roomOwnerTemplate = '''package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.node.ObjectNode;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;

public final class RoomOwner implements AutoCloseable {
  private final ThreadPoolExecutor executor;
  /** 已准入持久操作的有界续段；不占普通命令队列，不创建线程。 */
  private final java.util.ArrayDeque<CompletionWork<?>> completions = new java.util.ArrayDeque<>();
  private int outstandingCompletions;
  private int outstandingOrdinary;
  private boolean wakeScheduled;
  private boolean closing;
  private RoomWork closingCleanup;
  private CompletableFuture<ObjectNode> closingResult;
  private volatile boolean closed;

  /** 借用专用单线程执行器；调用方不得直接投递任务、改拒绝策略或先关闭该执行器。
   * 普通命令及续段始终在同一owner线程运行；拒绝必须抛异常，禁止CallerRuns/静默丢弃。 */
  public RoomOwner(ThreadPoolExecutor executor) {
    this.executor = java.util.Objects.requireNonNull(executor, "executor");
    if (executor.getMaximumPoolSize() != 1
        || !(executor.getRejectedExecutionHandler() instanceof ThreadPoolExecutor.AbortPolicy)) {
      throw new IllegalArgumentException("dedicated single-thread AbortPolicy executor required");
    }
  }

  public synchronized CompletionStage<ObjectNode> submit(RoomWork work) {
    CompletableFuture<ObjectNode> result = new CompletableFuture<>();
    if (closed || closing) {
      result.complete(Protocol.error("ROOM_UNAVAILABLE", "room owner is closed"));
      return result;
    }
    outstandingOrdinary++;
    try {
      executor.execute(() -> {
          try { result.complete(work.run()); }
        catch (Exception error) { result.completeExceptionally(error); }
        finally { ordinaryFinished(); }
      });
    } catch (RejectedExecutionException error) {
      outstandingOrdinary--;
      result.complete(Protocol.error("OVERLOADED", "room owner queue is full"));
    }
    return result;
  }

  public synchronized <T> CompletionStage<T> submitValue(java.util.concurrent.Callable<T> work) {
    CompletableFuture<T> result = new CompletableFuture<>();
    if (closed || closing) {
      result.completeExceptionally(new RejectedExecutionException("room owner is closed"));
      return result;
    }
    outstandingOrdinary++;
    try {
      executor.execute(() -> {
        try { result.complete(work.call()); }
        catch (Exception error) { result.completeExceptionally(error); }
        finally { ordinaryFinished(); }
      });
    } catch (RejectedExecutionException error) {
      outstandingOrdinary--;
      result.completeExceptionally(error);
    }
    return result;
  }

  /** 提交已准入持久操作的唯一续段；最多1024个排队或执行中的续段（现有房间上限）。
   * 队列满时由已有owner任务finally排空；空闲时提交一个唤醒包络。关闭/预算/调度拒绝
   * 以异常完成，不返回未执行业务响应；调用方须保留写入结果未知语义。无IO/业务重试。 */
  public synchronized <T> CompletionStage<T> submitCompletion(java.util.concurrent.Callable<T> work) {
    CompletableFuture<T> result = new CompletableFuture<>();
    if (closed || closing || executor.isShutdown() || outstandingCompletions >= 1024) {
      result.completeExceptionally(new RejectedExecutionException("owner completion unavailable"));
      return result;
    }
    CompletionWork<T> completion = new CompletionWork<>(work, result);
    completions.addLast(completion); outstandingCompletions++;
    if (!wakeScheduled) {
      wakeScheduled = true;
      try {
        executor.execute(() -> {
          synchronized (RoomOwner.this) { wakeScheduled = false; }
          drainCompletions();
        });
      } catch (RejectedExecutionException error) {
        wakeScheduled = false;
        // 普通队列满意味着已有受管owner任务将排空；执行器关闭不能等下一条任务。
        if (executor.isShutdown()) {
          completions.remove(completion); outstandingCompletions--;
          result.completeExceptionally(error);
        }
      }
    }
    return result;
  }

  /** 只由专用owner线程调用；poll与提交在同一锁下，交错到达不会丢失唤醒。 */
  private void drainCompletions() {
    while (true) {
      CompletionWork<?> next;
      synchronized (this) { next = completions.pollFirst(); }
      if (next == null) { finishCloseIfDrained(); return; }
      try { next.run(); }
      finally { synchronized (this) { outstandingCompletions--; } }
    }
  }

  private void ordinaryFinished() {
    synchronized (this) { outstandingOrdinary--; }
    drainCompletions();
  }

  /** 组合根的唯一关闭控制槽，与1024业务续段分账；重复调用返回同一future。
   * 拒绝新提交，已接纳普通任务和续段全部完成后才在同owner清理。调用方先停止外部IO。 */
  synchronized CompletionStage<ObjectNode> closeAfterDrain(RoomWork cleanup) {
    if (closingResult != null) return closingResult;
    closing = true; closingCleanup = java.util.Objects.requireNonNull(cleanup, "cleanup");
    closingResult = new CompletableFuture<>();
    if (!wakeScheduled) {
      wakeScheduled = true;
      try {
        executor.execute(() -> {
          synchronized (RoomOwner.this) { wakeScheduled = false; }
          drainCompletions();
        });
      } catch (RejectedExecutionException error) {
        wakeScheduled = false;
        if (executor.isShutdown() && outstandingOrdinary == 0 && outstandingCompletions == 0) {
          closed = true; closingResult.completeExceptionally(error);
        }
      }
    }
    return closingResult;
  }

  /** 只有owner可抵达这个排空点；不在仍有旧任务时clear后再重建状态。 */
  private void finishCloseIfDrained() {
    RoomWork cleanup;
    synchronized (this) {
      if (!closing || closed || outstandingOrdinary != 0 || outstandingCompletions != 0) return;
      closed = true; cleanup = closingCleanup; closingCleanup = null;
    }
    try { closingResult.complete(cleanup.run()); }
    catch (Throwable error) { closingResult.completeExceptionally(error); }
  }

  private record CompletionWork<T>(java.util.concurrent.Callable<T> work, CompletableFuture<T> result) {
    void run() {
      try { result.complete(work.call()); }
      catch (Throwable error) { result.completeExceptionally(error); }
    }
  }

  @FunctionalInterface public interface RoomWork { ObjectNode run() throws Exception; }

  /** 由owner线程外关闭准入并排空；随后由组合根关闭借用执行器，不另加关停时限。 */
  @Override public void close() {
    synchronized (this) {
      // 既有room/guest组合根先关闭专用执行器；已终止且无任务时只关闭准入，不调度业务。
      if (closingResult == null && executor.isTerminated()
          && outstandingOrdinary == 0 && outstandingCompletions == 0) {
        closing = true; closed = true;
        closingResult = CompletableFuture.completedFuture(Protocol.ok("closed", null));
        return;
      }
    }
    closeAfterDrain(() -> Protocol.ok("closed", null)).toCompletableFuture().join();
  }

}
''';

const _roomTemplate = '''package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import io.netty.channel.Channel;
import java.util.LinkedHashMap;
import java.util.Map;

public final class Room {
  public enum State { WAITING, READY, ACTIVE, FINISHED }
  private final String id;
  private State state = State.WAITING;
  private final LinkedHashMap<String, Boolean> players = new LinkedHashMap<>();
  private final Map<String, Channel> channels = new LinkedHashMap<>();

  public Room(String id, String playerId) {
    this.id = id;
    if (playerId != null && !playerId.isBlank()) players.put(playerId, false);
  }
  public String id() { return id; }

  public ObjectNode create(Channel channel, String commandId) {
    String playerId = players.keySet().stream().findFirst().orElse(null);
    if (playerId == null) return Protocol.error("INVALID_PLAYER", "playerId is required");
    attach(playerId, channel);
    return snapshot("room.create", commandId);
  }

  public ObjectNode apply(String type, String playerId, Channel channel, String commandId) {
    if ("room.snapshot".equals(type)) {
      if (!players.containsKey(playerId)) return Protocol.error("PLAYER_NOT_IN_ROOM", "player must join first");
      attach(playerId, channel);
      return snapshot(type, commandId);
    }
    if ("room.join".equals(type)) return join(playerId, channel, commandId);
    if ("room.ready".equals(type)) return ready(playerId, channel, commandId);
    if ("room.start".equals(type)) return start(playerId, channel, commandId);
    if ("room.finish".equals(type)) return finish(playerId, channel, commandId);
    return Protocol.error("UNKNOWN_TYPE", "unsupported room message type");
  }

  private ObjectNode join(String playerId, Channel channel, String commandId) {
    if (playerId == null || playerId.isBlank()) return Protocol.error("INVALID_PLAYER", "playerId is required");
    if (players.containsKey(playerId)) { attach(playerId, channel); return snapshot("room.join", commandId); }
    if (state != State.WAITING || players.size() >= 2) return Protocol.error("INVALID_STATE", "room cannot accept another player");
    players.put(playerId, false);
    attach(playerId, channel);
    return snapshot("room.join", commandId);
  }

  private ObjectNode ready(String playerId, Channel channel, String commandId) {
    if (!players.containsKey(playerId)) return Protocol.error("PLAYER_NOT_IN_ROOM", "player must join first");
    if (state != State.WAITING) return Protocol.error("INVALID_STATE", "ready is only accepted while waiting");
    players.put(playerId, true);
    attach(playerId, channel);
    if (players.size() == 2 && players.values().stream().allMatch(Boolean::booleanValue)) state = State.READY;
    return snapshot("room.ready", commandId);
  }

  private ObjectNode start(String playerId, Channel channel, String commandId) {
    if (!players.containsKey(playerId)) return Protocol.error("PLAYER_NOT_IN_ROOM", "player must join first");
    if (state != State.READY) return Protocol.error("INVALID_STATE", "both players must be ready");
    state = State.ACTIVE;
    attach(playerId, channel);
    return snapshot("room.start", commandId);
  }

  private ObjectNode finish(String playerId, Channel channel, String commandId) {
    if (!players.containsKey(playerId)) return Protocol.error("PLAYER_NOT_IN_ROOM", "player must join first");
    if (state != State.ACTIVE) return Protocol.error("INVALID_STATE", "room is not active");
    state = State.FINISHED;
    attach(playerId, channel);
    return snapshot("room.finish", commandId);
  }

  private void attach(String playerId, Channel channel) {
    if (channel != null && playerId != null) channels.put(playerId, channel);
  }

  private ObjectNode snapshot(String type, String commandId) {
    ObjectNode response = Protocol.ok(type, commandId);
    response.put("roomId", id);
    response.put("state", state.name());
    ObjectNode ready = response.putObject("players");
    players.forEach(ready::put);
    return response;
  }

  public void disconnected(Channel channel) {
    channels.entrySet().removeIf(entry -> entry.getValue() == channel);
  }

  public void publish(ObjectNode response) {
    channels.values().stream().filter(Channel::isActive)
        .forEach(channel -> channel.writeAndFlush(new io.netty.handler.codec.http.websocketx.TextWebSocketFrame(
            Protocol.push(response).toString())));
  }
}
''';

const _protocolTemplate = '''package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.node.ObjectNode;
import com.fasterxml.jackson.databind.ObjectMapper;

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

  public static ObjectNode queryResult(String commandId, ObjectNode response) {
    ObjectNode result = ok("room.commandStatus", null);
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

const _unitTestTemplate = '''package group.zn.zero.prototype;

import static org.junit.jupiter.api.Assertions.*;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import org.junit.jupiter.api.Test;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.ThreadPoolExecutor;

class RoomServiceTest {
  private final ObjectMapper mapper = new ObjectMapper();

  @Test void roomStateMovesOnlyThroughLegalTransitions() throws Exception {
    ThreadPoolExecutor executor = new ThreadPoolExecutor(1, 1, 0L, TimeUnit.MILLISECONDS,
        new ArrayBlockingQueue<>(32));
    RoomService service = new RoomService(executor);
    ObjectNode create = command("room.create", "create-1", "room-test", "p1");
    assertTrue(service.dispatch(create, null).toCompletableFuture().get(2, TimeUnit.SECONDS).get("ok").asBoolean());
    ObjectNode invalid = command("room.start", "start-before-ready", "room-test", "p1");
    assertEquals("INVALID_STATE", service.dispatch(invalid, null).toCompletableFuture().get().get("code").asText());
    service.close(); executor.shutdownNow();
  }

  @Test void duplicateCommandIsIdempotent() throws Exception {
    ThreadPoolExecutor executor = new ThreadPoolExecutor(1, 1, 0L, TimeUnit.MILLISECONDS,
        new ArrayBlockingQueue<>(32));
    RoomService service = new RoomService(executor);
    ObjectNode create = command("room.create", "same", "room-idempotent", "p1");
    ObjectNode first = service.dispatch(create, null).toCompletableFuture().get(2, TimeUnit.SECONDS);
    ObjectNode second = service.dispatch(create, null).toCompletableFuture().get(2, TimeUnit.SECONDS);
    assertTrue(first.path("ok").asBoolean());
    assertTrue(second.path("replayed").asBoolean());
    assertEquals(first.path("state").asText(), second.path("state").asText());
    service.close(); executor.shutdownNow();
  }

  private ObjectNode command(String type, String commandId, String roomId, String playerId) {
    ObjectNode command = mapper.createObjectNode();
    command.put("protocolVersion", 1); command.put("type", type); command.put("commandId", commandId);
    command.put("roomId", roomId); command.put("playerId", playerId); command.put("requestId", commandId + "-request");
    return command;
  }
}
''';

const _protocolClientTemplate = '''package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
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
    String room = "room-" + UUID.randomUUID();
    client.assertOk(client.await(client.send(socket, "room.create", room, "p1", "create-1")), "create");
    client.assertOk(client.await(client.send(socket, "room.join", room, "p2", "join-1")), "join");
    client.assertOk(client.await(client.send(socket, "room.ready", room, "p1", "ready-1")), "ready p1");
    client.assertOk(client.await(client.send(socket, "room.ready", room, "p2", "ready-2")), "ready p2");
    JsonNode started = client.await(client.send(socket, "room.start", room, "p1", "start-1"));
    client.assertOk(started, "start");
    JsonNode replay = client.await(client.send(socket, "room.start", room, "p1", "start-1"));
    client.assertOk(replay, "duplicate start");
    if (!replay.path("replayed").asBoolean()) throw new IllegalStateException("duplicate result was not marked replayed");
    client.assertOk(client.await(client.send(socket, "room.finish", room, "p1", "finish-1")), "finish");
    client.assertError(client.await(client.send(socket, "room.start", room, "p1", "invalid-1")), "INVALID_STATE");
    client.verifyTimeoutQuery(socket, room);
    socket.sendClose(WebSocket.NORMAL_CLOSURE, "reconnect").join();
    ProtocolClient reconnect = new ProtocolClient();
    WebSocket second = reconnect.connect(endpoint);
    JsonNode snapshot = reconnect.await(reconnect.send(second, "room.snapshot", room, "p1", "snapshot-1"));
    reconnect.assertOk(snapshot, "same-process reconnect snapshot");
    if (!"FINISHED".equals(snapshot.path("state").asText())) {
      throw new IllegalStateException("reconnected room state was not preserved: " + snapshot);
    }
    second.sendClose(WebSocket.NORMAL_CLOSURE, "done").join();
    System.out.println("PROTOCOL_SCENARIOS_PASSED room=" + room);
  }

  private static void verifyRestartIsUnavailable(String endpoint, String room) throws Exception {
    ProtocolClient client = new ProtocolClient();
    WebSocket socket = client.connect(endpoint);
    JsonNode response = client.await(client.send(socket, "room.snapshot", room, "p1", "restart-probe"));
    client.assertError(response, "ROOM_UNAVAILABLE");
    socket.sendClose(WebSocket.NORMAL_CLOSURE, "done").join();
    System.out.println("RESTART_UNAVAILABLE_CONFIRMED room=" + room);
  }

  private WebSocket connect(String endpoint) {
    socket = HttpClient.newHttpClient().newWebSocketBuilder()
        .connectTimeout(Duration.ofSeconds(5)).buildAsync(URI.create(endpoint), this).join();
    return socket;
  }

  private void verifyTimeoutQuery(WebSocket socket, String room) throws Exception {
    send(socket, "room.snapshot", room, "p1", "timeout-target");
    TimeUnit.MILLISECONDS.sleep(CLIENT_DEADLINE_MILLIS);
    String queryRequest = sendStatus(socket, room, "timeout-target", "timeout-query");
    JsonNode query = await(queryRequest);
    assertOk(query, "command status query");
    JsonNode result = query.path("result");
    if (!result.path("ok").asBoolean()
        || !"timeout-target".equals(result.path("commandId").asText())) {
      throw new IllegalStateException("client-deadline result could not be resolved: " + query);
    }
    System.out.println("CLIENT_DEADLINE_RESULT_RESOLVED target=timeout-target");
  }

  private String send(WebSocket socket, String type, String room, String player, String command) {
    String requestId = command + "-request";
    String json = "{\\\"protocolVersion\\\":1,\\\"type\\\":\\\"" + type + "\\\",\\\"requestId\\\":\\\"" + requestId
        + "\\\",\\\"commandId\\\":\\\"" + command + "\\\",\\\"roomId\\\":\\\"" + room + "\\\",\\\"playerId\\\":\\\"" + player + "\\\"}";
    socket.sendText(json, true).join();
    return requestId;
  }

  private String sendStatus(WebSocket socket, String room, String target, String command) {
    String requestId = command + "-request";
    String json = "{\\\"protocolVersion\\\":1,\\\"type\\\":\\\"room.commandStatus\\\",\\\"requestId\\\":\\\"" + requestId
        + "\\\",\\\"roomId\\\":\\\"" + room + "\\\",\\\"queryCommandId\\\":\\\"" + target + "\\\"}";
    socket.sendText(json, true).join();
    return requestId;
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
    if (response.path("ok").asBoolean() || !code.equals(response.path("code").asText())) {
      throw new IllegalStateException("expected " + code + ": " + response);
    }
  }

  @Override public void onOpen(WebSocket webSocket) {}
  @Override public CompletionStage<?> onText(WebSocket webSocket, CharSequence data, boolean last) {
    partialText.append(data);
    if (last) {
      messages.offer(partialText.toString());
      partialText.setLength(0);
    }
    return null;
  }
  @Override public void onError(WebSocket webSocket, Throwable error) {
    messages.offer("{\\\"type\\\":\\\"client.error\\\"}");
  }
}
''';

const _verificationPlanTemplate = '''{
  "schema": "zero.prototype.verification-plan",
  "schemaVersion": "1.0.0",
  "protocol": "websocket-text-json-v1",
  "endpoint": "ws://127.0.0.1:18080/ws",
  "client": "src/test/java/group/zn/zero/prototype/ProtocolClient.java",
  "scenarios": [
    "create and join a two-player room",
    "legal ready/start/finish transitions",
    "illegal transition returns INVALID_STATE",
    "same commandId returns the same result without a second mutation",
    "disconnect and reconnect in the same process returns a snapshot",
    "after process restart the old room returns ROOM_UNAVAILABLE",
    "a client timeout is resolved through room.commandStatus"
  ],
  "commands": [
    "mvn -q test",
    "mvn -q -Dexec.mainClass=group.zn.zero.prototype.PrototypeServer exec:java",
    "mvn -q -Dexec.classpathScope=test -Dexec.mainClass=group.zn.zero.prototype.ProtocolClient exec:java"
  ]
}
''';

const _dependencyLockTemplate = '''{
  "repository": "https://repo.maven.apache.org/maven2/",
  "direct": [
    {"coordinate": "io.netty:netty-codec-http:${repositoryNettyVersion}", "bom": "io.netty:netty-bom:${repositoryNettyVersion}", "license": "Apache-2.0", "sha256": "7c28809a4f527746fbce2369f5ac5d5fcef45cfe9da21aa3dd9d3f6bdf00cbe0"},
    {"coordinate": "com.fasterxml.jackson.core:jackson-databind:2.22.4", "bom": "com.fasterxml.jackson:jackson-bom:2.22.4", "license": "Apache-2.0", "sha256": "d4cbf8947087f305869826801913abdc50735a1fab2074a1993e7bc67ca974a3"},
    {"coordinate": "org.junit.jupiter:junit-jupiter:6.1.3", "scope": "test", "license": "EPL-2.0", "sha256": "6b0a14075c74221de53047e363860b7d19fce802bebc152df2c35c4089c6c379"}
  ],
  "deferred": [
    {"coordinate": "org.postgresql:postgresql:42.7.14", "license": "BSD-2-Clause", "when": "persistent archive or settlement is confirmed"},
    {"coordinate": "io.lettuce:lettuce-core:7.9.0.RELEASE", "license": "MIT", "when": "shared session, cross-process state, or explicit cache is confirmed"}
  ]
}
''';

const _mavenSettingsTemplate =
    '''<settings xmlns="http://maven.apache.org/SETTINGS/1.2.0"
          xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
          xsi:schemaLocation="http://maven.apache.org/SETTINGS/1.2.0 https://maven.apache.org/xsd/settings-1.2.0.xsd">
  <mirrors>
    <mirror>
      <id>prototype-central-only</id>
      <mirrorOf>*</mirrorOf>
      <url>https://repo.maven.apache.org/maven2/</url>
    </mirror>
  </mirrors>
</settings>
''';
