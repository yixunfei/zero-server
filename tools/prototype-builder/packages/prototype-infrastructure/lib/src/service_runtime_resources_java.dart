import 'dart:convert';

import 'package:prototype_application/prototype_application.dart'
    show LocalCacheAccessPlan;
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

const _redisCacheAccess = r'''private Map<String, ServiceRedisCache> redisCaches = Map.of();

    void attachRedisCaches(final Map<String, ServiceRedisCache> selected) { redisCaches = Map.copyOf(selected); }

    /** 按稳定模块 ID 借用当前服务拥有的 Redis 缓存。 */
    public ServiceRedisCache redisCache(final String id) {
        if (closed) throw new IllegalStateException("service resources closed");
        var cache = redisCaches.get(id);
        if (cache == null) throw new IllegalArgumentException("Redis cache module not selected for service");
        return cache;
    }

    ''';

const _clickHouseViewAccess = r'''private Map<String, ServiceClickHouseView> clickHouseViews = Map.of();

    void attachClickHouseViews(final Map<String, ServiceClickHouseView> selected) {
        clickHouseViews = Map.copyOf(selected);
    }

    /** Borrows the configured view owned by this service. */
    public ServiceClickHouseView clickHouseView(final String id) {
        if (closed) throw new IllegalStateException("service resources closed");
        var view = id == null ? null : clickHouseViews.get(id);
        if (view == null) throw new IllegalArgumentException("ClickHouse view not selected for this service");
        return view;
    }

    ''';

const _localActorAccess = r'''private Map<String, group.zn.zero.actor.scheduler.ActorScheduler> localActors = Map.of();

    void attachLocalActors(final Map<String, group.zn.zero.actor.scheduler.ActorScheduler> selected) {
        localActors = Map.copyOf(selected);
    }

    /** 按稳定模块 ID 借用当前职责的本地 Actor 执行域。 */
    public group.zn.zero.actor.scheduler.ActorScheduler actor(final String id) {
        if (closed) throw new IllegalStateException("service resources closed");
        var scheduler = localActors.get(id);
        if (scheduler == null) throw new IllegalArgumentException("local actor module not selected for service");
        return scheduler;
    }

    ''';

const _localPeriodicTaskAccess = r'''private Map<String, ServicePeriodicTask> periodicTasks = Map.of();

    void attachPeriodicTasks(final Map<String, ServicePeriodicTask> selected) { periodicTasks = Map.copyOf(selected); }

    /** 按模块 ID 借用当前职责的周期维护任务。 */
    public ServicePeriodicTask periodicTask(final String id) {
        if (closed) throw new IllegalStateException("service resources closed");
        var task = periodicTasks.get(id);
        if (task == null) throw new IllegalArgumentException("periodic task module not selected for service");
        return task;
    }

    ''';

const _startupConfigAccess = r'''private Map<String, group.zn.zero.core.config.ZeroConfig> startupConfigs = Map.of();

    void attachStartupConfigs(final Map<String, group.zn.zero.core.config.ZeroConfig> selected) { startupConfigs = Map.copyOf(selected); }

    /** 按模块 ID 借用当前职责的不可变启动配置。 */
    public group.zn.zero.core.config.ZeroConfig configuration(final String id) {
        if (closed) throw new IllegalStateException("service resources closed");
        var config = startupConfigs.get(id);
        if (config == null) throw new IllegalArgumentException("startup configuration module not selected for service");
        return config;
    }

    ''';

const _csvConfigAccess = r'''private Map<String, group.zn.zero.prototype.config.GameConfig> csvConfig = Map.of();

    void attachCsvConfig(final Map<String, group.zn.zero.prototype.config.GameConfig> selected) { csvConfig = Map.copyOf(selected); }

    /** 按模块 ID 借用当前职责的强类型 CSV 启动表。 */
    public group.zn.zero.prototype.config.GameConfig csvConfiguration(final String id) {
        if (closed) throw new IllegalStateException("service resources closed");
        var snapshot = id == null ? null : csvConfig.get(id);
        if (snapshot == null) throw new IllegalArgumentException("CSV configuration module not selected for service");
        return snapshot;
    }

    ''';

const _csvReloadAccess = r'''private Map<String, ServiceCsvReload> csvReloads = Map.of();

    void attachCsvReloads(final Map<String, ServiceCsvReload> selected) { csvReloads = Map.copyOf(selected); }

    /** @return 当前职责持有的指定 CSV 刷新模块。 */
    public ServiceCsvReload csvReload(final String id) {
        if (closed) throw new IllegalStateException("service resources closed");
        var module = id == null ? null : csvReloads.get(id);
        if (module == null) throw new IllegalArgumentException("CSV reload module not selected for service");
        return module;
    }

    ''';

const _localLogAccess = r'''private Map<String, ServiceLocalLog> localLog = Map.of();

    void attachLocalLog(final Map<String, ServiceLocalLog> selected) { localLog = Map.copyOf(selected); }

    /** 按模块 ID 借用当前职责的本地日志。 */
    public ServiceLocalLog logs(final String id) {
        if (closed) throw new IllegalStateException("service resources closed");
        var history = id == null ? null : localLog.get(id);
        if (history == null) throw new IllegalArgumentException("log module not selected for service");
        return history;
    }

    ''';

const _localMetricsAccess = r'''private Map<String, group.zn.zero.monitor.MetricRegistry> localMetrics = Map.of();

    void attachLocalMetrics(final Map<String, group.zn.zero.monitor.MetricRegistry> selected) { localMetrics = Map.copyOf(selected); }

    /** 按模块 ID 借用当前职责的指标注册表。 */
    public group.zn.zero.monitor.MetricRegistry metrics(final String id) {
        if (closed) throw new IllegalStateException("service resources closed");
        var registry = id == null ? null : localMetrics.get(id);
        if (registry == null) throw new IllegalArgumentException("metrics module not selected for service");
        return registry;
    }

    ''';

const _requestPorts = r'''private final ServiceRequestPorts requestPorts;

    void bindRequestPort(final String port, final String operation, final ServiceBusiness handler) {
        if (closed) throw new IllegalStateException("service resources closed");
        requestPorts.bind(port, operation, handler);
    }

    Map<String, ServiceBusiness> sealRequestPorts() { return requestPorts.seal(); }

    ''';

String _repositoryAccess({required bool postgresqlOnly}) {
  final field = postgresqlOnly ? 'postgresqlRepositories' : 'repositories';
  final attach = postgresqlOnly ? 'attachPostgresqlRepositories' : 'attachRepositories';
  final error = postgresqlOnly ? 'PostgreSQL repository module not selected for service' : 'Repository module not selected for service';
  return '''private Map<String, group.zn.zero.data.repository.RepositoryFactory> $field = Map.of();

    void $attach(final Map<String, group.zn.zero.data.repository.RepositoryFactory> selected) {
        $field = Map.copyOf(selected);
    }

    /** 按稳定模块 ID 借用当前服务拥有的 Repository 工厂。 */
    public group.zn.zero.data.repository.RepositoryFactory repository(final String id) {
        if (closed) throw new IllegalStateException("service resources closed");
        var factory = $field.get(id);
        if (factory == null) throw new IllegalArgumentException("$error");
        return factory;
    }

    ''';
}

/// 全局选择只决定源码闭包；每个实例仍按ServiceSpec只创建自身状态。
String serviceResourcesJava(Set<OnlineCapability> features,
    {bool state = false,
    bool localCache = false,
    bool cacheModules = false,
    bool redisCache = false,
    bool postgresqlRepository = false,
    bool clickHouseView = false,
    bool mongoRepository = false,
    bool localActor = false,
    bool localPeriodicTask = false,
    bool startupConfig = false,
    bool csvConfig = false,
    bool csvReload = false,
    bool localLog = false,
    bool localMetrics = false,
    bool leaseDirectory = false,
    bool requestPorts = false,
    List<LocalCacheAccessPlan> cacheAccesses = const [],
    bool discovery = false}) {
  final data = features.contains(OnlineCapability.userData);
  final push = features.contains(OnlineCapability.statePush);
  final chat = features.contains(OnlineCapability.chat);
  final friends = features.contains(OnlineCapability.friends);
  final ranking = features.contains(OnlineCapability.ranking);
  final boss = features.contains(OnlineCapability.worldBoss);
  final topics = push || chat || boss;
  final flags = <String, bool>{
    'userData': data,
    'statePush': push,
    'chat': chat,
    'friends': friends,
    'ranking': ranking,
    'worldBoss': boss
  };
  return '''package group.zn.zero.prototype;

${localCache || cacheModules ? 'import group.zn.zero.cache.CacheService;\n' : ''}${data ? '''import group.zn.zero.data.json.BoundedDocumentMemoryStore;
import group.zn.zero.data.json.JsonDocumentRepository;
import group.zn.zero.data.json.UserDocumentService;''' : ''}
${topics ? 'import group.zn.zero.statesync.BoundedTopicSnapshots;' : ''}
${chat ? '''import group.zn.zero.social.chat.ChatAccess;
import group.zn.zero.social.chat.ChatChannelService;
import group.zn.zero.social.chat.ChatLimits;''' : ''}
${friends ? '''import group.zn.zero.social.friends.FriendshipAccess;
import group.zn.zero.social.friends.FriendshipLimits;
import group.zn.zero.social.friends.FriendshipService;''' : ''}
${ranking ? '''import group.zn.zero.ranking.LocalRankingService;
import group.zn.zero.ranking.RankingLimits;
import group.zn.zero.ranking.RankingService;
import group.zn.zero.ranking.SeasonState;''' : ''}
${boss ? '''import group.zn.zero.boss.BossAccessPolicy;
import group.zn.zero.boss.BossDefinition;
import group.zn.zero.boss.BossLimits;
import group.zn.zero.boss.BossResultValidator;
import group.zn.zero.boss.BossSnapshot;
import group.zn.zero.boss.WorldBossService;
import java.time.Clock;''' : ''}
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * 每服务资源owner：先全量预检，再纯内存装配，再由组合根取得监听。
 * 网络及业务须先排空；本类drained只代表所持组件的真实在途，不能替代借用只读ACL排空。
 * 未选择的能力不取得状态、规则、执行器、连接或后台任务。
 * @author zn
 */
public final class ServiceResources implements AutoCloseable {
    ${leaseDirectory ? 'private ServiceLeaseAccess leaseDirectory;\n    ' : ''}private final ServiceSpec spec;
    ${requestPorts ? _requestPorts : ''}private final Set<String> subjects;
    private final List<AutoCloseable> owned = new ArrayList<>();
    private final List<CompletionStage<Void>> drains = new ArrayList<>();
    private volatile boolean closed;
    private Throwable closeFailure;
    ${cacheAccesses.isEmpty ? '' : _cacheAccessTable(cacheAccesses)}${cacheModules ? 'private final Map<String, ServiceLocalCache> caches = new LinkedHashMap<>();\n    ' : ''}${discovery ? 'private ServiceDiscoveryDirectory discovery;\n    ' : ''}${localCache ? 'private ServiceLocalCache localCache;\n    ' : ''}${state ? 'private final Map<String, ServiceState> serviceStates;' : ''}
    ${data ? 'private UserDocumentService documents;' : ''}
    ${topics ? 'private BoundedTopicSnapshots topics;' : ''}
    ${chat ? 'private ChatChannelService chat;\n    private ChatOperations chatOperations;' : ''}
    ${friends ? 'private FriendshipService friends;\n    private FriendsOperations friendshipOperations;' : ''}
    ${ranking ? 'private RankingService ranking;\n    private RankingOperations rankingOperations;' : ''}
    ${boss ? 'private WorldBossService boss;\n    private BossOperations bossOperations;' : ''}

    /** 不透明、单次消费预检结果；失败构造同样消费，不能重用创建另一份owner。 */
    public static final class Prepared {
        private final ServiceSpec spec;
        private final AtomicBoolean claimed = new AtomicBoolean();
        private Set<String> subjects;
        ${cacheModules ? 'private final Map<String, ServiceLocalCache.Limits> moduleLimits = new LinkedHashMap<>();\n        ' : ''}${localCache ? 'private ServiceLocalCache.Limits cacheLimits;\n        ' : ''}${data ? 'private int records;\n        private int envelopeBytes;' : ''}
        ${topics ? 'private BoundedTopicSnapshots.Config topicsConfig;' : ''}
        ${chat ? 'private ChatLimits chatLimits;\n        private Set<String> channels;\n        private ChatAccess chatAccess;' : ''}
        ${friends ? 'private FriendshipLimits friendshipLimits;\n        private FriendshipAccess friendshipAccess;' : ''}
        ${ranking ? 'private RankingLimits rankingLimits;\n        private RankingOperations.RankingReadAccess rankingAccess;' : ''}
        ${boss ? 'private BossLimits bossLimits;\n        private List<BossDefinition> definitions;\n        private BossAccessPolicy bossAccess;\n        private BossResultValidator bossValidator;\n        private Clock bossClock;' : ''}
        private Prepared(final ServiceSpec spec) { this.spec = spec; }
    }

    /** 所有Limits先于外部规则getter；规则只捕获一次，集合先验数量再有界复制。 */
    public static Prepared prepare(final ServiceSpec spec, final ServiceSettings settings, final Set<String> subjects, final ServiceRules rules) {
        Objects.requireNonNull(spec); Objects.requireNonNull(settings); Objects.requireNonNull(rules);
        ${state ? '' : 'if (!spec.stateDomains().isEmpty()) throw new IllegalArgumentException("persistent state source not selected");'}
        ${flags.entries.where((e) => !e.value).map((e) => 'if (spec.${e.key}()) throw new IllegalArgumentException("capability source not selected");').join('\n        ')}
        var prepared = new Prepared(spec); String prefix = spec.id() + ".runtime.";
        ${cacheModules ? '''for (String id : spec.cacheModuleIds()) {
            String cache = id + ".runtime.cache.local.";
            prepared.moduleLimits.put(id, new ServiceLocalCache.Limits(
                settings.number(cache + "maxEntries"), settings.number(cache + "ttlMillis"),
                settings.number(cache + "maxValueBytes")));
        }
        ''' : ''}${localCache ? '''if (spec.localCache()) prepared.cacheLimits = new ServiceLocalCache.Limits(
            settings.number(prefix + "cache.local.maxEntries"), settings.number(prefix + "cache.local.ttlMillis"),
            settings.number(prefix + "cache.local.maxValueBytes"));
        ''' : ''}${data ? '''if (spec.userData()) {
            prepared.records = settings.number(prefix + "memory.records");
            prepared.envelopeBytes = settings.number(prefix + "memory.envelopeBytes");
        }''' : ''}
        ${topics ? '''if (spec.topicSnapshots()) prepared.topicsConfig = new BoundedTopicSnapshots.Config(
            settings.number(prefix + "topics.maxTopics"), settings.number(prefix + "topics.maxSubscribersPerTopic"),
            settings.number(prefix + "topics.maxSubscriptions"), settings.number(prefix + "topics.maxPendingPerSubscription"),
            settings.number(prefix + "topics.maxPayloadBytes"));''' : ''}
        ${chat ? 'if (spec.chat()) prepared.chatLimits = ${_limits('ChatLimits', 'chat', _chatFields)};' : ''}
        ${friends ? 'if (spec.friends()) prepared.friendshipLimits = ${_limits('FriendshipLimits', 'friends', _friendFields)};' : ''}
        ${ranking ? 'if (spec.ranking()) prepared.rankingLimits = ${_limits('RankingLimits', 'ranking', _rankingFields)};' : ''}
        ${boss ? 'if (spec.worldBoss()) prepared.bossLimits = ${_limits('BossLimits', 'boss', _bossFields)};' : ''}
        // 结构硬上限不是活跃主体预算；网络凭据loader仍有独立的文件/主体上限。
        prepared.subjects = checkedSet(subjects, ${push ? 'spec.statePush() ? Math.min(1_000_000, prepared.topicsConfig.maxTopics()) : 1_000_000' : '1_000_000'}); Set<String> known = prepared.subjects;
        ${ranking ? '''// 完整排行能力包含本人排名；0.x新装配在启动前拒绝不适合其UTF-16标识预算的已知身份。
        if (spec.ranking()) for (String subject : known) {
            if (subject.length() > prepared.rankingLimits.maxIdentifierLength()) throw new IllegalArgumentException("runtime.ranking.maxIdentifierLength conflicts with known subject length");
        }''' : ''}
        ${chat ? '''if (spec.chat()) {
            prepared.channels = checkedSet(rules.chatChannels(), Math.min(prepared.chatLimits.maxChannels(), prepared.topicsConfig.maxTopics()));
            ChatAccess access = Objects.requireNonNull(rules.chatAccess());
            prepared.chatAccess = (subject, channel, action) -> known.contains(subject) && access.allowed(subject, channel, action);
        }''' : ''}
        ${friends ? '''if (spec.friends()) {
            FriendshipAccess access = Objects.requireNonNull(rules.friendshipAccess());
            prepared.friendshipAccess = (subject, target, action) -> known.contains(subject) && known.contains(target) && access.allowed(subject, target, action);
        }''' : ''}
        ${ranking ? '''if (spec.ranking()) {
            RankingOperations.RankingReadAccess access = Objects.requireNonNull(rules.rankingReadAccess());
            prepared.rankingAccess = (subject, rankingId, seasonId) -> known.contains(subject) && access.allowed(subject, rankingId, seasonId);
        }''' : ''}
        ${boss ? '''if (spec.worldBoss()) {
            prepared.definitions = checkedDefinitions(rules.bossDefinitions(), Math.min(prepared.bossLimits.maxBosses(), prepared.topicsConfig.maxTopics()));
            BossAccessPolicy access = Objects.requireNonNull(rules.bossAccess());
            prepared.bossAccess = (subject, bossId) -> known.contains(subject) ? access.grant(subject, bossId) : null;
            prepared.bossValidator = Objects.requireNonNull(rules.bossValidator());
            prepared.bossClock = Objects.requireNonNull(rules.bossClock());
        }''' : ''}
        ${topics ? 'checkSnapshots(prepared);' : ''}
        return prepared;
    }

    /** 旧参考入口仅预检；自定义规则须使用prepare并把同一Prepared交给构造器。 */
    public static void validate(final ServiceSpec spec, final ServiceSettings settings, final Set<String> subjects) {
        prepare(spec, settings, subjects, new ServiceRules() { });
    }
    /** 旧参考构造入口保留，使用相同预检与装配路径。 */
    public ServiceResources(final ServiceSpec spec, final ServiceSettings settings, final Set<String> subjects) {
        this(prepare(spec, settings, subjects, new ServiceRules() { }));
    }

    /** 纯内存阶段可能因实现构造失败而回滚；此时组合根不得已取得监听。 */
    public ServiceResources(final Prepared prepared) {
        ${state ? '''this(prepared, Map.of());
    }

    /** 借用组合根创建的精确状态域，禁止仅构造内存资源却声称持久化已接通。 */
    ServiceResources(final Prepared prepared, final Map<String, ServiceState> states) {''' : ''}
        Objects.requireNonNull(prepared);
        ${state ? '''serviceStates = Map.copyOf(states);
        if (!serviceStates.keySet().equals(prepared.spec.stateDomains())) throw new IllegalArgumentException("selected state domains must be assembled by application");''' : ''}
        if (!prepared.claimed.compareAndSet(false, true)) throw new IllegalStateException("prepared resources already consumed");
        spec = prepared.spec; subjects = prepared.subjects;${requestPorts ? '\n        requestPorts = new ServiceRequestPorts(spec.id());' : ''}
        try {
            ${cacheModules ? '''prepared.moduleLimits.forEach((id, limits) -> {
                var cache = new ServiceLocalCache(limits);
                owned.add(cache::close);
                caches.put(id, cache);
            });
            ''' : ''}${localCache ? '''if (spec.localCache()) {
                localCache = new ServiceLocalCache(prepared.cacheLimits);
                owned.add(localCache::close);
            }
            ''' : ''}${data ? '''if (spec.userData()) documents = new UserDocumentService(new JsonDocumentRepository("users", "documents",
                new BoundedDocumentMemoryStore(prepared.records, prepared.envelopeBytes)));''' : ''}
            ${chat ? '''if (spec.chat()) {
                chat = new ChatChannelService(prepared.chatLimits, prepared.channels, prepared.chatAccess);
                owned.add(chat); drains.add(chat.drained());
            }''' : ''}
            ${friends ? '''if (spec.friends()) {
                friends = new FriendshipService(prepared.friendshipLimits, prepared.friendshipAccess);
                owned.add(friends); drains.add(friends.drained());
            }''' : ''}
            ${ranking ? '''if (spec.ranking()) {
                ranking = new LocalRankingService(prepared.rankingLimits);
                ranking.transitionSeason("r", "s", SeasonState.OPEN, 1, "o");
            }''' : ''}
            ${boss ? '''if (spec.worldBoss()) {
                boss = new WorldBossService(prepared.bossLimits, prepared.definitions, prepared.bossAccess, prepared.bossValidator, prepared.bossClock);
                owned.add(boss); drains.add(boss.drained());
            }''' : ''}
            ${topics ? '''if (spec.topicSnapshots()) {
                var snapshots = new LinkedHashMap<String, byte[]>();
                ${push ? '''if (spec.statePush()) for (String subject : subjects) snapshots.put(topic(subject), new byte[]{123, 125});''' : ''}
                ${chat ? '''if (chat != null) mergeSnapshots(snapshots, ChatOperations.initialSnapshots(chat.epoch(), prepared.channels));''' : ''}
                ${boss ? '''if (boss != null) mergeSnapshots(snapshots, BossOperations.initialSnapshots(boss.epoch(), prepared.definitions));''' : ''}
                topics = new BoundedTopicSnapshots(prepared.topicsConfig, snapshots);
                owned.add(topics); drains.add(topics.drained());
            }''' : ''}
            ${chat ? 'if (chat != null) chatOperations = new ChatOperations(chat, topics, prepared.chatLimits.maxQueryMessages());' : ''}
            ${friends ? 'if (friends != null) friendshipOperations = new FriendsOperations(friends);' : ''}
            ${ranking ? 'if (ranking != null) rankingOperations = new RankingOperations(ranking, prepared.rankingLimits.maxQueryEntries(), prepared.rankingAccess);' : ''}
            ${boss ? 'if (boss != null) bossOperations = new BossOperations(boss, topics, prepared.bossLimits.maxEvidenceActions());' : ''}
        } catch (RuntimeException | Error failure) {
            try { close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    /** 不可变元数据在关闭后仍可供关闭预算与诊断使用。 */
    public ServiceSpec spec() { return spec; }
    /** 固定已知身份集合，不是令牌材料；不能修改或追加未认证主体。 */
    public Set<String> subjects() { return subjects; }${leaseDirectory ? '''
    void attachLeaseDirectory(final ServiceLeaseAccess selected) { leaseDirectory = selected; }
    ${_getter('ServiceLeaseAccess', 'leaseDirectory', 'leaseDirectory')}''' : ''}
    ${redisCache ? _redisCacheAccess : ''}${clickHouseView ? _clickHouseViewAccess : ''}${postgresqlRepository || mongoRepository ? _repositoryAccess(postgresqlOnly: !mongoRepository) : ''}${localActor ? _localActorAccess : ''}${localPeriodicTask ? _localPeriodicTaskAccess : ''}${startupConfig ? _startupConfigAccess : ''}${csvConfig ? _csvConfigAccess : ''}${csvReload ? _csvReloadAccess : ''}${localLog ? _localLogAccess : ''}${localMetrics ? _localMetricsAccess : ''}${discovery ? '''void attachDiscovery(final ServiceDiscoveryDirectory selected) { discovery = selected; }
    ${_getter('ServiceDiscoveryDirectory', 'discovery', 'discovery')}
    ''' : ''}${state ? '''/** 固定数据域的业务入口；未选域或已关闭明确拒绝，不隐式创建存储。 */
    public ServiceState state(final String domain) {
        if (closed) throw new IllegalStateException("service resources closed");
        var result = serviceStates.get(domain);
        if (result == null) throw new IllegalArgumentException("state domain not selected for service");
        return result;
    }''' : ''}
    ${cacheModules ? '''/** 按当前服务的模块 ID 借用。资源由组合根关闭，未知或已关闭的模块拒绝访问。 */
    public CacheService<String, String> localCache(final String id) {
        if (closed) throw new IllegalStateException("service resources closed");
        var cache = caches.get(id);
        if (cache == null) throw new IllegalArgumentException("cache module not selected for service");
        return cache;
    }
    ''' : ''}${cacheAccesses.isEmpty ? '' : _cacheAccessGetter}${localCache ? '${_getter('CacheService<String, String>', 'localCache', 'localCache')}\n    ' : ''}${data ? _getter('UserDocumentService', 'documents', 'documents') : ''}
    ${topics ? _getter('BoundedTopicSnapshots', 'topics', 'topics') : ''}
    ${chat ? '${_getter('ChatChannelService', 'chat', 'chat')}\n    ${_getter('ChatOperations', 'chatOperations', 'chatOperations')}' : ''}
    ${friends ? '${_getter('FriendshipService', 'friends', 'friends')}\n    ${_getter('FriendsOperations', 'friendshipOperations', 'friendshipOperations')}' : ''}
    ${ranking ? '${_getter('RankingService', 'ranking', 'ranking')}\n    ${_getter('RankingOperations', 'rankingOperations', 'rankingOperations')}' : ''}
    ${boss ? '${_getter('WorldBossService', 'boss', 'boss')}\n    ${_getter('BossOperations', 'bossOperations', 'bossOperations')}' : ''}

    /**
     * 聚合已创建组件真实stage：chat/friends写在途、Boss已准入操作、topics实际发送。
     * 不是业务调用计数器，不涵盖借用只读ACL或ranking/documents调用；根须先排空业务/网络。
     * 没有异步组件时立即完成，取消返回视图不取消底层工作。
     */
    public CompletionStage<Void> drained() {
        return CompletableFuture.allOf(drains.stream().map(CompletionStage::toCompletableFuture)
                .toArray(CompletableFuture[]::new)).minimalCompletionStage();
    }

    /** 反向封所有可关闭状态；保存聚合失败，重复失败重新抛出而不伪装成功。 */
    @Override public synchronized void close() {
        if (closed) {
            if (closeFailure != null) throw new IllegalStateException("service resource close failed", closeFailure);
            return;
        }
        closed = true;
        for (var resource : owned.reversed()) {
            try { resource.close(); } catch (Exception | Error failure) {
                if (closeFailure == null) closeFailure = failure; else if (closeFailure != failure) closeFailure.addSuppressed(failure);
            }
        }
        if (closeFailure != null) throw new IllegalStateException("service resource close failed", closeFailure);
    }

    private static Set<String> checkedSet(final Set<String> input, final int maximum) {
        Objects.requireNonNull(input); int size = input.size();
        if (size < 0 || size > maximum) throw new IllegalArgumentException("identity/channel structure budget exceeded");
        var copy = new LinkedHashSet<String>(); var iterator = input.iterator(); int count = 0;
        while (iterator.hasNext()) {
            if (count++ >= size) throw new IllegalArgumentException("identity/channel set changed");
            String value = iterator.next(); identifier(value);
            if (!copy.add(value)) throw new IllegalArgumentException("duplicate identity/channel");
        }
        if (count != size || input.size() != size) throw new IllegalArgumentException("identity/channel set changed");
        return Set.copyOf(copy);
    }
    private static void identifier(final String value) {
        if (value == null || value.length() > 128 || !value.matches("[A-Za-z0-9][A-Za-z0-9_.-]{0,127}")) throw new IllegalArgumentException("invalid identity/channel");
    }
    ${boss ? '''private static List<BossDefinition> checkedDefinitions(final List<BossDefinition> input, final int maximum) {
        Objects.requireNonNull(input); int size = input.size();
        if (size < 1 || size > maximum) throw new IllegalArgumentException("Boss definition budget exceeded");
        var copy = new ArrayList<BossDefinition>(size); var names = new LinkedHashSet<String>();
        for (int index = 0; index < size; index++) {
            BossDefinition definition = Objects.requireNonNull(input.get(index));
            if (!names.add(definition.bossId())) throw new IllegalArgumentException("duplicate Boss definition");
            copy.add(definition);
        }
        if (input.size() != size) throw new IllegalArgumentException("Boss definitions changed");
        return List.copyOf(copy);
    }''' : ''}
    ${topics ? '''private static void checkSnapshots(final Prepared prepared) {
        if (!prepared.spec.topicSnapshots()) return;
        long count = 0; int maximum = prepared.topicsConfig.maxPayloadBytes();
        ${push ? 'if (prepared.spec.statePush()) count += prepared.subjects.size();' : ''}
        ${chat ? 'if (prepared.spec.chat()) count += prepared.channels.size();' : ''}
        ${boss ? 'if (prepared.spec.worldBoss()) count += prepared.definitions.size();' : ''}
        if (count > prepared.topicsConfig.maxTopics()) throw new IllegalArgumentException("selected snapshot topics exceed total budget");
        ${push ? 'if (prepared.spec.statePush()) payloadSize(2, maximum);' : ''}
        ${chat ? '''if (prepared.spec.chat()) {
            // 预检仅用固定长度epoch测量；两序列最长各19位，不把估算当真实权威初态。
            for (byte[] initial : ChatOperations.initialSnapshots("0".repeat(36), prepared.channels).values()) payloadSize(initial.length + 36, maximum);
        }''' : ''}
        ${boss ? '''if (prepared.spec.worldBoss()) {
            for (BossDefinition definition : prepared.definitions) {
                var largest = new BossSnapshot("0".repeat(64), definition.bossId(), definition.ruleVersion(), definition.maximumHp(), definition.maximumHp(), Long.MAX_VALUE - 1);
                payloadSize(BossOperations.snapshotJson(largest).toString().getBytes(java.nio.charset.StandardCharsets.UTF_8).length, maximum);
            }
        }''' : ''}
    }
    private static void payloadSize(final int bytes, final int maximum) {
        if (bytes > maximum) throw new IllegalArgumentException("selected snapshot payload budget insufficient");
    }
    private static void mergeSnapshots(final Map<String, byte[]> target, final Map<String, byte[]> contribution) {
        contribution.forEach((name, value) -> { if (target.putIfAbsent(name, value) != null) throw new IllegalArgumentException("duplicate snapshot contribution"); });
    }
    /** 私有主题标识；不等同认证、连接会话或游戏房间。 */
    public static String topic(final String subject) {
        identifier(subject);
        try { return "user." + java.util.HexFormat.of().formatHex(java.security.MessageDigest.getInstance("SHA-256").digest(subject.getBytes(java.nio.charset.StandardCharsets.US_ASCII))); }
        catch (java.security.NoSuchAlgorithmException failure) { throw new IllegalStateException("SHA-256 unavailable", failure); }
    }''' : ''}
}
''';
}

String _getter(String type, String name, String field) =>
    '''/** 借用所选资源；关闭后禁止新获取，不能转移owner责任。 */
    public $type $name() {
        if (closed || $field == null) throw new IllegalStateException("selected service capability unavailable");
        return $field;
    }''';

String _limits(String type, String family, List<String> fields) {
  final actual = serviceRuntimeParameters
      .where((parameter) => parameter.path.startsWith('runtime.$family.'))
      .map((parameter) => parameter.path.split('.').last)
      .toSet();
  if (fields.toSet().difference(actual).isNotEmpty ||
      actual.difference(fields.toSet()).isNotEmpty) {
    throw StateError('$family Limits constructor fields differ from metadata');
  }
  return 'new $type(${fields.map((field) => 'settings.number(prefix + "$family.$field")').join(',\n            ')})';
}

// 顺序为各真实record公开构造顺序；独立Java fixture对实例内实际Limits逐字段复核。
const _chatFields = [
  'maxChannels',
  'maxSubjects',
  'maxMessagesPerChannel',
  'maxMessagesTotal',
  'maxMessageBytes',
  'maxWindowBytesPerChannel',
  'maxWindowBytesTotal',
  'maxReceiptsPerChannel',
  'maxReceiptsTotal',
  'maxSendsPerWindow',
  'rateWindowMillis',
  'maxQueryMessages'
];
String _cacheAccessTable(List<LocalCacheAccessPlan> accesses) {
  final entries = accesses.map((access) =>
      'Map.entry(${jsonEncode(access.id)}, new CacheAccess(${jsonEncode(access.owner)}, ${jsonEncode(access.module.spec.id)}))');
  return '''private record CacheAccess(String owner, String module) { }
    private static final Map<String, CacheAccess> CACHE_ACCESSES = Map.ofEntries(
        ${entries.join(',\n        ')});
    ''';
}

const _cacheAccessGetter = r'''/**
     * 按本职责的已装配资源关系借用缓存。可并发调用，关闭仍由组合根负责。
     * @param linkId 装配报告中的稳定关系 ID
     * @return 已存在的目标缓存实例
     * @throws IllegalArgumentException 关系未装配或不属于本职责
     * @throws IllegalStateException 资源已关闭
     */
    public CacheService<String, String> localCacheForLink(final String linkId) {
        var access = linkId == null ? null : CACHE_ACCESSES.get(linkId);
        if (access == null || !spec.id().equals(access.owner())) {
            throw new IllegalArgumentException("cache access link not selected for service");
        }
        return localCache(access.module());
    }
    ''';

const _friendFields = [
  'maxSubjects',
  'maxPairs',
  'maxPairsPerSubject',
  'maxPendingPerSubject',
  'maxFriendsPerSubject',
  'maxReceiptsPerSubject',
  'maxReceiptsTotal',
  'maxPageSize'
];
const _rankingFields = [
  'maxBoards',
  'maxEntriesPerBoard',
  'maxEntriesTotal',
  'maxReceiptsPerBoard',
  'maxReceiptsTotal',
  'maxQueryEntries',
  'maxIdentifierLength'
];
const _bossFields = [
  'maxBosses',
  'maxSubjects',
  'maxOpenAttempts',
  'maxOpenAttemptsPerSubject',
  'maxReceipts',
  'maxReceiptsPerSubject',
  'maxInflight',
  'maxEvidenceActions',
  'attemptTtlMillis',
  'minIssueIntervalMillis',
  'minSubmitMillis'
];
