package group.zn.zero.outbox.kafka;

import com.mongodb.ConnectionString;
import com.mongodb.MongoClientSettings;
import com.mongodb.client.MongoClient;
import com.mongodb.client.MongoClients;
import com.mongodb.client.MongoDatabase;
import group.zn.zero.game.persistence.WalletCommand;
import group.zn.zero.game.persistence.WalletDirection;
import group.zn.zero.game.persistence.WalletStatus;
import group.zn.zero.prototype.MongoGamePersistence;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Properties;
import java.util.concurrent.TimeUnit;
import org.apache.kafka.clients.admin.AdminClient;
import org.apache.kafka.clients.admin.NewTopic;
import org.bson.Document;

/** 正式验收QA资产；只有本轮新topic/空钱包DB可进入可写场景。 @author zn */
public final class WalletDeliveryFixture {
    private static final List<String> WALLET_COLLECTIONS = List.of("wallet_accounts", "wallet_ledger",
            "wallet_receipts", "wallet_outbox", "wallet_event_inbox", "wallet_change_projection",
            "wallet_consumer_failures");
    private WalletDeliveryFixture() { }

    /** 固定模式，不接受脚本、URI、密码或原始事件参数。 */
    public static void main(String[] args) {
        try {
            if (args.length != 1) throw new IllegalArgumentException("one fixture mode required");
            switch (args[0]) {
                case "prepare" -> prepare();
                case "assignments" -> assignments();
                case "seed" -> seed();
                case "verify" -> verify();
                case "snapshot" -> snapshot();
                case "broker-probe" -> brokerProbe();
                case "mongo-probe" -> mongoProbe();
                default -> throw new IllegalArgumentException("unsupported fixture mode");
            }
        } catch (Throwable failure) {
            Throwable cause = failure;
            while (cause.getCause() != null && cause.getCause() != cause) cause = cause.getCause();
            // Exception messages may contain provider configuration; never print them.
            System.out.println("DELIVERY_FIXTURE_FAILED category=" + cause.getClass().getSimpleName()
                    + (cause instanceof com.mongodb.MongoException error ? " code=" + error.getCode() : ""));
            System.exit(1);
        }
    }

    static String env(String key) {
        String value = System.getenv(key);
        if (value == null || value.isBlank()) throw new IllegalArgumentException("selected configuration missing");
        return value;
    }

    static String runId() {
        String value = env("ZERO_ACCEPTANCE_RUN_ID");
        if (!value.matches("[a-f0-9]{32}")) throw new IllegalArgumentException("invalid run id");
        return value;
    }

    static String realm() { return "qa." + runId(); }
    static long uid(int index) { return Long.parseUnsignedLong(runId().substring(0, 14), 16) + index + 1; }
    static String source() { return env("ZERO_OUTBOX_SOURCE_ID"); }
    static String topic() {
        String value = env("ZERO_OUTBOX_KAFKA_TOPIC");
        if (!value.matches("zero\\.(acceptance\\.wallet|goal026\\.delivery)\\." + runId()))
            throw new IllegalArgumentException("topic is not this acceptance run");
        return value;
    }
    static String group() {
        String value = env("ZERO_OUTBOX_KAFKA_GROUP_ID");
        if (!value.equals(topic() + ".projection")) throw new IllegalArgumentException("group identity differs");
        return value;
    }

    static MongoClient mongo() {
        return MongoClients.create(MongoClientSettings.builder()
                .applyConnectionString(new ConnectionString(env("ZERO_MONGO_URI")))
                .timeout(10, TimeUnit.SECONDS).build());
    }
    static MongoDatabase database(MongoClient client) { return client.getDatabase(env("ZERO_MONGO_DATABASE")); }

    static Map<String, Object> properties(String key) throws Exception {
        var values = new Properties();
        try (var input = Files.newBufferedReader(Path.of(env(key)), StandardCharsets.UTF_8)) {
            values.load(input);
        }
        var result = new java.util.HashMap<String, Object>();
        values.forEach((name, value) -> result.put(name.toString(), value));
        return result;
    }
    static AdminClient admin() throws Exception {
        var properties = new java.util.HashMap<>(properties("ZERO_ACCEPTANCE_ADMIN_KAFKA_PROPERTIES_FILE"));
        properties.put("bootstrap.servers", env("ZERO_OUTBOX_KAFKA_BOOTSTRAP"));
        properties.put("request.timeout.ms", "5000"); properties.put("default.api.timeout.ms", "10000");
        return AdminClient.create(properties);
    }
    static KafkaOutboxSettings settings() throws Exception {
        var properties = properties("ZERO_OUTBOX_KAFKA_PROPERTIES_FILE");
        return new KafkaOutboxSettings(env("ZERO_OUTBOX_KAFKA_BOOTSTRAP"), topic(),
                "acceptance-" + runId(), source(), group(), Duration.ofSeconds(2), properties, properties);
    }
    static void check(boolean condition, String code) {
        if (!condition) throw new IllegalStateException(code);
    }
    static WalletCommand command(int player, String transaction, long amount) {
        return new WalletCommand(realm(), uid(player), "gold", transaction, WalletDirection.CREDIT,
                amount, "acceptance", "server-user-service");
    }

    private static void prepare() throws Exception {
        try (var mongo = mongo()) {
            var db = database(mongo);
            check(db.runCommand(new Document("hello", 1)).getString("setName") != null, "replica-set-required");
            for (String name : WALLET_COLLECTIONS)
                check(db.getCollection(name).countDocuments() == 0, "existing-wallet-data-refused");
            try (var admin = admin()) {
                // No if-not-exists, deletion, alteration or implicit reuse.
                admin.createTopics(List.of(new NewTopic(topic(), 3, (short) 1)
                        .configs(Map.of("cleanup.policy", "delete")))).all().get(10, TimeUnit.SECONDS);
                var description = admin.describeTopics(List.of(topic())).allTopicNames().get(10, TimeUnit.SECONDS);
                check(description.get(topic()).partitions().size() == 3, "three-partitions-required");
            }
        }
        System.out.println("DELIVERY_PREPARED partitions=3 existingWalletRows=0");
    }

    private static void assignments() throws Exception {
        long deadline = System.nanoTime() + Duration.ofSeconds(15).toNanos();
        try (var admin = admin()) {
            do {
                var group = admin.describeConsumerGroups(List.of(group())).all().get(10, TimeUnit.SECONDS).get(group());
                if (group.members().size() == 2 && group.members().stream()
                        .allMatch(member -> !member.assignment().topicPartitions().isEmpty())) {
                    check(group.members().stream().mapToInt(member -> member.assignment().topicPartitions().size())
                            .sum() == 3, "assignment-closure");
                    System.out.println("DELIVERY_ASSIGNMENTS members=2 partitions=3 nonemptyMembers=2");
                    return;
                }
                Thread.sleep(100);
            } while (System.nanoTime() < deadline);
        }
        throw new IllegalStateException("two-consumer-assignment-timeout");
    }

    private static void seed() throws Exception {
        try (var persistence = MongoGamePersistence.open(Runnable::run)) {
            var wallet = persistence.wallet();
            // The actual user class is compiled by Maven in the generated project.
            var type = Class.forName("example.acceptance.WalletRewardService");
            var service = type.getConstructor(group.zn.zero.game.persistence.PersistentWallet.class).newInstance(wallet);
            var reward = type.getMethod("reward", String.class, long.class, String.class);
            for (int i = 0; i < 6; i++) {
                @SuppressWarnings("unchecked")
                var future = (java.util.concurrent.CompletionStage<group.zn.zero.game.persistence.WalletResult>)
                        reward.invoke(service, realm(), uid(i), "reward");
                var receipt = future.toCompletableFuture().join();
                check(receipt.balanceAfter() == 77, "user-reward-not-observed");
                var original = command(i, "reward", 77);
                check(receipt.equals(wallet.apply(original).toCompletableFuture().join()), "same-intent-replay");
                var debit = new WalletCommand(realm(), uid(i), "gold", "spend", WalletDirection.DEBIT,
                        7, "acceptance", "server-user-service");
                wallet.apply(debit).toCompletableFuture().join();
                var rejection = wallet.apply(new WalletCommand(realm(), uid(i), "gold", "reject", WalletDirection.DEBIT,
                        1000, "acceptance", "server-user-service")).toCompletableFuture().join();
                check(rejection.status() == WalletStatus.REJECTED, "rejected-intent-mutated-balance");
            }
        }
        try (var mongo = mongo()) {
            var db = database(mongo);
            check(db.getCollection("wallet_accounts").countDocuments() == 6, "account-count");
            check(db.getCollection("wallet_ledger").countDocuments() == 12, "atomic-ledger-count");
            check(db.getCollection("wallet_receipts").countDocuments() == 18, "atomic-receipt-count");
            check(db.getCollection("wallet_outbox").countDocuments() == 12, "atomic-outbox-count");
        }
        System.out.println("DELIVERY_SEEDED userReward=77 accounts=6 ledger=12 receipts=18 outbox=12");
    }

    private static void verify() throws Exception {
        try (var mongo = mongo()) {
            var db = database(mongo);
            long deadline = System.nanoTime() + Duration.ofSeconds(15).toNanos();
            while ((db.getCollection("wallet_outbox").countDocuments(new Document("status", "PUBLISHED")) != 12
                    || db.getCollection("wallet_event_inbox").countDocuments() != 12)
                    && System.nanoTime() < deadline) Thread.sleep(100);
            check(db.getCollection("wallet_outbox").countDocuments(new Document("status", "PUBLISHED")) == 12,
                    "broker-ack-is-not-published");
            check(db.getCollection("wallet_event_inbox").countDocuments() == 12, "published-is-not-applied");
            for (var account : db.getCollection("wallet_accounts").find())
                check(account.getLong("balanceMinor") == 70 && account.getLong("version") == 2, "authority-changed");
            for (var projection : db.getCollection("wallet_change_projection").find())
                check(projection.getLong("balanceAfter") == 70 && projection.getLong("accountVersion") == 2
                        && projection.getLong("observedEventCount") == 2, "projection-not-monotonic");
            check(db.getCollection("wallet_change_projection").countDocuments() == 6, "projection-count");
        }
        System.out.println("DELIVERY_VERIFIED published=12 inbox=12 projections=6 authorityBalance=70");
    }

    static List<String> authority(MongoDatabase db) {
        var rows = new ArrayList<String>();
        for (String name : List.of("wallet_accounts", "wallet_ledger", "wallet_receipts")) {
            try (var cursor = db.getCollection(name).find().sort(new Document("_id", 1)).iterator()) {
                while (cursor.hasNext()) rows.add(name + ":" + cursor.next().toJson());
            }
        }
        return rows;
    }
    private static void snapshot() throws Exception {
        try (var mongo = mongo()) {
            var db = database(mongo);
            var rows = authority(db);
            String hash = java.util.HexFormat.of().formatHex(java.security.MessageDigest.getInstance("SHA-256")
                    .digest(String.join("\n", rows).getBytes(StandardCharsets.UTF_8)));
            System.out.println("DELIVERY_AUTHORITY rows=" + rows.size() + " sha256=" + hash);
        }
    }
    private static void brokerProbe() throws Exception {
        var properties = new java.util.HashMap<>(properties("ZERO_OUTBOX_KAFKA_PROPERTIES_FILE"));
        properties.put("bootstrap.servers", env("ZERO_OUTBOX_KAFKA_BOOTSTRAP"));
        properties.put("request.timeout.ms", "3000"); properties.put("default.api.timeout.ms", "5000");
        try (var admin = AdminClient.create(properties)) {
            admin.describeTopics(List.of(topic())).allTopicNames().get(7, TimeUnit.SECONDS);
        }
        System.out.println("DELIVERY_BROKER_AUTHENTICATED");
    }
    private static void mongoProbe() {
        try (var mongo = mongo()) { database(mongo).getCollection("wallet_outbox").countDocuments(); }
        System.out.println("DELIVERY_MONGO_AUTHENTICATED");
    }
}
