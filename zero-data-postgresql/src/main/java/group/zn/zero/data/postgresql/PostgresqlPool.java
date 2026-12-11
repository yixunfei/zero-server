package group.zn.zero.data.postgresql;

import com.zaxxer.hikari.HikariDataSource;
import java.time.Duration;
import java.util.Objects;
import org.postgresql.ds.PGSimpleDataSource;

/** PostgreSQL 连接池装配；跨仓库共享有界物理连接，生命周期由装配方管理。 */
public final class PostgresqlPool {
    private PostgresqlPool() { }

    /**
     * 创建惰性连接池；线程安全，不立即连接服务器；返回资源必须关闭。
     *
     * @param settings 驱动连接配置。
     * @param maximumConnections 物理连接上限；必须为正。
     * @param acquisitionTimeout 等待连接上限；至少 250ms。
     * @return 调用方拥有的池；非空。
     * @throws IllegalArgumentException 池容量或超时非法时抛出。
     */
    public static HikariDataSource create(final PostgresqlDriverSettings settings, final int maximumConnections,
                                         final Duration acquisitionTimeout) {
        Objects.requireNonNull(settings, "settings");
        long timeoutMillis = Objects.requireNonNull(acquisitionTimeout, "acquisitionTimeout").toMillis();
        if (maximumConnections < 1 || timeoutMillis < 250L) {
            throw new IllegalArgumentException("pool requires positive capacity and timeout >= 250ms");
        }
        var driver = new PGSimpleDataSource();
        driver.setURL(settings.jdbcUrl());
        driver.setUser(settings.username());
        driver.setPassword(settings.password());
        return createPool(driver, maximumConnections, timeoutMillis);
    }

    /**
     * 创建业务入口拥有的有界池，保留已有更短驱动期限及认证、TLS、schema等URL语义。
     *
     * <p>借用期限按毫秒；connect/login/socket/query/cancel原生秒期限向下取整，至少一秒。
     * TLS/GSS握手期限按毫秒钳制。每项是阶段上界，不承诺多次SQL组合的总期限；不隐式重试。
     *
     * @param settings 显式连接配置；不可为空，不记录原值。
     * @param maximumConnections 连接上限，必须为1..1024。
     * @param timeout 阶段期限，必须为1秒..Integer.MAX_VALUE毫秒。
     * @return 调用方拥有的惰性池；返回后仍须实际操作验证通信，最终必须关闭。
     */
    public static HikariDataSource createBounded(final PostgresqlDriverSettings settings,
            final int maximumConnections, final Duration timeout) {
        validateCapacity(maximumConnections);
        long millis = boundedTimeoutMillis(timeout);
        return createPool(boundedDriver(settings, timeout), maximumConnections, millis);
    }

    /**
     * 组合根预检，与createBounded共用容量及原生驱动期限规则；不创建池、线程或连接。
     * @param settings 显式连接配置，预检不保留对象或打印秘密。
     * @param maximumConnections 连接上限，1..1024。
     * @param timeout 数据库阶段上限，1秒..Integer.MAX_VALUE毫秒。
     * @throws IllegalArgumentException 配置非法；实际数据库权限/通信仍须在启动时验证。
     */
    public static void validateBounded(final PostgresqlDriverSettings settings,
            final int maximumConnections, final Duration timeout) {
        validateCapacity(maximumConnections);
        boundedDriver(settings, timeout);
    }

    private static void validateCapacity(final int maximumConnections) {
        if (maximumConnections < 1 || maximumConnections > 1024) {
            throw new IllegalArgumentException("bounded pool capacity must be 1..1024");
        }
    }

    /** 纯配置构造，供契约测试核对原生期限和URI优先级；不取得连接。 */
    static PGSimpleDataSource boundedDriver(final PostgresqlDriverSettings settings, final Duration timeout) {
        Objects.requireNonNull(settings, "settings");
        long millis = boundedTimeoutMillis(timeout);
        int seconds = (int) timeout.toSeconds();
        try {
            var driver = new PGSimpleDataSource();
            driver.setURL(settings.jdbcUrl());
            driver.setUser(settings.username());
            driver.setPassword(settings.password());
            driver.setConnectTimeout(shorter(driver.getConnectTimeout(), seconds));
            driver.setLoginTimeout(shorter(driver.getLoginTimeout(), seconds));
            driver.setSocketTimeout(shorter(driver.getSocketTimeout(), seconds));
            driver.setQueryTimeout(shorter(driver.getQueryTimeout(), seconds));
            driver.setCancelSignalTimeout(shorter(driver.getCancelSignalTimeout(), seconds));
            driver.setSslResponseTimeout(shorter(driver.getSslResponseTimeout(), (int) millis));
            driver.setGssResponseTimeout(shorter(driver.getGssResponseTimeout(), (int) millis));
            return driver;
        } catch (RuntimeException failure) {
            throw new IllegalArgumentException("invalid bounded PostgreSQL driver configuration");
        }
    }

    private static long boundedTimeoutMillis(final Duration timeout) {
        Duration current = Objects.requireNonNull(timeout, "timeout");
        if (current.compareTo(Duration.ofSeconds(1)) < 0
                || current.compareTo(Duration.ofMillis(Integer.MAX_VALUE)) > 0) {
            throw new IllegalArgumentException("bounded driver timeout requires 1s..Integer.MAX_VALUE milliseconds");
        }
        return current.toMillis();
    }

    private static int shorter(final int existing, final int upper) {
        if (existing < 0) throw new IllegalArgumentException("negative driver timeout");
        return existing == 0 ? upper : Math.min(existing, upper);
    }

    private static HikariDataSource createPool(final PGSimpleDataSource driver, final int maximumConnections,
            final long timeoutMillis) {
        var pool = new HikariDataSource();
        pool.setDataSource(driver);
        pool.setMaximumPoolSize(maximumConnections);
        pool.setMinimumIdle(0);
        pool.setConnectionTimeout(timeoutMillis);
        pool.setValidationTimeout(Math.min(timeoutMillis, 5_000L));
        pool.setInitializationFailTimeout(-1L);
        return pool;
    }
}
