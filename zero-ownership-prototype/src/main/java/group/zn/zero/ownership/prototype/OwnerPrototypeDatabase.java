package group.zn.zero.ownership.prototype;

import group.zn.zero.ownership.postgresql.OwnershipPayloadCodec;
import group.zn.zero.ownership.postgresql.PostgresqlFencedStateStore;
import group.zn.zero.ownership.postgresql.PostgresqlOwnershipDatabase;
import group.zn.zero.ownership.postgresql.PostgresqlOwnershipRouter;
import group.zn.zero.ownership.postgresql.PostgresqlOwnershipStore;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import org.postgresql.ds.PGSimpleDataSource;

/** 绑定同一数据库事务边界，配置不允许 lease 与状态存储分离。 @author zn */
final class OwnerPrototypeDatabase {
    /** 同一权威数据库上的租约。 */
    final PostgresqlOwnershipStore owners;
    /** 同一权威数据库上的路由。 */
    final PostgresqlOwnershipRouter routes;
    /** 同一权威数据库上的原子状态与收据。 */
    final PostgresqlFencedStateStore<String> states;

    OwnerPrototypeDatabase(final OwnerPrototypeSettings config) {
        this(config, true);
    }

    /** 查询仅绑定已有schema，不发DDL或获取租约。 */
    static OwnerPrototypeDatabase forReceiptLookup(final OwnerPrototypeSettings config) {
        return new OwnerPrototypeDatabase(config, false);
    }

    private OwnerPrototypeDatabase(final OwnerPrototypeSettings config, final boolean initialize) {
        var source = new PGSimpleDataSource();
        source.setURL(config.value("databaseUrl")); source.setUser(config.value("databaseUser"));
        try {
            byte[] password = OwnerPrototypeSettings.read(Path.of(config.value("databasePasswordFile")), 512);
            try { source.setPassword(StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(password)).toString().strip()); }
            finally { java.util.Arrays.fill(password, (byte) 0); }
        } catch (IOException failure) { throw OwnerPrototypeSettings.invalid(); }
        source.setConnectTimeout(3); source.setSocketTimeout(5);
        source.setOptions("-c statement_timeout=4000 -c lock_timeout=3000");
        var database = initialize ? new PostgresqlOwnershipDatabase(source, config.value("tablePrefix"))
                : PostgresqlOwnershipDatabase.existingSchema(source, config.value("tablePrefix"));
        owners = new PostgresqlOwnershipStore(database);
        routes = new PostgresqlOwnershipRouter(database);
        states = new PostgresqlFencedStateStore<>(database, new TextCodec());
    }

    /** 与协议同样的严格 UTF-8 状态映射，不接受持久层损坏文本。 */
    private static final class TextCodec implements OwnershipPayloadCodec<String> {
        /** 返回私有有序非空数组；线程安全。 */
        @Override public byte[] encode(final String value) { return value.getBytes(StandardCharsets.UTF_8); }
        /** 严格解码，无状态变更；损坏数据明确拒绝。 */
        @Override public String decode(final byte[] payload) {
            try { return StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(payload)).toString(); }
            catch (java.nio.charset.CharacterCodingException failure) {
                throw new group.zn.zero.ownership.OwnershipException(group.zn.zero.ownership.OwnershipErrorCode.STORAGE_UNAVAILABLE,
                        "invalid stored state encoding", failure);
            }
        }
    }
}
