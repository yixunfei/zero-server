package group.zn.zero.data.postgresql;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.time.Duration;
import org.junit.jupiter.api.Test;
import org.postgresql.ds.PGSimpleDataSource;

/** 纯驱动/池配置契约；不借用连接、不访问数据库。 @author zn */
class PostgresqlPoolTest {
    private static final Duration THREE_SECONDS = Duration.ofSeconds(3);

    @Test
    void boundedDefaultsShouldLimitNativeStagesWithoutConnections() {
        var driver = PostgresqlPool.boundedDriver(settings(""), THREE_SECONDS);
        assertEquals(3, driver.getConnectTimeout());
        assertEquals(3, driver.getLoginTimeout());
        assertEquals(3, driver.getSocketTimeout());
        assertEquals(3, driver.getQueryTimeout());
        assertEquals(3, driver.getCancelSignalTimeout());
        assertEquals(3000, driver.getSslResponseTimeout());
        assertEquals(3000, driver.getGssResponseTimeout());
    }

    @Test
    void boundedDriverShouldPreserveShorterTimeoutsIdentityAndTls() {
        var driver = PostgresqlPool.boundedDriver(settings("?connectTimeout=1&socketTimeout=1"
                + "&loginTimeout=1&queryTimeout=1&cancelSignalTimeout=1&sslResponseTimeout=500"
                + "&gssResponseTimeout=600&sslmode=verify-full&ApplicationName=bounded-test"), THREE_SECONDS);
        assertEquals(1, driver.getConnectTimeout());
        assertEquals(1, driver.getLoginTimeout());
        assertEquals(1, driver.getSocketTimeout());
        assertEquals(1, driver.getQueryTimeout());
        assertEquals(1, driver.getCancelSignalTimeout());
        assertEquals(500, driver.getSslResponseTimeout());
        assertEquals(600, driver.getGssResponseTimeout());
        assertEquals("verify-full", driver.getSslMode());
        assertEquals("bounded-test", driver.getApplicationName());
        assertEquals("unit-user", driver.getUser());
        assertEquals("unit-password", driver.getPassword());
    }

    @Test
    void fractionalNativeSecondsShouldRoundDownWithinTheUpperBound() {
        var driver = PostgresqlPool.boundedDriver(settings("?socketTimeout=30"), Duration.ofMillis(1500));
        assertEquals(1, driver.getSocketTimeout());
        assertEquals(1, driver.getQueryTimeout());
        assertEquals(1, driver.getLoginTimeout());
        assertEquals(1500, driver.getSslResponseTimeout());
    }

    @Test
    void zeroAndLongUrlTimeoutsShouldBeClamped() {
        var driver = PostgresqlPool.boundedDriver(settings("?connectTimeout=0&socketTimeout=30"
                + "&loginTimeout=30&queryTimeout=30&cancelSignalTimeout=30"), THREE_SECONDS);
        assertEquals(3, driver.getConnectTimeout());
        assertEquals(3, driver.getSocketTimeout());
        assertEquals(3, driver.getLoginTimeout());
        assertEquals(3, driver.getQueryTimeout());
        assertEquals(3, driver.getCancelSignalTimeout());
    }

    @Test
    void invalidBudgetsShouldFailBeforePoolCreation() {
        assertThrows(NullPointerException.class,
                () -> PostgresqlPool.createBounded(settings(""), 1, null));
        for (Duration timeout : new Duration[] {Duration.ZERO, Duration.ofMillis(999),
                Duration.ofMillis(-1), Duration.ofMillis((long) Integer.MAX_VALUE + 1L)}) {
            assertThrows(IllegalArgumentException.class,
                    () -> PostgresqlPool.createBounded(settings(""), 1, timeout));
        }
        for (int capacity : new int[] {0, 1025}) {
            assertThrows(IllegalArgumentException.class,
                    () -> PostgresqlPool.validateBounded(settings(""), capacity, THREE_SECONDS));
            assertThrows(IllegalArgumentException.class,
                    () -> PostgresqlPool.createBounded(settings(""), capacity, THREE_SECONDS));
        }
        assertThrows(IllegalArgumentException.class,
                () -> PostgresqlPool.boundedDriver(settings("?socketTimeout=-1"), THREE_SECONDS));
        assertThrows(IllegalArgumentException.class,
                () -> PostgresqlPool.validateBounded(settings("?socketTimeout=-1"), 1, THREE_SECONDS));
        PostgresqlPool.validateBounded(settings("?socketTimeout=1"), 1, THREE_SECONDS);
    }

    @Test
    void boundedPoolShouldKeepItsOwnedPhysicalConnectionBudget() {
        try (var pool = PostgresqlPool.createBounded(settings(""), 4, THREE_SECONDS)) {
            assertEquals(4, pool.getMaximumPoolSize());
            assertEquals(0, pool.getMinimumIdle());
            assertEquals(3000L, pool.getConnectionTimeout());
            assertEquals(3, ((PGSimpleDataSource) pool.getDataSource()).getQueryTimeout());
        }
    }

    @Test
    void legacyCreateShouldKeepItsExistingNativeAndCapacitySemantics() {
        try (var pool = PostgresqlPool.create(settings(""), 2048, Duration.ofMillis(250))) {
            var driver = (PGSimpleDataSource) pool.getDataSource();
            assertEquals(2048, pool.getMaximumPoolSize());
            assertEquals(250L, pool.getConnectionTimeout());
            assertEquals(0, driver.getSocketTimeout());
            assertEquals(0, driver.getQueryTimeout());
        }
    }

    private static PostgresqlDriverSettings settings(final String query) {
        return new PostgresqlDriverSettings("jdbc:postgresql://127.0.0.1:1/probe" + query,
                "unit-user", "unit-password", "unit_table");
    }
}
