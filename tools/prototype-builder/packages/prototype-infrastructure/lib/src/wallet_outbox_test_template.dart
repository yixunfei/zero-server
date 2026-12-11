/// 生成工程的显式外部验收；新建隔离数据库/topic，不依赖原 checkout。
const walletOutboxTestTemplate = r'''package group.zn.zero.prototype;

import static org.junit.jupiter.api.Assertions.*;
import com.mongodb.client.MongoClients;
import group.zn.zero.data.mongo.wallet.MongoWalletOutboxStore;
import group.zn.zero.data.mongo.wallet.MongoWalletTransactions;
import group.zn.zero.game.persistence.WalletCommand;
import group.zn.zero.game.persistence.WalletDirection;
import group.zn.zero.outbox.kafka.KafkaOutboxSettings;
import group.zn.zero.outbox.kafka.KafkaWalletChangedPublisher;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.TimeUnit;
import org.apache.kafka.clients.admin.AdminClient;
import org.apache.kafka.clients.admin.NewTopic;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;

/** 当前生成副本的独立 dispatcher/consumer 进程验收；仅显式 opt-in 运行。 @author zn */
@EnabledIfEnvironmentVariable(named = "B3B_GENERATED_ACCEPT", matches = "true")
final class WalletOutboxProcessTest {
  @Test void independentProcessesAndRestartPreserveOneObservation() throws Exception {
    String suffix = UUID.randomUUID().toString().replace("-", "");
    String database = "wallet_b3b_generated_" + suffix;
    String topic = "zero.test.generated-wallet." + suffix;
    String source = "generated-" + suffix;
    String bootstrap = required("ZERO_OUTBOX_KAFKA_BOOTSTRAP");
    Path logs = Path.of("target", "b3b-acceptance", suffix); Files.createDirectories(logs);
    try (var admin = AdminClient.create(Map.of("bootstrap.servers", bootstrap))) {
      admin.createTopics(List.of(new NewTopic(topic, 3, (short) 1))).all().get(10, TimeUnit.SECONDS);
    }
    try (var mongo = MongoClients.create(required("ZERO_MONGO_URI"))) {
      var db = mongo.getDatabase(database);
      var wallet = new MongoWalletTransactions(mongo, database, Set.of("gold"), source);
      var command = new WalletCommand("realm", 7, "gold", "generated-proof", WalletDirection.CREDIT, 25, "acceptance", "b3b-generated");
      wallet.apply(command);
      Process dispatcher = process("dispatcher", database, topic, source, 8, logs.resolve("dispatcher.log"));
      Process consumer = process("consumer", database, topic, source, 16, logs.resolve("consumer.log"));
      Process peer = process("consumer", database, topic, source, 16, logs.resolve("consumer-peer.log"));
      try {
        twoMembers(bootstrap, "generated-group-" + database);
        successful(dispatcher); successful(consumer); successful(peer);
      } finally {
        stop(dispatcher); stop(consumer); stop(peer);
      }
      assertEquals("PUBLISHED", db.getCollection("wallet_outbox").find().first().getString("status"));
      assertEquals(1L, db.getCollection("wallet_event_inbox").countDocuments());
      var event = new MongoWalletOutboxStore(db).find(source, command.idempotencyKey()).orElseThrow();
      var settings = new KafkaOutboxSettings(bootstrap, topic, "acceptance", source, "generated-group-" + database,
          Duration.ofSeconds(5), Map.of(), Map.of());
      try (var publisher = new KafkaWalletChangedPublisher(settings)) { publisher.publish(event).toCompletableFuture().get(); }
      Process restarted = process("consumer", database, topic, source, 8, logs.resolve("consumer-restart.log"));
      try { successful(restarted); } finally { stop(restarted); }
      assertEquals(2L, db.getCollection("wallet_consumer_failures").countDocuments(new org.bson.Document("status", "APPLIED")));
      assertEquals(1L, db.getCollection("wallet_change_projection").find().first().getLong("observedEventCount"));
      assertEquals(1L, db.getCollection("wallet_ledger").countDocuments());
      System.out.println("B3B_GENERATED_PROOF database=" + database + " topic=" + topic + " eventHash=" + event.eventHash());
    }
  }

  private void twoMembers(String bootstrap, String group) throws Exception {
    try (var admin = AdminClient.create(Map.of("bootstrap.servers", bootstrap))) {
      long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(12);
      while (System.nanoTime() < deadline) {
        try {
          var description = admin.describeConsumerGroups(List.of(group)).all().get(5, TimeUnit.SECONDS).get(group);
          if (description.members().size() == 2 && description.members().stream().allMatch(member -> !member.assignment().topicPartitions().isEmpty())) return;
        } catch (java.util.concurrent.ExecutionException starting) {
          if (!(starting.getCause() instanceof org.apache.kafka.common.errors.GroupIdNotFoundException)) throw starting;
        }
        TimeUnit.MILLISECONDS.sleep(100);
      }
      fail("two real consumer group members never completed partition assignment");
    }
  }

  private Process process(String role, String database, String topic, String source, int seconds, Path log) throws Exception {
    String java = Path.of(System.getProperty("java.home"), "bin", "java").toString();
    var builder = new ProcessBuilder(java, "-cp", System.getProperty("java.class.path"), WalletOutboxRuntime.class.getName(), role);
    var env = builder.environment();
    env.put("ZERO_MONGO_DATABASE", database); env.put("ZERO_OUTBOX_KAFKA_TOPIC", topic);
    env.put("ZERO_OUTBOX_SOURCE_ID", source); env.put("ZERO_OUTBOX_WORKER_ID", role + "-acceptance");
    env.put("ZERO_OUTBOX_KAFKA_GROUP_ID", "generated-group-" + database);
    env.put("ZERO_OUTBOX_RUN_SECONDS", Integer.toString(seconds));
    env.put("ZERO_OUTBOX_METRICS_FILE", log.toAbsolutePath() + ".prom");
    return builder.redirectErrorStream(true).redirectOutput(log.toFile()).start();
  }

  private void successful(Process process) throws Exception {
    assertTrue(process.waitFor(45, TimeUnit.SECONDS), "generated worker shutdown exceeded budget");
    assertEquals(0, process.exitValue(), "generated worker failed; inspect target/b3b-acceptance logs");
  }

  private void stop(Process process) throws InterruptedException {
    if (process.isAlive()) { process.destroy(); if (!process.waitFor(5, TimeUnit.SECONDS)) process.destroyForcibly(); }
  }

  private String required(String name) {
    String value = System.getenv(name);
    if (value == null || value.isBlank()) throw new IllegalArgumentException("Missing environment: " + name);
    return value;
  }
}
''';
