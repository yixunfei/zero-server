package group.zn.zero.ownership.postgresql;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;

/** 表族内共享的事务预算；只维护状态和提交收据，不自动淘汰历史。 @author zn */
final class PostgresqlStateStorageBudget {
    private PostgresqlStateStorageBudget() { }

    /** 精确表锁阻止旧路径并发写入；安装和首次计数失败全部回滚。 */
    static void configure(final PostgresqlOwnershipDatabase database, final PostgresqlStateStorageLimits limits) {
        try (Connection connection = database.connection()) {
            boolean original = connection.getAutoCommit();
            connection.setAutoCommit(false);
            try {
                install(connection, database, limits);
                connection.commit();
            } catch (SQLException | RuntimeException failure) {
                PostgresqlOwnershipSupport.rollback(connection, failure);
                throw failure;
            } finally {
                connection.setAutoCommit(original);
            }
        } catch (SQLException failure) {
            throw PostgresqlOwnershipSupport.failure("PostgreSQL storage budget configuration failed", failure);
        }
    }

    private static void install(final Connection connection, final PostgresqlOwnershipDatabase db,
            final PostgresqlStateStorageLimits limits) throws SQLException {
        try (Statement statement = connection.createStatement()) {
            // 与提交先锁lease再写状态/收据的顺序一致；不对整个数据库加锁。
            statement.execute("lock table " + db.ownershipTable() + ", " + db.stateTable() + ", " + db.requestTable()
                    + " in share row exclusive mode");
            statement.execute("create table if not exists " + db.budgetTable() + " (id integer primary key check(id=1),"
                    + " states bigint not null check(states>=0), receipts bigint not null check(receipts>=0),"
                    + " payload_bytes bigint not null check(payload_bytes>=0),"
                    + " max_states bigint not null check(max_states>0), max_receipts bigint not null check(max_receipts>0),"
                    + " max_bytes bigint not null check(max_bytes>0))");
        }
        initializeCounter(connection, db, limits);
        reconcileLimits(connection, db, limits);
        installTriggers(connection, db);
    }

    /** 首次升级扫描一次现存数据；已有预算随后只读取持久计数。 */
    private static void initializeCounter(final Connection connection, final PostgresqlOwnershipDatabase db,
            final PostgresqlStateStorageLimits limits) throws SQLException {
        try (Statement query = connection.createStatement(); ResultSet present = query.executeQuery(
                "select id from " + db.budgetTable() + " where id=1")) {
            if (present.next()) return;
        }
        String sql = "insert into " + db.budgetTable() + " (id,states,receipts,payload_bytes,max_states,max_receipts,max_bytes)"
                + " select 1,s.n,r.n,s.bytes+r.bytes,?,?,? from"
                + " (select count(*) n,coalesce(sum(octet_length(payload)),0) bytes from " + db.stateTable() + ") s,"
                + " (select count(*) n,coalesce(sum(coalesce(octet_length(request_payload),0)"
                + "+coalesce(octet_length(result_payload),0)),0) bytes from " + db.requestTable() + ") r";
        try (PreparedStatement statement = connection.prepareStatement(sql)) {
            bindLimits(statement, limits); statement.executeUpdate();
        }
    }

    private static void reconcileLimits(final Connection connection, final PostgresqlOwnershipDatabase db,
            final PostgresqlStateStorageLimits limits) throws SQLException {
        var usage = read(connection, db);
        if (usage.stateRecords() > limits.stateRecords() || usage.receiptRecords() > limits.receiptRecords()
                || usage.payloadBytes() > limits.payloadBytes()) {
            throw new IllegalArgumentException("existing state storage exceeds configured budget; preserve data and increase limits");
        }
        if (usage.limits().equals(limits)) return;
        try (Statement statement = connection.createStatement(); ResultSet active = statement.executeQuery(
                "select 1 from " + db.ownershipTable() + " where expires_at>clock_timestamp() limit 1")) {
            if (active.next()) throw new IllegalArgumentException("state storage limits differ while an owner is active");
        }
        try (PreparedStatement statement = connection.prepareStatement("update " + db.budgetTable()
                + " set max_states=?,max_receipts=?,max_bytes=? where id=1")) {
            bindLimits(statement, limits); statement.executeUpdate();
        }
    }

    private static void bindLimits(final PreparedStatement statement, final PostgresqlStateStorageLimits limits) throws SQLException {
        statement.setLong(1, limits.stateRecords()); statement.setLong(2, limits.receiptRecords()); statement.setLong(3, limits.payloadBytes());
    }

    /** 完整名称固定到实际schema；函数使用调用者权限，不创建提权入口。 */
    private static void installTriggers(final Connection connection, final PostgresqlOwnershipDatabase db) throws SQLException {
        String schema = '"' + connection.getSchema().replace("\"", "\"\"") + '"';
        String function = schema + "." + db.budgetFunction();
        String budget = schema + "." + db.budgetTable();
        String body = "create or replace function " + function + "() returns trigger language plpgsql as $zero_budget$ "
                + "declare s bigint:=0; r bigint:=0; b bigint:=0; begin "
                + "if TG_ARGV[0]='state' then "
                + " if TG_OP<>'DELETE' then b:=b+coalesce(octet_length(NEW.payload),0); end if;"
                + " if TG_OP<>'INSERT' then b:=b-coalesce(octet_length(OLD.payload),0); end if;"
                + " if TG_OP='INSERT' then s:=1; elsif TG_OP='DELETE' then s:=-1; end if;"
                + "else "
                + " if TG_OP<>'DELETE' then b:=b+coalesce(octet_length(NEW.request_payload),0)+coalesce(octet_length(NEW.result_payload),0); end if;"
                + " if TG_OP<>'INSERT' then b:=b-coalesce(octet_length(OLD.request_payload),0)-coalesce(octet_length(OLD.result_payload),0); end if;"
                + " if TG_OP='INSERT' then r:=1; elsif TG_OP='DELETE' then r:=-1; end if; end if;"
                + " update " + budget + " set states=states+s,receipts=receipts+r,payload_bytes=payload_bytes+b"
                + " where id=1 and states+s between 0 and max_states and receipts+r between 0 and max_receipts"
                + " and payload_bytes+b between 0 and max_bytes;"
                + " if not found then raise exception 'persistent state budget exhausted or inconsistent' using errcode='ZB001'; end if;"
                + " return null; end; $zero_budget$";
        try (Statement statement = connection.createStatement()) {
            statement.execute(body);
            for (String kind : new String[] {"state", "receipt"}) {
                String table = "state".equals(kind) ? db.stateTable() : db.requestTable();
                requireOwnedTrigger(connection, table, function);
                // 延迟到commit内执行，预算锁不跨越后续客户端SQL往返；失败仍回滚整笔事务。
                // PostgreSQL不支持replace constraint trigger；已持精确表锁且DDL同事务回滚。
                statement.execute("drop trigger if exists zero_state_budget on " + table);
                statement.execute("create constraint trigger zero_state_budget after insert or update or delete on " + table
                        + " deferrable initially deferred"
                        + " for each row execute function " + function + "('" + kind + "')");
            }
        }
    }

    private static void requireOwnedTrigger(final Connection connection, final String table, final String function) throws SQLException {
        try (PreparedStatement statement = connection.prepareStatement("select 1 from pg_catalog.pg_trigger"
                + " where tgname='zero_state_budget' and tgrelid=?::regclass and tgfoid<>?::regprocedure")) {
            statement.setString(1, table); statement.setString(2, function + "()");
            try (ResultSet result = statement.executeQuery()) {
                if (result.next()) throw new SQLException("unrecognized trigger uses reserved state budget name", "ZB003");
            }
        }
    }

    static PostgresqlStateStorageUsage read(final Connection connection, final PostgresqlOwnershipDatabase db) throws SQLException {
        try (Statement statement = connection.createStatement(); ResultSet result = statement.executeQuery(
                "select states,receipts,payload_bytes,max_states,max_receipts,max_bytes from " + db.budgetTable() + " where id=1")) {
            if (!result.next()) throw new SQLException("persistent state budget is absent", "ZB002");
            return new PostgresqlStateStorageUsage(result.getLong(1), result.getLong(2), result.getLong(3),
                    new PostgresqlStateStorageLimits(result.getLong(4), result.getLong(5), result.getLong(6)));
        }
    }
}
