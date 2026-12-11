/// 可信本地运维入口；不提供网络管理接口，所有写命令使用原身份和审计请求。
const walletOutboxAdminTemplate = r'''package group.zn.zero.prototype;

import com.mongodb.client.MongoClients;
import com.mongodb.client.MongoDatabase;
import com.mongodb.client.model.Filters;
import group.zn.zero.data.mongo.wallet.MongoWalletChangeProjection;
import group.zn.zero.data.mongo.wallet.MongoWalletOutboxStore;
import group.zn.zero.game.persistence.OutboxReplayRequest;
import group.zn.zero.outbox.kafka.WalletChangedEventCodec;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Base64;
import java.util.Date;
import java.util.HexFormat;
import java.util.List;
import org.bson.Document;

/** 只供可信本机操作的状态、指标与原事件重放工具。 @author zn */
public final class WalletOutboxAdmin {
  private WalletOutboxAdmin() { }

  /** 运行明确的只读或审计写命令；不输出凭据、原事件正文或 sourceRef。
   * @param args status source event；metrics；replay-dead source event hash generation request operator reason；
   *             replay-consumer failureId rawHash request operator reason。
   * @throws Exception 配置、核验或数据库异常时失败，不自动修改载荷或换事件 ID。
   */
  public static void main(String[] args) throws Exception {
    if (args.length == 0) throw new IllegalArgumentException("Expected status, metrics, replay-dead or replay-consumer");
    try (var mongo = MongoClients.create(required("ZERO_MONGO_URI"))) {
      var db = mongo.getDatabase(required("ZERO_MONGO_DATABASE"));
      switch (args[0]) {
        case "status" -> { requireCount(args, 3); status(db, args[1], args[2]); }
        case "metrics" -> { requireCount(args, 1); metrics(db); }
        case "replay-dead", "replay-published" -> {
          requireCount(args, 8);
          var request = new OutboxReplayRequest(args[1], args[2], args[3], Integer.parseInt(args[4]), args[5], args[6], args[7], args[0].equals("replay-published"));
          if (!new MongoWalletOutboxStore(db).replayDead(request)) throw new IllegalStateException("OUTBOX_REPLAY_PRECONDITION_FAILED");
          System.out.println("OUTBOX_REPLAY_ACCEPTED");
        }
        case "replay-consumer" -> {
          requireCount(args, 6);
          var failure = db.getCollection("wallet_consumer_failures").find(Filters.eq("_id", args[1])).first();
          if (failure == null || !args[2].equals(failure.getString("rawHash"))) throw new IllegalStateException("CONSUMER_REPLAY_PRECONDITION_FAILED");
          byte[] bytes = originalBytes(failure.getString("rawEvidence"));
          String digest = HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(bytes));
          if (!args[2].equals(digest)) throw new IllegalStateException("CONSUMER_REPLAY_EVIDENCE_MISMATCH");
          var event = new WalletChangedEventCodec().decode(bytes);
          if (!required("ZERO_OUTBOX_SOURCE_ID").equals(event.sourceId())) throw new IllegalStateException("CONSUMER_REPLAY_SOURCE_MISMATCH");
          var result = new MongoWalletChangeProjection(mongo, db.getName()).replayQuarantined(args[1], args[2], event, args[3], args[4], args[5]);
          System.out.println("CONSUMER_REPLAY_" + result.name());
        }
        default -> throw new IllegalArgumentException("Unknown outbox command");
      }
    }
  }

  private static void status(MongoDatabase db, String source, String event) {
    Document outbox = db.getCollection("wallet_outbox").find(Filters.and(Filters.eq("sourceId", source), Filters.eq("_id", event)))
        .projection(new Document("_id", 1).append("status", 1).append("eventHash", 1).append("attemptsTotal", 1)
            .append("attemptsInCycle", 1).append("replayGeneration", 1).append("lastPublishOutcome", 1)
            .append("lastErrorCode", 1).append("brokerReceipt", 1)).first();
    Document inbox = db.getCollection("wallet_event_inbox").find(Filters.and(Filters.eq("sourceId", source), Filters.eq("eventId", event)))
        .projection(new Document("_id", 1).append("eventHash", 1).append("appliedAt", 1)).first();
    var failures = db.getCollection("wallet_consumer_failures").find(Filters.and(Filters.eq("sourceId", source), Filters.eq("eventId", event)))
        .projection(new Document("_id", 1).append("status", 1).append("errorCode", 1).append("attempts", 1).append("resolution", 1))
        .limit(100).into(new java.util.ArrayList<>());
    System.out.println(new Document("atomicSnapshot", false).append("outbox", outbox).append("inbox", inbox)
        .append("consumerRecords", failures).append("consumerRecordsLimit", 100).toJson());
  }

  private static void metrics(MongoDatabase db) {
    for (String status : List.of("PENDING", "CLAIMED", "RETRY_WAIT", "PUBLISHED", "DEAD")) {
      System.out.println("wallet_outbox_records{status=\"" + status + "\"} " + db.getCollection("wallet_outbox").countDocuments(Filters.eq("status", status)));
    }
    for (String status : List.of("NEW", "PROCESSING", "RETRY_WAIT", "APPLIED", "UNRESOLVED", "RESOLVED")) {
      System.out.println("wallet_consumer_records{status=\"" + status + "\"} " + db.getCollection("wallet_consumer_failures").countDocuments(Filters.eq("status", status)));
    }
    Document oldest = db.getCollection("wallet_outbox").find(Filters.in("status", "PENDING", "CLAIMED", "RETRY_WAIT"))
        .sort(new Document("createdAt", 1)).projection(new Document("createdAt", 1)).first();
    Date now = db.runCommand(new Document("hello", 1)).getDate("localTime");
    long age = oldest == null ? 0 : Math.max(0, (now.getTime() - oldest.getDate("createdAt").getTime()) / 1000);
    System.out.println("wallet_outbox_oldest_pending_seconds " + age);
    System.out.println("wallet_consumer_inbox_records " + db.getCollection("wallet_event_inbox").countDocuments());
    System.out.println("wallet_consumer_conflict_records " + db.getCollection("wallet_consumer_failures").countDocuments(Filters.eq("errorCode", "EVENT_IDEMPOTENCY_CONFLICT")));
    System.out.println("wallet_outbox_unknown_records " + db.getCollection("wallet_outbox").countDocuments(Filters.eq("lastPublishOutcome", "UNKNOWN")));
  }

  private static byte[] originalBytes(String evidence) {
    if (evidence == null || !evidence.startsWith("bytes:")) throw new IllegalStateException("Original bytes unavailable");
    String[] parts = evidence.split(":", 3);
    byte[] bytes = Base64.getDecoder().decode(parts[2]);
    if (bytes.length != Integer.parseInt(parts[1])) throw new IllegalStateException("Evidence is truncated; original event cannot be replayed");
    return bytes;
  }

  private static void requireCount(String[] args, int count) {
    if (args.length != count) throw new IllegalArgumentException("Incorrect outbox command arguments");
  }

  private static String required(String key) {
    String value = System.getenv(key);
    if (value == null || value.isBlank()) throw new IllegalArgumentException("Missing environment: " + key);
    return value;
  }
}
''';

/// 原型告警起点；阈值需结合业务预算调整，不是生产 SLA。
const walletOutboxAlerts = r'''groups:
  - name: wallet-outbox
    rules:
      - alert: WalletOutboxDead
        expr: wallet_outbox_records{status="DEAD"} > 0
        for: 1m
        labels: {severity: warning}
        annotations: {summary: "Outbox requires audited reconciliation"}
      - alert: WalletOutboxBacklogAge
        expr: wallet_outbox_oldest_pending_seconds > 60
        for: 2m
        labels: {severity: warning}
        annotations: {summary: "Outbox delivery is delayed"}
      - alert: WalletConsumerQuarantined
        expr: wallet_consumer_records{status="UNRESOLVED"} > 0
        for: 1m
        labels: {severity: warning}
        annotations: {summary: "Consumer record requires original-evidence review"}
      - alert: WalletConsumerLag
        expr: wallet_consumer_lag_max > 1000
        for: 2m
        labels: {severity: warning}
        annotations: {summary: "Wallet observation consumer is lagging"}
''';
