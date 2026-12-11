package group.zn.zero.data.postgresql;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.data.error.DataErrorCode;
import java.lang.reflect.Proxy;
import java.sql.Connection;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.concurrent.atomic.AtomicInteger;
import javax.sql.DataSource;
import org.junit.jupiter.api.Test;

class PostgresqlDataSourceTest {
    @Test
    void borrowedConnectionClosesAfterSchemaCreationAndQueryFailure() {
        var opened = new AtomicInteger();
        var closed = new AtomicInteger();
        DataSource source = (DataSource) Proxy.newProxyInstance(DataSource.class.getClassLoader(),
                new Class<?>[] {DataSource.class}, (proxy, method, arguments) -> {
                    if (!method.getName().equals("getConnection")) { throw new AssertionError(method); }
                    opened.incrementAndGet();
                    return connection(closed, true);
                });
        var store = new PostgresqlDriverEnvelopeStore("tenant", "balances", "records", source);
        assertEquals(1, opened.get());
        assertEquals(1, closed.get());
        assertThrows(ZeroException.class, () -> store.findById("id"));
        assertEquals(2, opened.get());
        assertEquals(2, closed.get());
        assertThrows(IllegalArgumentException.class,
                () -> new PostgresqlDriverEnvelopeStore("tenant", "balances", "unsafe;drop", source));
        assertEquals(2, opened.get(), "invalid table must fail before borrowing a connection");
    }

    @Test
    void manualTransactionConnectionsAreRejectedAndReturnedWithoutCommitting() {
        var closed = new AtomicInteger();
        DataSource source = (DataSource) Proxy.newProxyInstance(DataSource.class.getClassLoader(),
                new Class<?>[] {DataSource.class}, (proxy, method, arguments) -> {
                    if (!method.getName().equals("getConnection")) { throw new AssertionError(method); }
                    return connection(closed, false);
                });
        assertThrows(ZeroException.class, () -> new PostgresqlDriverEnvelopeStore("tenant", "balances", "records", source));
        assertEquals(1, closed.get());
    }

    @Test
    void existingTableFactoryOnlyPerformsAReadProbeAndReturnsTheConnection() {
        var closed = new AtomicInteger();
        var probes = new AtomicInteger();
        var source = existingTableSource(closed, probes, false);
        try (var factory = new PostgresqlDataAdapter().repositoryFactoryForExistingTable(source, "records", Runnable::run)) {
            assertEquals(1, probes.get());
            assertEquals(1, closed.get());
        }
        assertEquals(1, closed.get());
    }

    @Test
    void existingTableFailureIsSanitizedAndDoesNotTryToCreateTheTable() {
        var closed = new AtomicInteger();
        var probes = new AtomicInteger();
        var source = existingTableSource(closed, probes, true);
        var adapter = new PostgresqlDataAdapter();
        assertThrows(IllegalArgumentException.class,
                () -> adapter.repositoryFactoryForExistingTable(source, "unsafe;drop", Runnable::run));
        assertEquals(0, closed.get());
        var failure = assertThrows(ZeroException.class,
                () -> adapter.repositoryFactoryForExistingTable(source, "records", Runnable::run));
        assertEquals(DataErrorCode.BACKEND_UNAVAILABLE, failure.errorCode());
        assertEquals("postgresql repository table probe failed", failure.getMessage());
        assertEquals(null, failure.getCause());
        assertEquals(1, probes.get());
        assertEquals(1, closed.get());
    }

    private static DataSource existingTableSource(final AtomicInteger closed, final AtomicInteger probes,
            final boolean missing) {
        return (DataSource) Proxy.newProxyInstance(DataSource.class.getClassLoader(), new Class<?>[] {DataSource.class},
                (proxy, method, arguments) -> {
                    if (!method.getName().equals("getConnection")) throw new AssertionError(method);
                    return Proxy.newProxyInstance(Connection.class.getClassLoader(), new Class<?>[] {Connection.class},
                            (connection, operation, parameters) -> switch (operation.getName()) {
                                case "getAutoCommit" -> true;
                                case "createStatement" -> probeStatement(probes, missing);
                                case "close" -> { closed.incrementAndGet(); yield null; }
                                default -> throw new AssertionError(operation);
                            });
                });
    }

    private static Statement probeStatement(final AtomicInteger probes, final boolean missing) {
        return (Statement) Proxy.newProxyInstance(Statement.class.getClassLoader(), new Class<?>[] {Statement.class},
                (statement, operation, parameters) -> {
                    if (operation.getName().equals("close")) return null;
                    if (!operation.getName().equals("executeQuery")) throw new AssertionError(operation);
                    assertEquals("select namespace, collection, id, version, schema_version, codec_version, "
                            + "updated_at_epoch_millis, payload from \"records\" where false", parameters[0]);
                    probes.incrementAndGet();
                    if (missing) throw new SQLException("synthetic missing table in protected database");
                    return Proxy.newProxyInstance(ResultSet.class.getClassLoader(), new Class<?>[] {ResultSet.class},
                            (result, action, arguments) -> {
                                if (action.getName().equals("close")) return null;
                                throw new AssertionError(action);
                            });
                });
    }

    private static Connection connection(final AtomicInteger closed, final boolean autoCommit) {
        return (Connection) Proxy.newProxyInstance(Connection.class.getClassLoader(), new Class<?>[] {Connection.class},
                (proxy, method, arguments) -> switch (method.getName()) {
                    case "getAutoCommit" -> autoCommit;
                    case "createStatement" -> Proxy.newProxyInstance(Statement.class.getClassLoader(),
                            new Class<?>[] {Statement.class}, (statement, operation, parameters) -> {
                                if (operation.getName().equals("executeUpdate")) { return 0; }
                                if (operation.getName().equals("close")) { return null; }
                                throw new AssertionError(operation);
                            });
                    case "prepareStatement" -> throw new SQLException("synthetic query failure");
                    case "close" -> { closed.incrementAndGet(); yield null; }
                    default -> throw new AssertionError(method);
                });
    }
}
