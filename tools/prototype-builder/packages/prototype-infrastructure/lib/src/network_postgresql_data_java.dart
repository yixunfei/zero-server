import 'network_persistent_document_java.dart';

/// PostgreSQL唯一池、启动探测与旧生命周期输出保持不变。
final networkPostgresqlDataMainJava = persistentNetworkDocumentMainJava(
  imports: r'''import com.zaxxer.hikari.HikariDataSource;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.data.json.DocumentErrorCode;
import group.zn.zero.data.json.JsonDocumentApi;
import group.zn.zero.data.json.JsonDocumentRepository;
import group.zn.zero.data.postgresql.PostgresqlDriverEnvelopeStore;
import group.zn.zero.data.postgresql.PostgresqlDriverSettings;
import group.zn.zero.data.postgresql.PostgresqlPool;
import group.zn.zero.net.ServerType;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.prototype.handler.GreetingService;
import group.zn.zero.prototype.handler.HandlerServer;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.Map;
import java.util.Objects;
import java.util.function.Function;
import org.postgresql.ds.PGSimpleDataSource;

''',
  resourceField: r'''    /** 单池最多8连接，跨传输共用。 */
    private final HikariDataSource pool;
''',
  acquireResource:
      r'''        pool = PostgresqlPool.create(settings, 8, Duration.ofSeconds(3));''',
  initializeApi:
      r'''            var driver = (PGSimpleDataSource) pool.getDataSource();
            driver.setConnectTimeout(2);
            driver.setSocketTimeout(2);
            driver.setCancelSignalTimeout(1);
            driver.setApplicationName("zero-network-document:" + settings.tableName());
            pool.setConnectionInitSql("SET statement_timeout = 2000; SET lock_timeout = 2000");
            // 构造store会实际取得连接并初始化表；不把惰性池创建冒充启动成功。
            var store = new PostgresqlDriverEnvelopeStore("postgresql-v1", "documents", settings.tableName(), pool);
            // 既有同名表也必须能按信封列读取；CREATE IF NOT EXISTS不能证明结构兼容。
            store.findById("startup-probe");
            var api = new JsonDocumentApi(Map.of("documents", new JsonDocumentRepository("postgresql-v1", "documents", store)));
''',
  constructorDocumentation: r'''    /** 完整校验后创建池、初始化表、创建业务，最后监听；失败反向释放。
     * @param ports 与生成选择相同的TCP/WS端口，复制且不修改输入
     * @param settings 外部数据库配置；仅用于建立本实例的资源，不记录原值
     * @param factory 启动线程调用一次；借用线程安全API，返回非空线程安全业务
     * @throws RuntimeException 配置、连接、工厂或绑定失败；不回滚已提交数据
     */
''',
  classDocumentation:
      r'''/** PostgreSQL文档与本机业务入口；构造/关闭串行，实例拥有池及网络资源。 @author zn */''',
  settingsType: r'''PostgresqlDriverSettings''',
  className: r'''NetworkPostgresqlDataMain''',
  resource: r'''pool''',
  settingsExpression: r'''PostgresqlDriverSettings.fromSystemProperties()''',
  shutdownName: r'''network-postgresql-data-shutdown''',
  errorMarker: r'''NETWORK_POSTGRESQL_DATA_FAILED''',
);
