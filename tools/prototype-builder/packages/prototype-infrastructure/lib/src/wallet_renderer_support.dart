import 'package:prototype_application/prototype_application.dart';

/// 将已确认的钱包切片接入账号工程组合根和游戏协议入口。
List<GeneratedProjectFile> bindWalletRuntime(List<GeneratedProjectFile> files,
        {bool delivery = false}) =>
    [
      for (final file in files)
        if (file.path.endsWith('/MongoGamePersistence.java'))
          _replace(file, _mongoPersistence(file.contents, delivery))
        else if (file.path.endsWith('/RoomService.java'))
          _replace(file, _roomService(file.contents))
        else
          file,
    ];

GeneratedProjectFile _replace(GeneratedProjectFile file, String contents) =>
    GeneratedProjectFile(
      path: file.path,
      contents: contents,
      owner: file.owner,
      sourceRef: 'repository.wallet.${file.sourceRef}',
      requirementRefs: file.requirementRefs,
    );

String _mongoPersistence(String source, bool delivery) {
  var result = source
      .replaceRequired(
          'import group.zn.zero.game.persistence.PersistentSettlements;',
          'import group.zn.zero.game.persistence.PersistentSettlements;\n'
              'import group.zn.zero.game.persistence.PersistentWallet;\n'
              'import group.zn.zero.data.mongo.wallet.MongoWalletTransactions;')
      .replaceRequired(
          '  private final PersistentSettlements settlements;',
          '  private final PersistentSettlements settlements;\n'
              '  private final PersistentWallet wallet;')
      .replaceRequired(
          'PersistentProfiles profiles, PersistentSettlements settlements, PersistentRooms rooms) {',
          'PersistentProfiles profiles, PersistentSettlements settlements, PersistentRooms rooms, PersistentWallet wallet) {')
      .replaceRequired(
          'this.profiles = profiles; this.settlements = settlements;',
          'this.profiles = profiles; this.settlements = settlements; this.wallet = wallet;')
      .replaceRequired(
          '    return new MongoGamePersistence(client, factory, new PersistentProfiles(ids, profiles),\n'
              '        new PersistentSettlements(settlements), new PersistentRooms(factory.create(GameRepositories.ROOMS)));',
          '    var wallet = new PersistentWallet(new MongoWalletTransactions(client, settings.databaseName(), java.util.Set.copyOf(java.util.Arrays.asList(\n'
              '        System.getenv().getOrDefault("ZERO_WALLET_CURRENCIES", "gold").split(",")))), executor);\n'
              '    return new MongoGamePersistence(client, factory, new PersistentProfiles(ids, profiles),\n'
              '        new PersistentSettlements(settlements), new PersistentRooms(factory.create(GameRepositories.ROOMS)), wallet);')
      .replaceRequired(
          '  /** 先关闭 Repository scope，再关闭 Mongo client；组合根独占调用。 */',
          '  /** 返回货币服务；扣发只能由可信服务端业务调用。 */\n'
              '  public PersistentWallet wallet() { return wallet; }\n'
              '  /** 先关闭 Repository scope，再关闭 Mongo client；组合根独占调用。 */');
  if (delivery) {
    result = result.replaceRequired('.split(",")))), executor);',
        '.split(","))), AuthResponses.environment("ZERO_OUTBOX_SOURCE_ID")), executor);');
  }
  return _requireChanged(source, result, 'Mongo 钱包组合根');
}

String _roomService(String source) {
  var result = source.replaceRequired(
    '          if ("match.status".equals(type)) return matchStatus(command, profile);',
    '          if ("match.status".equals(type)) return matchStatus(command, profile);\n'
        '          if ("wallet.query".equals(type)) return walletQuery(command, profile);\n'
        '          if ("wallet.result".equals(type)) return walletResult(command, profile);\n'
        '          if ("wallet.grant".equals(type)) return CompletableFuture.completedFuture(Protocol.error("FORBIDDEN", "wallet changes require trusted server logic"));',
  );
  const anchor =
      '  private CompletionStage<PlayerProfile> persistentProfile(String principal) {';
  const walletMethods =
      '''  private CompletionStage<ObjectNode> walletQuery(JsonNode command, PlayerProfile profile) {
    if (persistence == null || profile == null) return CompletableFuture.completedFuture(Protocol.error("WALLET_UNAVAILABLE", "wallet unavailable"));
    String currency = Protocol.text(command, "currencyId");
    if (!identifier(currency)) return CompletableFuture.completedFuture(Protocol.error("INVALID_COMMAND", "currencyId required"));
    return persistence.wallet().balance("realm.primary", profile.uid(), currency).thenApply(balance -> {
      ObjectNode response = Protocol.ok("wallet.query", null);
      response.put("currencyId", balance.currencyId()); response.put("balanceMinor", balance.balanceMinor());
      response.put("accountVersion", balance.accountVersion()); return response;
    });
  }

  private CompletionStage<ObjectNode> walletResult(JsonNode command, PlayerProfile profile) {
    if (persistence == null || profile == null) return CompletableFuture.completedFuture(Protocol.error("WALLET_UNAVAILABLE", "wallet unavailable"));
    String transactionId = Protocol.text(command, "transactionId");
    String currency = Protocol.text(command, "currencyId");
    if (!identifier(transactionId) || !identifier(currency)) {
      return CompletableFuture.completedFuture(Protocol.error("INVALID_COMMAND", "transactionId and currencyId required"));
    }
    return persistence.wallet().find("realm.primary", profile.uid(), currency, transactionId).thenApply(found -> {
      if (found.isEmpty()) return Protocol.error("WALLET_RESULT_UNKNOWN", "transaction result unavailable");
      var value = found.orElseThrow(); ObjectNode response = Protocol.ok("wallet.result", null);
      response.put("status", value.status().name()); response.put("balanceAfter", value.balanceAfter());
      response.put("accountVersion", value.accountVersion()); response.put("reasonCode", value.reasonCode()); return response;
    });
  }

''';
  if (!result.contains(anchor))
    throw const ProjectGenerationException('钱包协议缺少玩家身份边界锚点。');
  result = result.replaceRequired(anchor, '$walletMethods$anchor');
  return _requireChanged(source, result, '钱包 WebSocket 协议绑定');
}

String _requireChanged(String original, String result, String label) {
  if (identical(original, result) || original == result) {
    throw ProjectGenerationException('$label模板不匹配，拒绝输出不完整工程。');
  }
  return result;
}

/// 每个锚点必须恰好命中一次，避免模板部分升级时静默漏装配。
extension _RequiredReplacement on String {
  String replaceRequired(String anchor, String replacement) {
    if (anchor.allMatches(this).length != 1) {
      throw ProjectGenerationException('钱包模板锚点必须唯一：$anchor');
    }
    return replaceFirst(anchor, replacement);
  }
}

/// Delivery profile 的独立进程组合根；资源由执行主循环的线程拥有。
const walletOutboxRuntimeTemplate = r'''package group.zn.zero.prototype;

import com.mongodb.MongoClientSettings;
import com.mongodb.ConnectionString;
import com.mongodb.client.MongoClient;
import com.mongodb.client.MongoClients;
import group.zn.zero.data.mongo.wallet.MongoWalletChangeProjection;
import group.zn.zero.data.mongo.wallet.MongoWalletConsumerFailures;
import group.zn.zero.data.mongo.wallet.MongoWalletOutboxStore;
import group.zn.zero.game.persistence.OutboxDispatcher;
import group.zn.zero.outbox.kafka.KafkaOutboxSettings;
import group.zn.zero.outbox.kafka.KafkaWalletChangedConsumer;
import group.zn.zero.outbox.kafka.KafkaWalletChangedPublisher;
import group.zn.zero.outbox.kafka.KafkaOutboxDiagnostics;
import java.time.Clock;
import java.time.Duration;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

/** 独立 dispatcher 或观察消费者入口；任何未处理失败终止当前进程。 @author zn */
public final class WalletOutboxRuntime {
  private WalletOutboxRuntime() { }

  /** 运行 dispatcher 或 consumer；不连接账号库/Redis，不在认证执行域运行。
   * @param args 唯一参数 dispatcher 或 consumer。
   * @throws Exception 配置、依赖或处理失败时退出；由进程管理器告警并恢复。
   */
  public static void main(String[] args) throws Exception {
    if (args.length != 1 || (!args[0].equals("dispatcher") && !args[0].equals("consumer"))) {
      throw new IllegalArgumentException("Expected dispatcher or consumer");
    }
    String uri = required("ZERO_MONGO_URI");
    String database = required("ZERO_MONGO_DATABASE");
    String source = required("ZERO_OUTBOX_SOURCE_ID");
    String worker = required("ZERO_OUTBOX_WORKER_ID");
    Map<String, Object> kafkaProperties = kafkaProperties();
    var settings = new KafkaOutboxSettings(required("ZERO_OUTBOX_KAFKA_BOOTSTRAP"),
        required("ZERO_OUTBOX_KAFKA_TOPIC"), worker, source,
        required("ZERO_OUTBOX_KAFKA_GROUP_ID"), Duration.ofSeconds(10), kafkaProperties, kafkaProperties);
    long seconds = Long.parseLong(System.getenv().getOrDefault("ZERO_OUTBOX_RUN_SECONDS", "0"));
    if (seconds < 0 || seconds > 86400) throw new IllegalArgumentException("Invalid run duration");
    long deadline = seconds == 0 ? Long.MAX_VALUE : System.nanoTime() + TimeUnit.SECONDS.toNanos(seconds);
    AtomicBoolean running = new AtomicBoolean(true);
    CountDownLatch stopped = new CountDownLatch(1);
    Thread shutdown = new Thread(() -> {
      running.set(false);
      try {
        if (!stopped.await(45, TimeUnit.SECONDS)) System.err.println("OUTBOX_SHUTDOWN_TIMEOUT");
      } catch (InterruptedException interrupted) { Thread.currentThread().interrupt(); }
    }, "wallet-outbox-shutdown");
    Runtime.getRuntime().addShutdownHook(shutdown);
    try (MongoClient mongo = MongoClients.create(MongoClientSettings.builder()
        .applyConnectionString(new ConnectionString(uri)).timeout(10, TimeUnit.SECONDS).build())) {
      var db = mongo.getDatabase(database);
      var topology = db.runCommand(new org.bson.Document("hello", 1));
      if (!topology.containsKey("setName")) throw new IllegalStateException("Mongo replica set required");
      if (args[0].equals("dispatcher")) {
        var store = new MongoWalletOutboxStore(db);
        try (var publisher = new KafkaWalletChangedPublisher(settings)) {
          var dispatcher = new OutboxDispatcher(store, publisher, Clock.systemUTC(), worker, Duration.ofSeconds(60), 1,
              KafkaOutboxDiagnostics.INSTANCE);
          System.out.println("OUTBOX_DISPATCHER_READY");
          while (running.get() && System.nanoTime() < deadline) {
            dispatcher.dispatchOnce();
            exportMetrics();
            TimeUnit.MILLISECONDS.sleep(250);
          }
        }
      } else {
        try (var executor = RuntimeResources.pool("wallet-projection", 4);
             var consumer = new KafkaWalletChangedConsumer(settings,
            new MongoWalletChangeProjection(mongo, database), new MongoWalletConsumerFailures(db))) {
          System.out.println("OUTBOX_CONSUMER_STARTING");
          consumer.runUntil(() -> { exportMetrics(); return running.get() && System.nanoTime() < deadline; }, Duration.ofMillis(250), executor);
        }
      }
    } finally {
      stopped.countDown();
      try { Runtime.getRuntime().removeShutdownHook(shutdown); }
      catch (IllegalStateException shuttingDown) { running.set(false); }
    }
    System.out.println("OUTBOX_STOPPED");
  }

  private static void exportMetrics() {
    String configured = System.getenv("ZERO_OUTBOX_METRICS_FILE");
    if (configured == null || configured.isBlank()) return;
    java.nio.file.Path target = java.nio.file.Path.of(configured).toAbsolutePath();
    java.nio.file.Path temporary = target.resolveSibling(target.getFileName() + ".tmp");
    try {
      java.nio.file.Files.writeString(temporary, KafkaOutboxDiagnostics.INSTANCE.prometheus());
      java.nio.file.Files.move(temporary, target, java.nio.file.StandardCopyOption.REPLACE_EXISTING,
          java.nio.file.StandardCopyOption.ATOMIC_MOVE);
    } catch (java.io.IOException failure) { throw new IllegalStateException("OUTBOX_METRICS_WRITE_FAILED", failure); }
  }

  private static String required(String name) {
    String value = System.getenv(name);
    if (value == null || value.isBlank()) throw new IllegalArgumentException("Missing environment: " + name);
    return value;
  }

  private static Map<String, Object> kafkaProperties() throws java.io.IOException {
    String path = System.getenv("ZERO_OUTBOX_KAFKA_PROPERTIES_FILE");
    if (path == null || path.isBlank()) return Map.of();
    var properties = new java.util.Properties();
    try (var input = java.nio.file.Files.newBufferedReader(java.nio.file.Path.of(path))) { properties.load(input); }
    Map<String, Object> result = new java.util.HashMap<>();
    for (String name : properties.stringPropertyNames()) result.put(name, properties.getProperty(name));
    return Map.copyOf(result);
  }
}
''';
