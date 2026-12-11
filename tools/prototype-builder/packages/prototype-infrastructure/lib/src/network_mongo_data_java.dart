import 'network_persistent_document_java.dart';

/// Mongo仅声明client配置/探测差异，复用持久网络根的预算、回滚和关闭。
final networkMongoDataMainJava = persistentNetworkDocumentMainJava(
  className: 'NetworkMongoDataMain',
  resource: 'client',
  settingsType: 'MongoDriverSettings',
  settingsExpression: 'readSettings()',
  shutdownName: 'network-mongo-data-shutdown',
  errorMarker: 'NETWORK_MONGO_DATA_FAILED',
  classDocumentation:
      '/** Mongo文档与本机业务入口；构造/关闭串行，实例拥有唯一client及网络资源。 @author zn */',
  closeDocumentation: '封准入、排空网络业务并关闭执行域后释放client；失败聚合，保留中断。',
  imports: r'''import com.mongodb.client.MongoClient;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.data.json.DocumentErrorCode;
import group.zn.zero.data.json.JsonDocumentApi;
import group.zn.zero.data.json.JsonDocumentRepository;
import group.zn.zero.data.mongo.MongoDataAdapter;
import group.zn.zero.data.mongo.MongoDriverEnvelopeStore;
import group.zn.zero.data.mongo.MongoDriverSettings;
import group.zn.zero.net.ServerType;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.prototype.handler.GreetingService;
import group.zn.zero.prototype.handler.HandlerServer;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.Map;
import java.util.Objects;
import java.util.function.Function;

''',
  resourceField: r'''    /** 本实例独占client；每服务端最多8业务连接，监控连接由driver另行管理。 */
    private final MongoClient client;
''',
  extraConstructors: r'''    /** 常用固定documents域；其余参数、资源和线程契约同完整构造器。
     * @param ports 与生成选择完全相同的TCP/WS端口
     * @param settings 显式外部连接配置
     * @param factory 启动线程调用一次，借用线程安全API
     */
    public NetworkMongoDataMain(final Map<ServerType, Integer> ports,
            final MongoDriverSettings settings, final Function<JsonDocumentApi, GreetingService> factory) {
        this(ports, settings, "documents", factory);
    }

''',
  constructorDocumentation: r'''    /** 完整校验后创建唯一client、真实读取探测、创建业务，最后监听；失败反向释放。
     * @param ports 与生成选择相同的TCP/WS端口，复制且不修改输入
     * @param settings 外部数据库配置；不记录原值，不采用缺省本机库
     * @param domain 显式隔离的逻辑域/collection，1..48个ASCII标识字符；默认documents
     * @param factory 启动线程调用一次；借用线程安全API，返回非空线程安全业务
     * @throws RuntimeException 配置、探测、工厂或绑定失败；不回滚已提交数据
     */
''',
  additionalParameters: ' final String domain,',
  preflight: '\n'
      r'''
        if (!settings.databaseName().matches("[A-Za-z0-9][A-Za-z0-9_-]{0,62}")
                || domain == null || !domain.matches("[A-Za-z][A-Za-z0-9_.-]{0,47}")) {
            throw new IllegalArgumentException("invalid MongoDB database or document domain");
        }''',
  acquireResource:
      r'''        client = new MongoDataAdapter().createBoundedClient(settings, Duration.ofSeconds(2), 8);''',
  initializeApi:
      r'''            var database = client.getDatabase(settings.databaseName());
            var store = new MongoDriverEnvelopeStore(database, "mongo-v1", domain);
            // 真正取得连接并认证读取所选collection；惰性client/端口可连不等于启动成功。
            store.findById("startup-probe");
            var api = new JsonDocumentApi(Map.of(domain, new JsonDocumentRepository("mongo-v1", domain, store)));
''',
  extraMethods: r'''    /** 只接受显式URI与库；属性优先于环境，缺失拒绝，不读取默认本机配置。
     * @return 非空只读连接配置；toString不含原值，调用方不得输出连接串
     * @throws IllegalArgumentException 缺少外部配置
     */
    public static MongoDriverSettings readSettings() {
        requireSetting(MongoDriverSettings.PROPERTY_MONGO_URI, MongoDriverSettings.ENV_MONGO_URI);
        requireSetting(MongoDriverSettings.PROPERTY_MONGO_DATABASE, MongoDriverSettings.ENV_MONGO_DATABASE);
        return MongoDriverSettings.fromSystemProperties();
    }
    private static void requireSetting(final String property, final String environment) {
        String value = System.getProperty(property);
        if (value == null || value.isBlank()) value = System.getenv(environment);
        if (value == null || value.isBlank()) throw new IllegalArgumentException(environment + " must be explicitly configured");
    }
''',
);
