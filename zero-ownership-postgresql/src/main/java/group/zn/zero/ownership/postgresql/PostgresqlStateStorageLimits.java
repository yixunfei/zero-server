package group.zn.zero.ownership.postgresql;

/** 同一表族跨资源/代际共用的持久状态预算；不代表数据库物理磁盘上限。 @author zn */
public record PostgresqlStateStorageLimits(long stateRecords, long receiptRecords, long payloadBytes) {
    /** 默认最多一万状态、十万收据与256MiB逻辑载荷；没有无界模式。 */
    public static final PostgresqlStateStorageLimits DEFAULT = new PostgresqlStateStorageLimits(10_000, 100_000, 268_435_456);

    /** 正数边界在取得连接前校验；限制运算空间，避免计数相加溢出。 */
    public PostgresqlStateStorageLimits {
        if (stateRecords < 1 || stateRecords > 1_000_000_000L
                || receiptRecords < 1 || receiptRecords > 1_000_000_000L
                || payloadBytes < 1 || payloadBytes > (1L << 50)) {
            throw new IllegalArgumentException("invalid persistent state storage limits");
        }
    }
}
