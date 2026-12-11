package group.zn.zero.data.mongo;

import com.mongodb.ConnectionString;
import com.mongodb.MongoClientSettings;
import com.mongodb.client.MongoClient;
import com.mongodb.client.MongoClients;
import com.mongodb.client.MongoDatabase;
import group.zn.zero.data.adapter.AbstractRepositoryAdapter;
import group.zn.zero.data.envelope.ZeroDataEntityCodec;
import group.zn.zero.data.envelope.EnvelopeRepositoryFactory;
import group.zn.zero.data.envelope.ObservedEnvelopeStore;
import group.zn.zero.data.envelope.ZeroDataEnvelopeCrudRepository;
import group.zn.zero.data.mapping.ZeroDataObjectMetadata;
import group.zn.zero.data.model.VersionedEntity;
import group.zn.zero.protocol.codec.ZeroPayloadCodec;
import java.time.Duration;
import java.util.Objects;
import java.util.concurrent.Executor;
import java.util.concurrent.TimeUnit;

/**
 * MongoDB 数据适配器。
 *
 * <p>在组合根按启动预算创建 MongoClient，用目标数据库及 IO 执行器构造 repositoryFactory。
 * 不同数据域的集合应在装配时确定，仓库与客户端要按依赖顺序关闭。</p>
 *
 * @author zn
 */
public final class MongoDataAdapter extends AbstractRepositoryAdapter {

    /**
     * 创建 MongoDB 数据适配器。
     */
    public MongoDataAdapter() {
        super("mongo");
    }

    /** The caller owns the client and must close this factory before releasing that client. */
    public EnvelopeRepositoryFactory repositoryFactory(
            final MongoClient client, final String databaseName, final Executor ioExecutor) {
        return repositoryFactory(client, databaseName, ioExecutor, null);
    }

    /** Creates a driver repository with optional per-operation observation. */
    public EnvelopeRepositoryFactory repositoryFactory(final MongoClient client,
            final String databaseName, final Executor ioExecutor,
            final ObservedEnvelopeStore.Observer observer) {
        Objects.requireNonNull(client, "client");
        Objects.requireNonNull(databaseName, "databaseName");
        return new EnvelopeRepositoryFactory(metadata -> {
            var store = new MongoDriverEnvelopeStore(
                    client.getDatabase(databaseName), metadata.namespace(), metadata.collection());
            return observer == null ? store : new ObservedEnvelopeStore(store, observer);
        }, ioExecutor);
    }

    /**
     * 注册基于 zcode 信封的 MongoDB Repository。
     *
     * @param name 仓库名称；不可为空。
     * @param metadata 映射元数据；不可为空。
     * @param payloadCodec payload codec；不可为空。
     * @param codecVersion payload codec 版本；必须大于 0。
     * @param <ID> 主键类型。
     * @param <T> 实体类型。
     * @return 已注册仓库；不可为空；线程安全。
     */
    public <ID, T extends VersionedEntity<ID>> ZeroDataEnvelopeCrudRepository<ID, T> registerZcodeRepository(
            final String name,
            final ZeroDataObjectMetadata metadata,
            final ZeroPayloadCodec<T> payloadCodec,
            final int codecVersion, final Executor ioExecutor) {
        ZeroDataEntityCodec<ID, T> entityCodec = new ZeroDataEntityCodec<>(
                Objects.requireNonNull(metadata, "metadata"),
                Objects.requireNonNull(payloadCodec, "payloadCodec"),
                codecVersion);
        ZeroDataEnvelopeCrudRepository<ID, T> repository =
                new ZeroDataEnvelopeCrudRepository<>(entityCodec, new MongoDataEnvelopeStore(), ioExecutor);
        registerRepository(name, repository);
        return repository;
    }

    /**
     * 注册基于 MongoDB driver 的 zcode Repository。
     *
     * @param name 仓库名称；不可为空。
     * @param client MongoDB client；不可为空。
     * @param databaseName 数据库名称；不可为空。
     * @param metadata 映射元数据；不可为空。
     * @param payloadCodec payload codec；不可为空。
     * @param codecVersion payload codec 版本；必须大于 0。
     * @param <ID> 主键类型。
     * @param <T> 实体类型。
     * @return 已注册仓库；不可为空；线程安全。
     */
    public <ID, T extends VersionedEntity<ID>> ZeroDataEnvelopeCrudRepository<ID, T> registerDriverRepository(
            final String name,
            final MongoClient client,
            final String databaseName,
            final ZeroDataObjectMetadata metadata,
            final ZeroPayloadCodec<T> payloadCodec,
            final int codecVersion, final Executor ioExecutor) {
        ZeroDataObjectMetadata currentMetadata = Objects.requireNonNull(metadata, "metadata");
        MongoDatabase database = Objects.requireNonNull(client, "client")
                .getDatabase(Objects.requireNonNull(databaseName, "databaseName"));
        ZeroDataEntityCodec<ID, T> entityCodec = new ZeroDataEntityCodec<>(
                currentMetadata,
                Objects.requireNonNull(payloadCodec, "payloadCodec"),
                codecVersion);
        ZeroDataEnvelopeCrudRepository<ID, T> repository = new ZeroDataEnvelopeCrudRepository<>(
                entityCodec,
                new MongoDriverEnvelopeStore(database, currentMetadata.namespace(), currentMetadata.collection()), ioExecutor);
        registerRepository(name, repository);
        return repository;
    }

    /**
     * 创建 MongoDB client。
     *
     * @param settings MongoDB driver 连接配置；不可为空。
     * @return MongoDB client；不可为空；调用方负责关闭。
     */
    public MongoClient createClient(final MongoDriverSettings settings) {
        return MongoClients.create(Objects.requireNonNull(settings, "settings").connectionString());
    }

    /**
     * 使用统一原生超时创建 MongoDB client。
     *
     * <p>超时同时覆盖 server selection、socket connect 与 socket read；MongoDB driver 仅支持毫秒精度，
     * 小于一毫秒的正数会按一毫秒处理。
     *
     * @param settings MongoDB driver 连接配置；不可为空。
     * @param timeout 原生操作超时；必须为正数。
     * @return MongoDB client；不可为空；调用方负责关闭；线程安全。
     * @throws NullPointerException 当配置或超时为空时抛出。
     * @throws IllegalArgumentException 当超时非正数或连接串非法时抛出；异常不会回显连接串。
     */
    public MongoClient createClient(final MongoDriverSettings settings, final Duration timeout) {
        return MongoClients.create(createClientSettings(settings, timeout));
    }

    /**
     * 为有界业务入口创建独占 client；调用方在停止准入及排空业务后关闭。
     *
     * <p>池预算按每个 Mongo 服务端计算，最多两个并行建连；不预热连接。操作总期限同时约束
     * 选择、等待连接与 IO，各原生阶段也有相同上限。驱动监控连接独立于业务池预算。
     * 禁止驱动自动重试读写，保留 URI 的认证、TLS、拓扑及确认写策略，拒绝不确认写。
     * 等待者数量由调用方的在途预算约束；本方法仅限制每个等待者的时间。
     *
     * @param settings 显式连接配置；不可为空，不记录原值
     * @param timeout 单次操作及原生阶段期限；正数，最小一毫秒
     * @param maxConnections 每服务端业务池上限，必须为 1..1024
     * @return 线程安全 client；调用方独占关闭责任，不在构造成功时保证已通信
     * @throws IllegalArgumentException 参数、URI 或确认写策略无效；不回显秘密
     */
    public MongoClient createBoundedClient(final MongoDriverSettings settings,
            final Duration timeout, final int maxConnections) {
        return MongoClients.create(createBoundedClientSettings(settings, timeout, maxConnections));
    }

    /** 纯构建配置；先校验再取资源，供同包契约测试核对预算与 URI 优先级。 */
    MongoClientSettings createBoundedClientSettings(final MongoDriverSettings settings,
            final Duration timeout, final int maxConnections) {
        if (maxConnections < 1 || maxConnections > 1024) {
            throw new IllegalArgumentException("maxConnections must be 1..1024");
        }
        MongoClientSettings base = createClientSettings(settings, timeout);
        if (!base.getWriteConcern().isAcknowledged()) {
            throw new IllegalArgumentException("acknowledged MongoDB writes are required");
        }
        int timeoutMillis = nativeTimeoutMillis(timeout);
        return MongoClientSettings.builder(base)
                .retryReads(false).retryWrites(false)
                .timeout(timeoutMillis, TimeUnit.MILLISECONDS)
                .applyToConnectionPoolSettings(builder -> builder
                        .minSize(0).maxSize(maxConnections).maxConnecting(Math.min(2, maxConnections))
                        .maxWaitTime(timeoutMillis, TimeUnit.MILLISECONDS))
                .build();
    }

    /**
     * 构造应用原生超时后的 MongoDB client settings。
     *
     * @param settings MongoDB driver 连接配置；不可为空。
     * @param timeout 原生操作超时；必须为正数。
     * @return client settings；不可为空；不可变；线程安全。
     */
    MongoClientSettings createClientSettings(final MongoDriverSettings settings, final Duration timeout) {
        MongoDriverSettings checkedSettings = Objects.requireNonNull(settings, "settings");
        int timeoutMillis = nativeTimeoutMillis(timeout);
        ConnectionString connectionString = parseConnectionString(checkedSettings.connectionString());
        return MongoClientSettings.builder()
                .applyConnectionString(connectionString)
                .applyToClusterSettings(builder -> builder.serverSelectionTimeout(
                        timeoutMillis,
                        TimeUnit.MILLISECONDS))
                .applyToSocketSettings(builder -> builder
                        .connectTimeout(timeoutMillis, TimeUnit.MILLISECONDS)
                        .readTimeout(timeoutMillis, TimeUnit.MILLISECONDS))
                .build();
    }

    private ConnectionString parseConnectionString(final String value) {
        try {
            return new ConnectionString(value);
        } catch (RuntimeException ex) {
            throw new IllegalArgumentException("invalid MongoDB connection string");
        }
    }

    private int nativeTimeoutMillis(final Duration timeout) {
        Duration checked = Objects.requireNonNull(timeout, "timeout");
        if (checked.isZero() || checked.isNegative()) {
            throw new IllegalArgumentException("timeout must be positive");
        }
        Duration maximum = Duration.ofMillis(Integer.MAX_VALUE);
        if (checked.compareTo(maximum) >= 0) {
            return Integer.MAX_VALUE;
        }
        return (int) Math.max(1L, checked.toMillis());
    }
}
