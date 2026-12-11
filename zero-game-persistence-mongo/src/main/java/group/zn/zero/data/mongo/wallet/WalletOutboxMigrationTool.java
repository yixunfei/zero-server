package group.zn.zero.data.mongo.wallet;

import com.mongodb.client.MongoClients;
import com.mongodb.client.MongoDatabase;
import com.mongodb.client.MongoCollection;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import org.bson.Document;

/** 受控命令行入口：默认 dry-run，只有显式 --apply 才写 Mongo。 @author zn */
public final class WalletOutboxMigrationTool {
    private WalletOutboxMigrationTool() { }

    /** 读取 ZERO_MONGO_URI、ZERO_MONGO_DATABASE、ZERO_OUTBOX_SOURCE_ID；不打印凭据。 */
    public static void main(String[] args) {
        boolean dryRun = args.length == 0 || !"--apply".equals(args[0]);
        String uri = required("ZERO_MONGO_URI");
        String database = required("ZERO_MONGO_DATABASE");
        String source = required("ZERO_OUTBOX_SOURCE_ID");
        try (var client = MongoClients.create(uri)) {
            MongoDatabase db = client.getDatabase(database);
            Snapshot before = snapshot(db);
            var migration = new MongoWalletOutboxMigration(db, source);
            int total = migration.migrateAll(dryRun);
            Snapshot after = snapshot(db);
            if (!before.equals(after)) throw new IllegalStateException("wallet authority collections changed during outbox migration");
            System.out.println((dryRun ? "DRY_RUN" : "APPLIED") + " legacy outbox records=" + total);
            System.out.println("wallet_accounts=" + before.accounts().count() + "/" + before.accounts().hash()
                    + " wallet_ledger=" + before.ledger().count() + "/" + before.ledger().hash()
                    + " wallet_receipts=" + before.receipts().count() + "/" + before.receipts().hash());
            if (dryRun) System.out.println("Re-run with --apply only after backup, writer stop, and authority-collection hash capture.");
        }
    }

    private static String required(String name) {
        String value = System.getenv(name);
        if (value == null || value.isBlank()) throw new IllegalStateException(name + " is required");
        return value;
    }

    private static Snapshot snapshot(MongoDatabase database) {
        return new Snapshot(snapshot(database.getCollection("wallet_accounts")),
                snapshot(database.getCollection("wallet_ledger")), snapshot(database.getCollection("wallet_receipts")));
    }

    private static CollectionSnapshot snapshot(MongoCollection<Document> collection) {
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            long count = 0;
            for (Document document : collection.find().sort(new Document("_id", 1))) {
                digest.update(document.toJson().getBytes(StandardCharsets.UTF_8));
                digest.update((byte) '\n');
                count++;
            }
            return new CollectionSnapshot(count, HexFormat.of().formatHex(digest.digest()));
        } catch (NoSuchAlgorithmException impossible) {
            throw new IllegalStateException("SHA-256 is unavailable", impossible);
        }
    }

    private record Snapshot(CollectionSnapshot accounts, CollectionSnapshot ledger, CollectionSnapshot receipts) { }
    private record CollectionSnapshot(long count, String hash) { }
}
