package group.zn.zero.ownership.postgresql;

/** 一次数据库读取的持久预算快照；只读、无秘密，不预留后续写入额度。 @author zn */
public record PostgresqlStateStorageUsage(long stateRecords, long receiptRecords, long payloadBytes,
        PostgresqlStateStorageLimits limits) { }
