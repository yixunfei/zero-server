package group.zn.zero.ownership.postgresql;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import group.zn.zero.ownership.OwnershipErrorCode;
import java.lang.reflect.Proxy;
import java.sql.SQLException;
import javax.sql.DataSource;
import org.junit.jupiter.api.Test;

/** 参数及标识边界必须在取得数据库资源前拒绝。 @author zn */
class PostgresqlStateStorageLimitsTest {
    @Test void invalidBudgetsAndTruncatedIdentifiersNeverAcquireConnection() {
        DataSource forbidden = (DataSource) Proxy.newProxyInstance(getClass().getClassLoader(), new Class<?>[]{DataSource.class},
                (proxy, method, args) -> { throw new AssertionError("database must not be accessed"); });
        for (long value : new long[]{0, -1, Long.MAX_VALUE}) {
            assertThrows(IllegalArgumentException.class, () -> new PostgresqlStateStorageLimits(value, 1, 1));
            assertThrows(IllegalArgumentException.class, () -> new PostgresqlStateStorageLimits(1, value, 1));
            assertThrows(IllegalArgumentException.class, () -> new PostgresqlStateStorageLimits(1, 1, value));
        }
        assertThrows(IllegalArgumentException.class, () -> new PostgresqlOwnershipDatabase(forbidden, "a".repeat(44)));
        assertThrows(NullPointerException.class, () -> new PostgresqlOwnershipDatabase(forbidden, "safe", null));
        PostgresqlOwnershipDatabase.existingSchema(forbidden, "a".repeat(43));
    }

    @Test void onlyKnownAtomicBudgetRejectionMapsToCapacity() {
        assertEquals(OwnershipErrorCode.STORAGE_CAPACITY,
                PostgresqlOwnershipSupport.failure("budget", new SQLException("bounded", "ZB001")).errorCode());
        assertEquals(OwnershipErrorCode.STORAGE_UNAVAILABLE,
                PostgresqlOwnershipSupport.failure("unknown", new SQLException("lost", "08006")).errorCode());
    }
}
