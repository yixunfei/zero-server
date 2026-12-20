import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart'
    show LocalActorModule, LocalPeriodicTaskModule, MongoRepositoryModule, PostgresqlRepositoryModule, RedisCacheModule, StartupConfigModule, LocalMetricsModule, LocalLogModule, CsvConfigModule;
import 'package:prototype_domain/prototype_domain.dart';
import 'service_runtime_support_java.dart';
import 'service_runtime_network_java.dart';
import 'service_web_ingress_java.dart';
import 'service_kcp_endpoint_java.dart';
import 'service_kcp_control_java.dart';
import 'service_runtime_resources_java.dart';
import 'service_request_ports_java.dart';
import 'service_postgresql_repository_java.dart';
import 'service_mongo_repository_java.dart';
import 'service_local_actor_java.dart';
import 'service_local_periodic_task_java.dart';
import 'service_quartz_task_java.dart';
import 'service_startup_config_java.dart';
import 'service_csv_config_java.dart';
import 'service_local_log_java.dart';
import 'service_kafka_log_export_java.dart';
import 'service_log_collection_java.dart';
import 'service_webhdfs_log_archive_java.dart';
import 'service_log_query_java.dart';
import 'service_clickhouse_view_java.dart';
import 'service_local_metrics_java.dart';
import 'service_metric_observation_java.dart';
import 'service_runtime_local_cache_java.dart';
import 'service_runtime_discovery_java.dart';
import 'service_runtime_discovered_rpc_java.dart';
import 'service_runtime_rules_java.dart';
import 'service_runtime_social_java.dart';
import 'service_runtime_ranking_java.dart';
import 'service_runtime_boss_java.dart';
import 'service_runtime_subscriptions_java.dart';
import 'service_runtime_process_java.dart';
import 'service_runtime_endpoints_java.dart';
import 'service_container_addresses.dart';
import 'service_runtime_calls_java.dart';
import 'service_runtime_remote_java.dart';
import 'service_runtime_direct_java.dart';
import 'service_runtime_tracing_java.dart';
import 'service_runtime_state_java.dart';
import 'service_typed_state_bindings_java.dart';
import 'service_runtime_state_query_java.dart';
import 'service_runtime_state_protocol_java.dart';
import 'service_runtime_default_calls_java.dart';
import 'service_operation_java.dart';
import 'service_message_java.dart';
import 'service_kafka_message_java.dart';
import 'service_kafka_identity_java.dart';
import 'service_redis_cache_java.dart';
import 'service_replica_network_budget_java.dart';

String _attachRepositories(bool postgresql, bool mongo) => switch ((postgresql, mongo)) {
  (true, true) => '''var selectedRepositories = new LinkedHashMap<>(postgresqlRepositoryRuntime.forService(spec.id()));
                selectedRepositories.putAll(mongoRepositoryRuntime.forService(spec.id()));
                owned.attachRepositories(selectedRepositories);
                ''',
  (true, false) => 'owned.attachPostgresqlRepositories(postgresqlRepositoryRuntime.forService(spec.id()));\n                ',
  (false, true) => 'owned.attachRepositories(mongoRepositoryRuntime.forService(spec.id()));\n                ',
  (false, false) => '',
};

/// 每种能力只贡献资源/业务适配；同一组合根装配任意多个已审查服务。
Map<String, String> serviceRuntimeJavaFiles(ServiceAssemblyPlan plan,
    {required String projectId, ServiceContainerSettings? containers}) {
  final deployment = containers ?? ServiceContainerSettings();
  final remote =
      plan.calls.any((call) => call.transport == ServiceCallTransport.kafka);
  final ingress = plan.ingress.isNotEmpty;
  final kcp = plan.ingress.any((route) => route.transport == 'kcp');
  final webRoutes = plan.ingress.where((route) => route.transport == 'http');
  final webIngress = webRoutes.isNotEmpty;
  final operations =
      serviceOperationJavaFiles(plan.calls, ingress: plan.ingress);
  final messagePorts = plan.messages.where((route) => route.targetModuleRef != null);
  final ingressPorts = plan.ingress.where((route) => route.targetModuleRef != null);
  final moduleIngress = ingressPorts.isNotEmpty;
  final requestPorts = plan.calls.any((call) => call.needsUserPortHandler) ||
      messagePorts.isNotEmpty || moduleIngress;
  final replicaBudgets = plan.statelessReplicas
      .where((replica) => replica.group.memberNetworkBudgets.isNotEmpty)
      .toList();
  final messages = serviceMessageJavaFiles(plan.messages);
  final kafkaMessages = plan.messages.any((route) => route.broker != null);
  final kafkaIdentity =
      serviceKafkaIdentityJava(plan, rpc: remote, messaging: kafkaMessages);
  final dispatch = plan.calls.isNotEmpty || messages.isNotEmpty;
  final direct = plan.directCalls.isNotEmpty;
  final transports = plan.directCalls.map((call) => call.transport).toSet();
  final http = transports.contains(ServiceCallTransport.http);
  final grpc = transports.contains(ServiceCallTransport.grpc);
  final additionalDirectTransports = transports
      .where((transport) => transport.encrypted || transport.frameFamily);
  final tracing = plan.tracedServices.isNotEmpty;
  final readRetryServices = plan.readRetryServices;
  final cacheServices = plan.localCacheServices;
  final localCache = cacheServices.isNotEmpty;
  final cacheModules = plan.localCacheModules.isNotEmpty;
  final redisCache = plan.redisCacheModules.isNotEmpty;
  final postgresqlRepository = plan.postgresqlRepositoryModules.isNotEmpty;
  final mongoRepository = plan.mongoRepositoryModules.isNotEmpty;
  final localActor = plan.localActorModules.isNotEmpty;
  final localPeriodicTask = plan.localPeriodicTaskModules.isNotEmpty;
  final quartzTask = plan.localPeriodicTaskModules.any((task) => task.quartz);
  final startupConfig = plan.startupConfigModules.isNotEmpty;
  final csvConfig = plan.csvConfigModules.isNotEmpty;
  final csvReload = plan.csvConfigModules.any((module) => module.reload);
  final localLog = plan.localLogModules.isNotEmpty;
  final kafkaLogExport = plan.logExports.isNotEmpty;
  final logCollection = plan.logCollectors.isNotEmpty;
  final logArchive = plan.logCollectors.any((route) => route.archive != null);
  final logQuery = plan.logQueries.isNotEmpty;
  final clickHouseView = plan.clickHouseViews.isNotEmpty;
  final localMetrics = plan.localMetricsModules.isNotEmpty;
  final metricObservations = plan.metricObservations.toList();
  final metricsHttp = metricObservations.isNotEmpty;
  final cacheIdsByOwner = <String, List<String>>{};
  for (final cache in plan.localCacheModules) {
    (cacheIdsByOwner[cache.spec.ownerRef] ??= []).add(cache.spec.id);
  }
  final discovery = plan.discoveryServices.isNotEmpty;
  final nacosDirect = plan.nacosDirectDirectories.isNotEmpty;
  final leased = plan.leaseDirectories.isNotEmpty;
  final discoveredCalls = plan.discoveredCallTargets.isNotEmpty;
  final network = plan.network && !plan.collectorOnly;
  final localCallServices = plan.localCallServices;
  final localRequestPorts = plan.calls.any((call) =>
      call.needsUserPortHandler && localCallServices.contains(call.target)) ||
      messagePorts.any((route) => localCallServices.contains(route.target.id));
  final state = plan.stateDomains.isNotEmpty;
  final bound = plan.calls.any((call) =>
      call.stateDomainRef != null && call.typedStateOwner == null);
  final typedState = plan.calls.any((call) => call.typedStateOwner != null);
  final stateQueries = plan.calls.any((call) =>
      call.transport == ServiceCallTransport.kafka &&
      call.stateDomainRef != null);
  final data =
      plan.services.any((s) => s.features.contains(OnlineCapability.userData));
  final features = plan.services.expand((s) => s.features).toSet();
  final push =
      features.any((f) => onlineCapabilityContribution(f).usesTopicSnapshots);
  final definitions = plan.services
      .map((s) => 'new ServiceSpec(${jsonEncode(s.id)}, ${s.remote}, '
          '${s.features.contains(OnlineCapability.userData)}, '
          '${s.features.contains(OnlineCapability.statePush)}, '
          '${s.features.contains(OnlineCapability.chat)}, '
          '${s.features.contains(OnlineCapability.friends)}, '
          '${s.features.contains(OnlineCapability.ranking)}, '
          '${s.features.contains(OnlineCapability.worldBoss)}, '
          'Set.of(${plan.stateDomains.where((d) => d.owner == s.id).map((d) => jsonEncode(d.id)).join(', ')})'
          '${localCache ? ', ${s.localCache}' : ''}'
          '${cacheModules ? ', Set.of(${(cacheIdsByOwner[s.id] ?? const <String>[]).map(jsonEncode).join(', ')})' : ''})')
      .join(',\n        ');
  const prefix = 'src/main/java/group/zn/zero/prototype/';
  return {
    '${prefix}ServiceSettings.java': serviceSettingsJava(
        network: network,
        moduleParameters: [
          if (redisCache) ...RedisCacheModule.fields.values,
          if (postgresqlRepository) ...PostgresqlRepositoryModule.fields.values,
          if (mongoRepository) ...MongoRepositoryModule.fields.values,
          if (localActor) ...LocalActorModule.fields.values,
          if (plan.localPeriodicTaskModules.any((task) => !task.quartz))
            ...LocalPeriodicTaskModule.fields.values,
          if (quartzTask) ...LocalPeriodicTaskModule.quartzFields.values,
          if (startupConfig) ...StartupConfigModule.fields.values,
          if (csvConfig)
            ...(csvReload ? CsvConfigModule.reloadFields : CsvConfigModule.fields).values,
          if (localLog) ...LocalLogModule.fields.values,
          if (localMetrics) ...LocalMetricsModule.fields.values,
        ],
        startupTextKeys: {
          for (final route in plan.logExports) route.materialKey,
          for (final route in plan.logCollectors) ...[
            route.kafkaMaterialKey,
            if (route.storage != null) route.clickhouseMaterialKey,
            if (route.archive != null) route.hadoopMaterialKey,
          ],
          for (final route in metricObservations) ...[route.portKey, route.tokenFileKey],
          for (final route in plan.logQueries) route.materialKey,
          for (final view in plan.clickHouseViews) view.materialKey,
          for (final config in plan.startupConfigModules) config.materialKey,
          for (final config in plan.csvConfigModules) config.materialKey,
          for (final call in plan.directCalls)
            if (call.staticDirectoryKey case final key?) key,
          for (final replica in plan.statelessReplicas) replica.memberKey,
        },
        localCallServices: localCallServices,
        traceParameters: remote || tracing,
        tracedServices: plan.tracedServices,
        otlpServices: plan.otlpServices,
        readRetryServices: readRetryServices,
        localCacheServices: [
          ...cacheServices,
          ...plan.localCacheModules.map((cache) => cache.spec.id),
        ],
        discoveryServices: [...plan.discoveryServices, ...plan.nacosDirectDirectories.keys],
        directPorts: {
          for (final call in plan.directCalls)
            '${call.target}.${plan.directListenerKind(call.transport)}.port'
        },
        directMaterials: {
          for (final call in plan.directCalls)
            ...ServiceMaterialReference.callKeys(call)
        },
        directAddresses: {
          for (final call in plan.directCalls)
            ...call.direct!.addressProperties(call.target).keys,
        },
        nonLoopbackDirectAddresses: plan.nonLoopbackDirectAddresses,
        materialAliases: {
          for (final reference in plan.materialReferences.values)
            if (reference.alias != null) reference.externalKey: reference.key,
        }),
    '${prefix}ServiceJson.java': serviceJsonJava,
    '${prefix}ServiceSpec.java': _serviceSpecJava(localCache, cacheModules),
    '${prefix}ServiceProcesses.java': serviceProcessesJava(plan),
    '${prefix}ServiceBusiness.java': serviceBusinessJava,
    '${prefix}ServiceCallContext.java': serviceCallContextJava(
        state: state,
        tracing: tracing,
        remote: remote,
        terminal: plan.calls.any((call) => call.returnsDirectly),
        synchronous: plan.calls.any((call) => call.waitsSynchronously),
        messages: messages.isNotEmpty,
        publications: plan.messages.any((route) => route.subscription),
        kafkaPublications: plan.messages.any((route) => route.subscription && route.broker != null),
        operationProtocols: operations.isNotEmpty),
    for (final entry in operations.entries) '$prefix${entry.key}': entry.value,
    if (requestPorts)
      '${prefix}ServiceRequestPorts.java': serviceRequestPortsJava(plan.calls, messagePorts, ingressPorts),
    for (final entry in messages.entries) '$prefix${entry.key}': entry.value,
    if (kafkaMessages)
      '${prefix}ServiceKafkaMessageRuntime.java':
          serviceKafkaMessageRuntimeJava(plan, projectId, containers: deployment),
    if (dispatch)
      '${prefix}ServiceCallRuntime.java': serviceCallRuntimeJava(plan),
    if (direct)
      for (final entry in serviceDirectJavaFiles(plan, projectId, containers: deployment).entries)
        '$prefix${entry.key}': entry.value,
    if (remote)
      '${prefix}ServiceRemoteRuntime.java': serviceRemoteRuntimeJava(projectId,
          state: stateQueries,
          tracing: tracing,
          readRetry: readRetryServices.isNotEmpty,
          discovery: discoveredCalls,
          bootstrapExpressions: kafkaAddressExpressions(plan, deployment)),
    if (discoveredCalls)
      '${prefix}ServiceDiscoveredRpcRoutes.java':
          serviceDiscoveredRpcRoutesJava(plan, projectId),
    if (tracing)
      '${prefix}ServiceTracing.java': serviceTracingJava(
        otlp: plan.otlpServices.isNotEmpty,
        nonKafka: plan.tracedServices.any((id) => !plan.kafkaBrokers.containsKey(id)),
      ),
    if (state) ...{
      '${prefix}ServiceStateRuntime.java': serviceStateRuntimeJava(plan, projectId: projectId),
      '${prefix}ServiceState.java': serviceStateJava(typed: typedState),
      '${prefix}ServiceStateProtocol.java': serviceStateProtocolJava,
    },
    if (typedState)
      '${prefix}ServiceTypedStateBindings.java':
          serviceTypedStateBindingsJava(plan.calls),
    if (stateQueries)
      '${prefix}ServiceStateQueries.java': serviceStateQueriesJava(scoped: plan.stateScopes.isNotEmpty),
    '${prefix}ServiceResources.java': serviceResourcesJava(features,
        state: state,
        localCache: localCache,
        cacheModules: cacheModules,
        redisCache: redisCache,
        postgresqlRepository: postgresqlRepository,
        clickHouseView: clickHouseView,
        mongoRepository: mongoRepository,
        localActor: localActor,
        localPeriodicTask: localPeriodicTask,
        startupConfig: startupConfig,
        localMetrics: localMetrics,
        localLog: localLog,
        csvConfig: csvConfig,
        csvReload: csvReload,
        leaseDirectory: leased,
        requestPorts: requestPorts,
        cacheAccesses: plan.localCacheAccesses,
        discovery: discovery),
    if (ServiceLaunchGuide(plan).cacheProbe)
      '${prefix}LocalCacheProbe.java': localCacheProbeJava,
    if (localCache || cacheModules)
      '${prefix}ServiceLocalCache.java': serviceLocalCacheJava,
    if (redisCache) ...{
      '${prefix}ServiceRedisCache.java': serviceRedisCacheJava,
      '${prefix}ServiceRedisCacheRuntime.java': serviceRedisCacheRuntimeJava(plan.redisCacheModules, projectId, containers: deployment),
    },
    if (postgresqlRepository)
      '${prefix}ServicePostgresqlRepositoryRuntime.java':
          servicePostgresqlRepositoryRuntimeJava(plan.postgresqlRepositoryModules),
    if (clickHouseView)
      '${prefix}ServiceClickHouseView.java': serviceClickHouseViewJava(plan.clickHouseViews),
    if (mongoRepository)
      '${prefix}ServiceMongoRepositoryRuntime.java': serviceMongoRepositoryRuntimeJava(plan.mongoRepositoryModules),
    if (localActor)
      '${prefix}ServiceLocalActorRuntime.java': serviceLocalActorRuntimeJava(
        plan.localActorModules,
        online: plan.localActorModules.any((module) => plan.processFor(module.spec.ownerRef) != null),
      ),
    if (localPeriodicTask) ...{
      '${prefix}ServicePeriodicTask.java': servicePeriodicTaskJava,
      '${prefix}ServiceLocalPeriodicTaskRuntime.java': serviceLocalPeriodicTaskRuntimeJava(plan.localPeriodicTaskModules),
    },
    if (quartzTask)
      '${prefix}ServiceQuartzTask.java': serviceQuartzTaskJava,
    if (startupConfig)
      '${prefix}ServiceStartupConfigRuntime.java': serviceStartupConfigRuntimeJava(
        plan.startupConfigModules,
        online: plan.startupConfigModules.any((module) => plan.processFor(module.spec.ownerRef) != null),
      ),
    if (plan.csvConfigSchema case final schema?)
      ...serviceCsvConfigFiles(schema, plan.csvConfigModules, containers: containers),
    if (localLog) ...{
      '${prefix}ServiceLocalLog.java': serviceLocalLogJava(kafkaExport: kafkaLogExport),
      '${prefix}ServiceLocalLogRuntime.java': serviceLocalLogRuntimeJava(
        plan.localLogModules,
        online: plan.localLogModules.any((module) => plan.processFor(module.spec.ownerRef) != null),
        kafkaExport: kafkaLogExport,
      ),
    },
    if (kafkaLogExport) ...{
      '${prefix}ServiceKafkaLogExportRuntime.java': serviceKafkaLogExportRuntimeJava(plan),
      '${prefix}ServiceKafkaLogPublisher.java': serviceKafkaLogPublisherJava,
    },
    if (logCollection) ...{
      '${prefix}ServiceLogCollectorRuntime.java': serviceLogCollectorRuntimeJava(plan),
      '${prefix}ServiceClickHouseLogWriter.java': logArchive
          ? serviceClickHouseLogWriterJava.replaceFirst('private static String wire', 'static String wire')
          : serviceClickHouseLogWriterJava,
    },
    if (logArchive)
      '${prefix}ServiceWebHdfsLogArchive.java': serviceWebHdfsLogArchiveJava,
    if (logQuery) ...{
      '${prefix}ServiceLogQueryRuntime.java': serviceLogQueryRuntimeJava(plan.logQueries),
      '${prefix}ServiceClickHouseLogReader.java': serviceClickHouseLogReaderJava,
    },
    if (metricsHttp)
      '${prefix}ServiceMetricObservationRuntime.java':
          serviceMetricObservationRuntimeJava(metricObservations),
    if (localMetrics)
      '${prefix}ServiceLocalMetricsRuntime.java': serviceLocalMetricsRuntimeJava(
        plan.localMetricsModules,
        online: plan.localMetricsModules.any((module) => plan.processFor(module.spec.ownerRef) != null),
      ),
    if (discovery) ...{
      '${prefix}ServiceDiscoveryRuntime.java':
          serviceDiscoveryRuntimeJava(plan, projectId, containers: deployment),
      '${prefix}ServiceDiscoveryDirectory.java': serviceDiscoveryDirectoryJava,
    },
    '${prefix}ServiceRules.java': serviceRulesJava(features),
    '${prefix}DefaultServiceBusiness.java': _businessJava(features,
        operationProtocols: operations.isNotEmpty, ingress: ingress),
    if (bound || direct)
      '${prefix}DefaultServiceCalls.java':
          serviceDefaultCallsJava(bound: bound, direct: direct, typedState: typedState),
    if (features.contains(OnlineCapability.chat))
      '${prefix}ChatOperations.java': serviceChatOperationsJava,
    if (features.contains(OnlineCapability.friends))
      '${prefix}FriendsOperations.java': serviceFriendshipOperationsJava,
    if (features.contains(OnlineCapability.ranking))
      '${prefix}RankingOperations.java': serviceRankingOperationsJava,
    if (features.contains(OnlineCapability.worldBoss))
      '${prefix}BossOperations.java': serviceBossOperationsJava,
    if (network && push)
      '${prefix}ServiceSubscriptions.java': serviceSubscriptionsJava(features),
    if (replicaBudgets.isNotEmpty)
      '${prefix}ServiceReplicaNetworkBudgets.java':
          serviceReplicaNetworkBudgetsJava(replicaBudgets),
    '${prefix}ServiceApplication.java': _applicationJava(
            definitions,
            {for(final ref in plan.materialReferences.values)
              if(ref.field == ServiceMaterialReference.identityField) ref.roleId:ref.externalKey},
            network,
            data,
            push,
            dispatch,
            remote,
            direct,
            http,
            grpc,
            additionalDirectTransports,
            state,
            stateQueries,
            tracing,
            discovery,
            discoveredCalls,
            localCallServices.isNotEmpty,
            ingress: ingress,
            webIngress: webIngress,
            kcp: kcp,
            moduleIngress: moduleIngress,
            requestPorts: requestPorts,
            localRequestPorts: localRequestPorts,
            messages: messages.isNotEmpty,
            kafkaMessages: kafkaMessages,
            redisCache: redisCache,
            postgresqlRepository: postgresqlRepository,
            clickHouseView: clickHouseView,
            mongoRepository: mongoRepository,
            localActor: localActor,
            localPeriodicTask: localPeriodicTask,
            startupConfig: startupConfig,
            localMetrics: localMetrics,
            metricsHttp: metricsHttp,
            logQuery: logQuery,
            localLog: localLog,
            kafkaLogExport: kafkaLogExport,
            logCollection: logCollection,
            csvConfig: csvConfig,
            csvReload: csvReload,
            nacosDirect: nacosDirect,
            leased: leased,
            replicaBudgets: replicaBudgets.isNotEmpty)
        .replaceFirst('@KAFKA_IDENTITY_METHODS@', kafkaIdentity.methods)
        .replaceFirst('@KAFKA_IDENTITY_STARTUP@', kafkaIdentity.startup)
        .replaceAll(
            'DefaultServiceBusiness::new',
            bound || direct
                ? 'DefaultServiceCalls::create'
                : 'DefaultServiceBusiness::new'),
    if (network) ...{
      '${prefix}ServiceEndpoints.java': serviceEndpointsJava(plan),
      '${prefix}ServiceCredentials.java': serviceCredentialsJava(kcp: kcp),
      if (kcp) ...{
        '${prefix}ServiceKcpEndpoint.java': serviceKcpEndpointJava,
        '${prefix}ServiceKcpControl.java': serviceKcpControlJava,
      },
      '${prefix}ServiceProtocol.java': serviceProtocolJava,
      '${prefix}ServiceNetwork.java':
          serviceNetworkJava(push, discovery: discovery, ingress: ingress, moduleIngress: moduleIngress, kcp: kcp,
              logQuery: logQuery, webIngress: webIngress),
      if (webIngress) '${prefix}ServiceWebIngress.java': serviceWebIngressJava(webRoutes),
    },
  };
}

String _serviceSpecJava(bool localCache, bool cacheModules) =>
    '''package group.zn.zero.prototype;

/** 生成时已选择的职责，不通过运行参数偷偷开启新资源。 @author zn */
public record ServiceSpec(String id, boolean remote, boolean userData, boolean statePush,
        boolean chat, boolean friends, boolean ranking, boolean worldBoss, java.util.Set<String> stateDomains${localCache ? ', boolean localCache' : ''}${cacheModules ? ', java.util.Set<String> cacheModuleIds' : ''}) {
    /** 每实例的完整状态选择，不按同名全局对象隐式补资源；集合只读。 */
    public ServiceSpec {
        stateDomains = java.util.Set.copyOf(stateDomains);
        ${cacheModules ? 'cacheModuleIds = java.util.Set.copyOf(cacheModuleIds);\n        ' : ''}if (!remote && !stateDomains.isEmpty()) throw new IllegalArgumentException("persistent state requires a server owner");
    }
    ${localCache || cacheModules ? '''/** 既有带状态域的调用缺省关闭缓存。 */
    public ServiceSpec(final String id, final boolean remote, final boolean userData, final boolean statePush,
            final boolean chat, final boolean friends, final boolean ranking, final boolean worldBoss,
            final java.util.Set<String> stateDomains) {
        this(id, remote, userData, statePush, chat, friends, ranking, worldBoss, stateDomains${localCache ? ', false' : ''}${cacheModules ? ', java.util.Set.of()' : ''});
    }
    ''' : ''}/** 原有组件装配不隐式选中持久状态；完整组合根使用带域声明的构造器。 */
    public ServiceSpec(final String id, final boolean remote, final boolean userData, final boolean statePush,
            final boolean chat, final boolean friends, final boolean ranking, final boolean worldBoss) {
        this(id, remote, userData, statePush, chat, friends, ranking, worldBoss, java.util.Set.of());
    }
    /** 既有数据/推送调用的便捷构造，新增能力必须由生成定义明确选择。 */
    public ServiceSpec(final String id, final boolean remote, final boolean userData, final boolean statePush) {
        this(id, remote, userData, statePush, false, false, false, false);
    }
    /** 频道水位与Boss快照也需要主题资源，不因此开启本人状态推送。 */
    public boolean topicSnapshots() { return statePush || chat || worldBoss; }
}
''';

const serviceBusinessJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;

/**
 * 业务入口。远端主体来自认证，本地同步调用使用固定主体 {@code local}。
 * 实现可能被并发调用，不要从请求字段推断身份，也不要记录请求中的秘密。
 *
 * <p>单个本地职责的接入示例。将下列代码放在自己的包中，保留生成的默认实现。
 * 如果选了多个职责，可在工厂中按 serviceId 分配不同实现。</p>
 * <pre>{@code
 * try (var app = ServiceApplication.forLocal(settings, serviceId -> resources ->
 *         (subject, request) -> {
 *             var reply = new JsonObject();
 *             reply.addProperty("service", serviceId);
 *             return reply;
 *         })) {
 *     // 在此使用 app。工厂借用的 resources 由框架统一关闭。
 * }
 * }</pre>
 * @author zn
 */
@FunctionalInterface
public interface ServiceBusiness {
    /** 处理单次业务；远端运行于受管业务域，本地在调用线程。不自动重试；异常对外隐藏载荷。 */
    JsonObject execute(String trustedSubject, JsonObject request);

    /**
     * 网络组合根观察实际工作阶段；默认同步实现不引入线程或调度。
     * 阶段终态必须表示本次实际工作结束，不能返回仅用于超时/取消观察的阶段。
     * 框架不会取消此阶段；响应等待结束不释放实际在途名额，也不证明写入未执行。
     */
    default java.util.concurrent.CompletionStage<JsonObject> executeAsync(final String trustedSubject, final JsonObject request) {
        return java.util.concurrent.CompletableFuture.completedFuture(execute(trustedSubject, request));
    }

    /** 原期限/已选链路由入口提供；同步与既有异步实现可继续忽略上下文。 */
    default java.util.concurrent.CompletionStage<JsonObject> executeAsync(final String trustedSubject,
            final JsonObject request, final ServiceCallContext context) {
        java.util.Objects.requireNonNull(context, "context");
        return executeAsync(trustedSubject, request);
    }

    /** 需要所选服务调用的异步业务入口，实际阶段/线程安全契约与asynchronous相同。 */
    @FunctionalInterface
    interface AsyncHandler {
        /** 上下文可显式传入异步续段；不能重置期限、身份或调用方。 */
        java.util.concurrent.CompletionStage<JsonObject> execute(String subject, JsonObject request, ServiceCallContext context);
    }

    /** 适配带原请求上下文的业务；同步入口明确拒绝，不取得执行器或等待结果。 */
    static ServiceBusiness asynchronous(final AsyncHandler implementation) {
        java.util.Objects.requireNonNull(implementation, "implementation");
        return new ServiceBusiness() {
            @Override public JsonObject execute(final String subject, final JsonObject request) {
                throw new UnsupportedOperationException("asynchronous business requires a request context");
            }
            @Override public java.util.concurrent.CompletionStage<JsonObject> executeAsync(final String subject,
                    final JsonObject request, final ServiceCallContext context) {
                try { return java.util.Objects.requireNonNull(implementation.execute(subject, request,
                    java.util.Objects.requireNonNull(context, "context")), "actual business stage"); }
                catch (RuntimeException failure) { return java.util.concurrent.CompletableFuture.failedFuture(failure); }
            }
        };
    }

    /**
     * 适配现有异步Service/RPC结果，借用实现且不取得执行器；实现须线程安全并快速返回。
     * 请求JSON在阶段终态前由本次实现独占，返回后不得继续修改响应；禁止记录秘密。
     * 异常或取消不表示远端未提交；业务必须提供原操作查询/恢复契约，不自动重试。
     * 同步execute（包括executeLocal）明确拒绝该适配器，不隐式阻塞等待。
     * @param implementation 返回实际完成阶段的业务函数，不能为空。
     * @return 可交给既有业务工厂的适配器，生命周期仍归调用方。
     */
    static ServiceBusiness asynchronous(final java.util.function.BiFunction<String, JsonObject,
            java.util.concurrent.CompletionStage<JsonObject>> implementation) {
        java.util.Objects.requireNonNull(implementation, "implementation");
        return new ServiceBusiness() {
            @Override public JsonObject execute(final String trustedSubject, final JsonObject request) {
                throw new UnsupportedOperationException("asynchronous business requires an asynchronous entry");
            }
            @Override public java.util.concurrent.CompletionStage<JsonObject> executeAsync(final String subject, final JsonObject request) {
                try { return java.util.Objects.requireNonNull(implementation.apply(subject, request), "actual business stage"); }
                catch (RuntimeException failure) { return java.util.concurrent.CompletableFuture.failedFuture(failure); }
            }
        };
    }
}
''';

String _businessJava(Set<OnlineCapability> features,
    {required bool operationProtocols, required bool ingress}) {
  final data = features.contains(OnlineCapability.userData);
  final push = features.contains(OnlineCapability.statePush);
  return '''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import java.util.Set;

/** 最小参考业务，框架接入可通过ServiceBusiness替换；不包含完整玩法。 @author zn */
public final class DefaultServiceBusiness implements ServiceBusiness {
    private final ServiceResources resources;
    /** 借用资源，不转移生命周期。 */
    public DefaultServiceBusiness(final ServiceResources resources) { this.resources = java.util.Objects.requireNonNull(resources); }
    /** 每个请求严格字段；未知写结果原样传播，不自动重发。 */
    @Override public JsonObject execute(final String trustedSubject, final JsonObject request) {
        String operation = ServiceJson.string(request, "operation");
        ${operationProtocols ? '''if (ServiceOperationDispatch.isOperation(operation)) {
            throw ${ingress ? 'new ServiceOperationDispatch.Unimplemented()' : 'new UnsupportedOperationException("OPERATION_NOT_IMPLEMENTED")'};
        }
        ''' : ''}${data ? '''if ("userData".equals(operation) && resources.spec().userData()) {
            if (!request.keySet().equals(Set.of("operation", "request")) || !request.get("request").isJsonObject()) {
                throw new IllegalArgumentException("INVALID_REQUEST");
            }
            return ServiceJson.success(resources.documents().execute(trustedSubject, request.get("request").toString()));
        }''' : ''}
        ${push ? '''if ("snapshot".equals(operation) && resources.spec().statePush()) {
            if (!request.keySet().equals(Set.of("operation"))) throw new IllegalArgumentException("INVALID_REQUEST");
            var snapshot = resources.topics().snapshot(ServiceResources.topic(trustedSubject));
            var result = new JsonObject(); result.addProperty("version", Long.toString(snapshot.version()));
            result.addProperty("payloadBase64", java.util.Base64.getEncoder().encodeToString(snapshot.payload()));
            return ServiceJson.success(result);
        }''' : ''}
        switch (operation) {
            ${features.contains(OnlineCapability.chat) ? '''case "chatSend", "chatHistory", "chatReceipt" -> {
                if (resources.spec().chat()) return resources.chatOperations().execute(trustedSubject, request);
            }''' : ''}
            ${features.contains(OnlineCapability.friends) ? '''case "friendsRequest", "friendsAccept", "friendsRemove", "friendsList", "friendsReceipt" -> {
                if (resources.spec().friends()) return resources.friendshipOperations().execute(trustedSubject, request);
            }''' : ''}
            ${features.contains(OnlineCapability.ranking) ? '''case "rankingTop", "rankingSelf", "rankingReceipt" -> {
                if (resources.spec().ranking()) return resources.rankingOperations().execute(trustedSubject, request);
            }''' : ''}
            ${features.contains(OnlineCapability.worldBoss) ? '''case "bossSnapshot", "bossIssue", "bossSubmit", "bossReceipt" -> {
                if (resources.spec().worldBoss()) return resources.bossOperations().execute(trustedSubject, request);
            }''' : ''}
            default -> { /* 未选职责由统一结果明确拒绝。 */ }
        }
        return ServiceJson.error("OPERATION_NOT_SELECTED");
    }
}
''';
}

const _registerLocal =
    '''if (!spec.remote() && ServiceCallRuntime.usesLocalEntry(spec.id())) {
                    var execution = group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors.remoteIo(
                        "local-call-" + spec.id(),
                        java.time.Duration.ofMillis(settings.number(spec.id() + ".runtime.localCall.drainMillis")));
                    executions.put(spec.id(), execution);
                    callRuntime.register(spec.id(), business, Set.of("local"));
                    callRuntime.executor(spec.id(), execution.remoteIoExecutor());
                }
                ''';

const _localApplicationEntry =
    '''/** Invoke a selected local role with the fixed local identity and its configured entry deadline. */
    public java.util.concurrent.CompletionStage<JsonObject> executeLocalAsync(final String service, final JsonObject request) {
        return callRuntime.enterLocal(service, request);
    }
    ''';

String _applicationJava(
        String definitions,
        Map<String,String> identityKeys,
        bool network,
        bool data,
        bool push,
        bool calls,
        bool remote,
        bool direct,
        bool http,
        bool grpc,
        Iterable<ServiceCallTransport> additionalDirectTransports,
        bool state,
        bool stateQueries,
        bool tracing,
        bool discovery,
        bool discoveredCalls,
        bool localCalls,
        {required bool ingress,
        required bool webIngress,
        required bool kcp,
        required bool moduleIngress,
        required bool requestPorts,
        required bool localRequestPorts,
        required bool messages,
        required bool kafkaMessages,
        required bool redisCache,
        required bool postgresqlRepository,
        required bool clickHouseView,
        required bool mongoRepository,
        required bool localActor,
        required bool localPeriodicTask,
        required bool startupConfig,
        required bool localMetrics,
        required bool metricsHttp,
        required bool logQuery,
        required bool localLog,
        required bool kafkaLogExport,
        required bool logCollection,
        required bool csvConfig,
        required bool csvReload,
        required bool nacosDirect,
        required bool leased,
        required bool replicaBudgets}) =>
    '''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.function.Function;

/** 共享组合根：预检选定进程的身份和资源，失败反向回滚；不复制每种玩法入口。 @author zn */
public final class ServiceApplication implements AutoCloseable {
    public static final List<ServiceSpec> SERVICES = List.of($definitions);
@KAFKA_IDENTITY_METHODS@    private final List<ServiceSpec> activeServices;
    private final Map<String, ServiceResources> resources = new LinkedHashMap<>();
    private final Map<String, ServiceBusiness> businesses = new LinkedHashMap<>();${kafkaLogExport ? '\n    private ServiceKafkaLogExportRuntime logExportRuntime;' : ''}${logCollection ? '\n    private ServiceLogCollectorRuntime logCollector;' : ''}
    ${network ? 'private final Map<String, ServiceNetwork> networks = new LinkedHashMap<>();' : ''}
    ${network || localCalls ? 'private final Map<String, group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors> executions = new LinkedHashMap<>();' : ''}
    ${calls ? 'private final ServiceCallRuntime callRuntime;' : ''}
    ${remote ? 'private ServiceRemoteRuntime remoteRuntime;' : ''}${direct ? '\n    private ServiceDirectRuntime directRuntime;' : ''}${kafkaMessages ? '\n    private ServiceKafkaMessageRuntime kafkaMessages;' : ''}${redisCache ? '\n    private ServiceRedisCacheRuntime redisCacheRuntime;' : ''}${postgresqlRepository ? '\n    private ServicePostgresqlRepositoryRuntime postgresqlRepositoryRuntime;' : ''}${mongoRepository ? '\n    private ServiceMongoRepositoryRuntime mongoRepositoryRuntime;' : ''}
    ${localActor ? 'private ServiceLocalActorRuntime localActorRuntime;\n    ' : ''}${localPeriodicTask ? 'private ServiceLocalPeriodicTaskRuntime localPeriodicTaskRuntime;\n    ' : ''}${state ? 'private ServiceStateRuntime stateRuntime;' : ''}
    ${csvReload ? 'private final ServiceCsvReloadRuntime csvReloads = new ServiceCsvReloadRuntime();\n    ' : ''}${stateQueries ? 'private ServiceStateQueries stateQueries;' : ''}
    ${discovery ? 'private ServiceDiscoveryRuntime discoveryRuntime;\n    ' : ''}${nacosDirect ? 'private ServiceNacosDirectDirectory nacosDirect;\n    ' : ''}${leased ? 'private ServiceLeaseDirectory leaseDirectory;\n    ' : ''}${metricsHttp ? 'private ServiceMetricObservationRuntime metricObservations;\n    ' : ''}${logQuery ? 'private ServiceLogQueryRuntime logQueries;\n    ' : ''}${clickHouseView ? 'private ServiceClickHouseView.Runtime clickHouseViews;\n    ' : ''}private boolean closed;
    private Throwable closeFailure;
    /** 默认业务；无隐式外部provider或认证回退。 */
    public ServiceApplication(final ServiceSettings settings) throws java.io.IOException {
        this(settings, ignored -> DefaultServiceBusiness::new);
    }
    /** 按服务注入业务工厂；工厂借用资源，须返回线程安全实例；调用者关闭自身外部业务资源。 */
    public ServiceApplication(final ServiceSettings settings,
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories) throws java.io.IOException {
        this(settings, factories, ignored -> new ServiceRules() { });
    }
    /** 按服务替换权限/验证规则；借用策略须线程安全，规则工厂不取得资源，由调用方管理其外部依赖。 */
    public ServiceApplication(final ServiceSettings settings,
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories,
            final Function<String, ServiceRules> ruleFactories) throws java.io.IOException {
        this(settings, factories, ruleFactories, ServiceProcesses.defaults());
    }
    $serviceProcessFactoriesJava
    /** 固定选择后的共同启动路径；选中服务以外的身份、策略、状态与监听均不取得。 */
    private ServiceApplication(final ServiceSettings ${replicaBudgets ? 'input' : 'settings'},
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories,
            final Function<String, ServiceRules> ruleFactories,
            final List<ServiceSpec> selected) throws java.io.IOException {
        java.util.Objects.requireNonNull(${replicaBudgets ? 'input' : 'settings'}, "settings"); java.util.Objects.requireNonNull(factories, "factories");
        java.util.Objects.requireNonNull(ruleFactories, "ruleFactories");
        activeServices = List.copyOf(selected);${replicaBudgets ? '\n        final ServiceSettings settings = ServiceReplicaNetworkBudgets.select(input, activeServices);' : ''}${network ? '\n        ServiceEndpoints.validateListeners(activeServices, settings);' : ''}
        ${remote || state || discovery || kafkaMessages || nacosDirect || leased ? 'var startups = ServiceProcesses.startup(activeServices);' : ''}
        ${calls ? 'callRuntime = new ServiceCallRuntime(settings);' : ''}
        ${tracing ? 'callRuntime.prepareTracing(activeServices);' : ''}
        ${network ? '''var credentials = new LinkedHashMap<String, ServiceCredentials>();
        var identityKeys = Map.ofEntries(${identityKeys.entries.map((e)=>'Map.entry(${jsonEncode(e.key)}, ${jsonEncode(e.value)})').join(', ')});
        var missing = activeServices.stream().filter(ServiceSpec::remote)
            .filter(spec -> settings.text(spec.id() + ".credentialsFile").isBlank())
            .map(spec -> identityKeys.get(spec.id())).toList();
        if (!missing.isEmpty()) throw new IllegalArgumentException("external credentials file required: " + missing);
        var networksPrepared = new LinkedHashMap<String, ServiceNetwork.Prepared>();
        for (var spec : activeServices) if (spec.remote()) {
            if (!ServiceEndpoints.forService(spec.id()).isEmpty()) {
                networksPrepared.put(spec.id(), ServiceNetwork.prepare(spec.id(), settings));
            }
            credentials.put(spec.id(), ServiceCredentials.load(settings.text(spec.id() + ".credentialsFile"),
                spec.statePush() ? settings.number(spec.id() + ".runtime.topics.maxTopics") : 10000));
        }''' : ''}${logQuery ? '\n        var logQueryPrepared = ServiceLogQueryRuntime.prepare(activeServices, settings);' : ''}
        ${clickHouseView ? 'var clickHousePrepared = ServiceClickHouseView.prepare(activeServices, settings);\n        ' : ''}${remote && kafkaMessages ? 'var kafkaMaterials = new java.util.LinkedHashMap<String, group.zn.zero.rpc.kafka.KafkaRpcDeployment>();\n        ' : ''}${remote ? 'var remotePrepared = ServiceRemoteRuntime.prepare(activeServices, settings, startups${kafkaMessages ? ', kafkaMaterials' : ''});' : ''}${direct ? '\n        var directPrepared = ServiceDirectRuntime.prepare(activeServices, settings, credentials${nacosDirect || leased ? ', startups' : ''});' : ''}${kafkaMessages ? '\n        var kafkaMessagePrepared = ServiceKafkaMessageRuntime.prepare(activeServices, settings, startups${remote ? ', kafkaMaterials' : ''});' : ''}${nacosDirect ? '\n        var nacosPrepared = ServiceNacosDirectDirectory.prepare(activeServices, settings, startups);' : ''}${leased ? '\n        var leasePrepared = ServiceLeaseDirectory.prepare(activeServices, settings, startups);' : ''}
        ${redisCache ? 'var redisPrepared = ServiceRedisCacheRuntime.prepare(activeServices, settings);\n        ' : ''}${postgresqlRepository ? 'var postgresqlPrepared = ServicePostgresqlRepositoryRuntime.prepare(activeServices, settings);\n        ' : ''}${mongoRepository ? 'var mongoPrepared = ServiceMongoRepositoryRuntime.prepare(activeServices, settings);\n        ' : ''}${localActor ? 'var actorPrepared = ServiceLocalActorRuntime.prepare(activeServices, settings);\n        ' : ''}${state ? 'var statePrepared = ServiceStateRuntime.prepare(activeServices, settings);' : ''}
        ${localPeriodicTask ? 'var periodicPrepared = ServiceLocalPeriodicTaskRuntime.prepare(activeServices, settings);\n        ' : ''}${stateQueries ? 'var queriesPrepared = ServiceStateQueries.prepare(activeServices, settings);' : ''}
        ${logCollection ? 'var collectorPrepared = ServiceLogCollectorRuntime.prepare(activeServices, settings);\n        ' : ''}${discovery ? 'var discoveryPrepared = ServiceDiscoveryRuntime.prepare(activeServices, settings, startups);\n        ' : ''}${startupConfig ? 'var startupConfigs = ServiceStartupConfigRuntime.prepare(activeServices, settings);\n        ' : ''}${csvConfig ? 'var csvConfig = ServiceCsvConfigRuntime.prepare(activeServices, settings);\n        ' : ''}${kafkaLogExport ? 'var logExportPrepared = ServiceKafkaLogExportRuntime.prepare(activeServices, settings);\n        ' : localLog ? 'var localLog = ServiceLocalLogRuntime.prepare(activeServices, settings);\n        ' : ''}${localMetrics ? 'var localMetrics = ServiceLocalMetricsRuntime.prepare(activeServices, settings);\n        ' : ''}${metricsHttp ? 'var observationPrepared = ServiceMetricObservationRuntime.prepare(activeServices, settings);\n        ' : ''}${csvReload ? 'var prepared = prepareServiceResources(settings, ruleFactories${network ? ', credentials' : ''});' : '''var prepared = new LinkedHashMap<String, ServiceResources.Prepared>();
        for (var spec : activeServices) prepared.put(spec.id(), ServiceResources.prepare(spec, settings,
            ${network ? 'spec.remote() ? credentials.get(spec.id()).subjects() : ' : ''}Set.of("local"),
            java.util.Objects.requireNonNull(ruleFactories.apply(spec.id()), "rules")));'''}
@KAFKA_IDENTITY_STARTUP@        try {
            ${csvReload ? 'csvReloads.attach(csvConfig.sources());\n            ' : ''}${kafkaLogExport ? 'logExportRuntime = new ServiceKafkaLogExportRuntime();\n            logExportRuntime.start(logExportPrepared);\n            var localLog = ServiceLocalLogRuntime.prepare(activeServices, settings, logExportRuntime);\n            ' : ''}${discovery ? 'if (!discoveryPrepared.isEmpty()) discoveryRuntime = new ServiceDiscoveryRuntime(discoveryPrepared);\n            ' : ''}${network ? '''for (var spec : activeServices) if (spec.remote()) {
                executions.put(spec.id(), group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors.remoteIo(
                    "service-" + spec.id(), java.time.Duration.ofMillis(settings.number(spec.id() + ".runtime.network.closeMillis"))));
            }''' : ''}
            ${remote ? '''remoteRuntime = new ServiceRemoteRuntime(remotePrepared, executions, credentials);
            callRuntime.remote(remoteRuntime);''' : ''}${direct ? '''
            ${nacosDirect ? 'nacosDirect = new ServiceNacosDirectDirectory(nacosPrepared);\n            ' : ''}${leased ? 'leaseDirectory = new ServiceLeaseDirectory(leasePrepared, executions);\n            ' : ''}directRuntime = new ServiceDirectRuntime(directPrepared, executions, callRuntime${nacosDirect ? ', nacosDirect' : ''}${leased ? ', leaseDirectory' : ''});
            callRuntime.direct(directRuntime);''' : ''}${kafkaMessages ? '''
            kafkaMessages = new ServiceKafkaMessageRuntime(kafkaMessagePrepared, executions);
            callRuntime.kafkaMessages(kafkaMessages);''' : ''}
            ${discoveredCalls ? 'if (discoveryRuntime != null) remoteRuntime.discovery(discoveryRuntime);' : ''}
            ${state ? 'stateRuntime = new ServiceStateRuntime(statePrepared, executions, credentials, startups);' : ''}
            ${stateQueries ? 'stateQueries = new ServiceStateQueries(queriesPrepared);' : ''}
            ${clickHouseView ? 'clickHouseViews = new ServiceClickHouseView.Runtime(clickHousePrepared);\n            ' : ''}${stateQueries ? 'remoteRuntime.queries(stateQueries);' : ''}${redisCache ? '\n            redisCacheRuntime = new ServiceRedisCacheRuntime(redisPrepared);' : ''}${postgresqlRepository ? '\n            postgresqlRepositoryRuntime = new ServicePostgresqlRepositoryRuntime(postgresqlPrepared);' : ''}${mongoRepository ? '\n            mongoRepositoryRuntime = new ServiceMongoRepositoryRuntime(mongoPrepared);' : ''}${localActor ? '\n            localActorRuntime = new ServiceLocalActorRuntime(actorPrepared);' : ''}${localPeriodicTask ? '\n            localPeriodicTaskRuntime = new ServiceLocalPeriodicTaskRuntime(periodicPrepared);' : ''}
            for (var spec : activeServices) {
                var owned = new ServiceResources(prepared.get(spec.id())${state ? ', stateRuntime.forService(spec.id())' : ''});
                resources.put(spec.id(), owned);${leased ? '\n                owned.attachLeaseDirectory(leaseDirectory.access(spec.id()));' : ''}
                ${redisCache ? 'owned.attachRedisCaches(redisCacheRuntime.forService(spec.id()));\n                ' : ''}${_attachRepositories(postgresqlRepository, mongoRepository)}${clickHouseView ? 'owned.attachClickHouseViews(clickHouseViews.forService(spec.id()));\n                ' : ''}${localActor ? 'owned.attachLocalActors(localActorRuntime.forService(spec.id()));\n                ' : ''}${localPeriodicTask ? 'owned.attachPeriodicTasks(localPeriodicTaskRuntime.forService(spec.id()));\n                ' : ''}${startupConfig ? 'owned.attachStartupConfigs(startupConfigs.getOrDefault(spec.id(), Map.of()));\n                ' : ''}${csvConfig ? 'owned.attachCsvConfig(csvConfig${csvReload ? '.snapshots()' : ''}.getOrDefault(spec.id(), Map.of()));\n                ' : ''}${csvReload ? 'owned.attachCsvReloads(csvReloads.forService(spec.id()));\n                ' : ''}${localLog ? 'owned.attachLocalLog(localLog.getOrDefault(spec.id(), Map.of()));\n                ' : ''}${localMetrics ? 'owned.attachLocalMetrics(localMetrics.getOrDefault(spec.id(), Map.of()));\n                ' : ''}${discovery ? 'if (discoveryRuntime != null) owned.attachDiscovery(discoveryRuntime.forService(spec.id()));\n                ' : ''}var business = java.util.Objects.requireNonNull(factories.apply(spec.id()).apply(owned), "business");
                ${localCalls ? _registerLocal : ''}businesses.put(spec.id(), ${calls && network ? 'spec.remote() ? callRuntime.register(spec.id(), business, credentials.get(spec.id()).subjects()) : ' : ''}business);
                ${requestPorts && calls ? 'if (spec.remote()${localRequestPorts ? ' || ServiceCallRuntime.usesLocalEntry(spec.id())' : ''}) callRuntime.requestPorts(spec.id(), owned.sealRequestPorts());' : ''}${requestPorts && calls ? '\n                ' : ''}${state && calls ? 'if (spec.remote()) callRuntime.stateBindings(spec.id(), stateRuntime.forService(spec.id()));' : ''}
            }
            ${logQuery ? 'logQueries = new ServiceLogQueryRuntime();\n            logQueries.start(logQueryPrepared);\n            ' : ''}${network ? '''for (var spec : activeServices) if (spec.remote()) {
                if (networksPrepared.containsKey(spec.id())) {
                    networks.put(spec.id(), new ServiceNetwork(spec.id(), settings, credentials.get(spec.id()),
                        resources.get(spec.id()), ${calls && ingress ? 'callRuntime.networkEntry(spec.id())' : 'businesses.get(spec.id())'}, networksPrepared.get(spec.id()), executions.get(spec.id())${moduleIngress ? calls ? ', callRuntime.networkPorts(spec.id())' : ', null' : ''}${logQuery ? ', logQueries' : ''}));
                }
                ${calls ? 'callRuntime.executor(spec.id(), executions.get(spec.id()).remoteIoExecutor());' : ''}
            }''' : ''}
            ${remote ? 'remoteRuntime.bind(callRuntime);' : ''}
            ${discoveredCalls ? 'remoteRuntime.awaitDiscoveredTargets();' : ''}${direct ? '\n            directRuntime.start();' : ''}
            ${kafkaMessages ? 'kafkaMessages.bind(callRuntime);\n            ' : ''}${calls ? 'callRuntime.publish();' : ''}${kafkaMessages ? '\n            kafkaMessages.publish();' : ''}${nacosDirect ? '\n            nacosDirect.publish(directRuntime);' : ''}${leased ? '\n            leaseDirectory.publish(directRuntime);' : ''}
            ${state ? 'stateRuntime.publish();' : ''}
            ${discovery ? 'if (discoveryRuntime != null) discoveryRuntime.publish(networks);\n        ' : ''}${localPeriodicTask ? 'localPeriodicTaskRuntime.start();\n        ' : ''}${metricsHttp ? 'metricObservations = new ServiceMetricObservationRuntime();\n            metricObservations.start(observationPrepared, localMetrics, executions);\n        ' : ''}${logCollection ? 'logCollector = new ServiceLogCollectorRuntime();\n            logCollector.start(collectorPrepared);\n        ' : ''}${csvReload ? 'csvReloads.start();\n        ' : ''}} catch (RuntimeException | Error failure) {
            try { close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }
    ${csvReload ? '''
    private Map<String, ServiceResources.Prepared> prepareServiceResources(final ServiceSettings settings,
            final Function<String, ServiceRules> ruleFactories${network ? ', final Map<String, ServiceCredentials> credentials' : ''}) {
        var prepared = new LinkedHashMap<String, ServiceResources.Prepared>();
        for (var spec : activeServices) prepared.put(spec.id(), ServiceResources.prepare(spec, settings,
            ${network ? 'spec.remote() ? credentials.get(spec.id()).subjects() : ' : ''}Set.of("local"),
            java.util.Objects.requireNonNull(ruleFactories.apply(spec.id()), "rules")));
        return prepared;
    }
    ''' : ''}/** 本地调用只允许本地职责、固定可信本地主体；不开放绕过远端认证的快捷路径。 */
    public synchronized JsonObject executeLocal(final String service, final JsonObject request) {
        var owned = resources.get(service);
        if (closed || owned == null || owned.spec().remote()) throw new IllegalStateException("local service unavailable");
        ${messages ? 'ServiceMessageDispatch.requireRequestResponse(request);\n        ' : ''}${localCalls ? '''if (ServiceCallRuntime.usesLocalEntry(service)) throw new IllegalStateException("selected local call service requires executeLocalAsync");
        ''' : ''}return businesses.get(service).execute("local", request);
    }
    ${localCalls ? _localApplicationEntry : ''}${network ? '''/** 实际绑定端口；服务/传输未选择时为-1。 */
    public int port(final String service, final group.zn.zero.net.ServerType transport) {
        ${http ? '''if (transport == group.zn.zero.net.ServerType.HTTP) return directRuntime == null ? -1 : directRuntime.port(service, "http");
        ''' : ''}var network = networks.get(service); return network == null ? -1 : network.port(transport);
    }''' : ''}${webIngress ? '''
    /** 指定职责的外部 HTTP 监听；无监听时返回 -1。与服务间 HTTP 端口独立。 */
    public synchronized int webPort(final String service) {
        var network = networks.get(service);
        return closed || network == null ? -1 : network.port(group.zn.zero.net.ServerType.HTTP);
    }
''' : ''}
    ${grpc ? '''/** 当前服务的 gRPC 监听端口；未选择或已停止时为 -1。 */
    public int grpcPort(final String service) { return directRuntime == null ? -1 : directRuntime.port(service, "grpc"); }
    ''' : ''}
    ${additionalDirectTransports.isNotEmpty ? '''/** 已绑定的直连端口；当前进程未监听指定传输时为 -1。 */
    public int directPort(final String service, final String transport) {
        return directRuntime == null ? -1 : directRuntime.port(service, transport);
    }''' : ''}
    ${tracing ? '''/** @return 实际取得的有界观察快照；没有装配或启动时停用的服务返回空，已关闭的owner仍可查看。 */
    public java.util.Optional<ServiceTracing.Snapshot> traceSnapshot(final String service) {
        return callRuntime.traceSnapshot(service);
    }''' : ''}
    ${metricsHttp ? '''/** 已选指标模块的实际回环观察端口；其他模块返回 -1。 */
    public synchronized int metricObservationPort(final String module) {
        return closed || metricObservations == null ? -1 : metricObservations.port(module);
    }
    ''' : ''}/** 幂等反向停止；一个关闭失败不阻止其他资源释放，错误聚合不伪装成功。 */
    @Override public synchronized void close() {
        if (closed) {
            if (closeFailure != null) {
                var previous = new IllegalStateException("previous application close failed", closeFailure);
                ${tracing ? '''
                // 有实际完成后可补做的观察清理；首个关闭失败仍向调用者报告。
                try { callRuntime.closeTracing(); } catch (RuntimeException retryFailure) {
                    previous.addSuppressed(retryFailure);
                }''' : ''}
                throw previous;
            }
            return;
        }
        closed = true;
        ${csvReload ? 'csvReloads.seal();\n        ' : ''}Throwable failure = null;
        ${logCollection ? '''try { if (logCollector != null) logCollector.close(); } catch (RuntimeException | Error cause) {
            failure = cause;
        }
        ''' : ''}${localPeriodicTask ? '''try { if (localPeriodicTaskRuntime != null) localPeriodicTaskRuntime.stop(); } catch (RuntimeException | Error cause) {
            ${logCollection ? 'if (failure == null) failure = cause; else failure.addSuppressed(cause);' : 'failure = cause;'}
        }
        ''' : ''}${state ? 'if (stateRuntime != null) stateRuntime.seal();' : ''}
        ${metricsHttp ? '''try { if (metricObservations != null) metricObservations.close(); } catch (RuntimeException | Error cause) {
            ${logCollection ? 'if (failure == null) failure = cause; else failure.addSuppressed(cause);' : 'failure = cause;'}
        }
        ''' : ''}${kafkaMessages ? 'if (kafkaMessages != null) kafkaMessages.stop();\n        ' : ''}${calls ? '''var deadlines = callRuntime.seal();
        ${network ? 'for (var network : networks.values()) network.quiesce();' : ''}${direct ? '\n        if (directRuntime != null) directRuntime.stop();' : ''}
        ${remote ? 'if (remoteRuntime != null) remoteRuntime.stop();' : ''}${nacosDirect ? '\n        $_withdrawNacosDirect' : ''}${leased ? '\n        $_withdrawLeaseDirectory' : ''}
        ${discovery ? '$_withdrawDiscovery\n        ' : ''}for (var entry : new java.util.ArrayList<>(deadlines.entrySet()).reversed()) {
            long deadline = entry.getValue();
            try { callRuntime.await(entry.getKey(), deadline); } catch (RuntimeException | Error cause) {
                if (failure == null) failure = cause; else failure.addSuppressed(cause);
            }
            ${remote ? '''try { if (remoteRuntime != null) remoteRuntime.await(entry.getKey(), deadline); } catch (RuntimeException | Error cause) {
                if (failure == null) failure = cause; else failure.addSuppressed(cause);
            }''' : ''}${direct ? '''
            try { if (directRuntime != null) directRuntime.await(entry.getKey(), deadline); } catch (RuntimeException | Error cause) {
                if (failure == null) failure = cause; else failure.addSuppressed(cause);
            }''' : ''}${kafkaMessages ? '''
            try { if (kafkaMessages != null) kafkaMessages.await(entry.getKey(), deadline); } catch (RuntimeException | Error cause) {
                if (failure == null) failure = cause; else failure.addSuppressed(cause);
            }''' : ''}
            ${network ? '''var network = networks.get(entry.getKey());
            try { if (network != null) network.closeUntil(deadline); } catch (RuntimeException | Error cause) {
                if (failure == null) failure = cause; else failure.addSuppressed(cause);
            }''' : ''}
        }''' : network ? '''${discovery ? '''long quiescedAt = System.nanoTime();
        for (var network : networks.values()) network.quiesce();
        $_withdrawDiscovery
        ''' : ''}for (var network : new java.util.ArrayList<>(networks.values()).reversed()) {
            try { network.${discovery ? 'closeUntil(network.drainDeadline(quiescedAt))' : 'close()'}; } catch (RuntimeException | Error cause) {
                if (failure == null) failure = cause; else failure.addSuppressed(cause);
            }
        }''' : ''}
        ${logQuery ? '''try { if (logQueries != null) logQueries.close(); } catch (RuntimeException | Error cause) {
            if (failure == null) failure = cause; else failure.addSuppressed(cause);
        }
        ''' : ''}${remote ? '''try { if (remoteRuntime != null) remoteRuntime.close(); } catch (RuntimeException | Error cause) {
            if (failure == null) failure = cause; else failure.addSuppressed(cause);
        }''' : ''}${direct ? '''
        try { if (directRuntime != null) directRuntime.close(); } catch (RuntimeException | Error cause) {
            if (failure == null) failure = cause; else failure.addSuppressed(cause);
        }''' : ''}${kafkaMessages ? '''
        try { if (kafkaMessages != null) kafkaMessages.close(); } catch (RuntimeException | Error cause) {
            if (failure == null) failure = cause; else failure.addSuppressed(cause);
        }''' : ''}
        ${localPeriodicTask ? '''try { if (localPeriodicTaskRuntime != null) localPeriodicTaskRuntime.close(); } catch (RuntimeException | Error cause) {
            if (failure == null) failure = cause; else if (failure != cause) failure.addSuppressed(cause);
        }
        ''' : ''}${localActor ? '''try { if (localActorRuntime != null) localActorRuntime.close(); } catch (RuntimeException | Error cause) {
            if (failure == null) failure = cause; else failure.addSuppressed(cause);
        }
        ''' : ''}${redisCache ? '''try { if (redisCacheRuntime != null) redisCacheRuntime.close(); } catch (RuntimeException | Error cause) {
            if (failure == null) failure = cause; else failure.addSuppressed(cause);
        }
        ''' : ''}${mongoRepository ? '''try { if (mongoRepositoryRuntime != null) mongoRepositoryRuntime.close(); } catch (RuntimeException | Error cause) {
            if (failure == null) failure = cause; else failure.addSuppressed(cause);
        }
        ''' : ''}${clickHouseView ? '''try { if (clickHouseViews != null) clickHouseViews.close(); } catch (RuntimeException | Error cause) {
            if (failure == null) failure = cause; else if (failure != cause) failure.addSuppressed(cause);
        }
        ''' : ''}${postgresqlRepository ? '''try { if (postgresqlRepositoryRuntime != null) postgresqlRepositoryRuntime.close(); } catch (RuntimeException | Error cause) {
            if (failure == null) failure = cause; else failure.addSuppressed(cause);
        }
        ''' : ''}${stateQueries ? '''try { if (stateQueries != null) stateQueries.close(); } catch (RuntimeException | Error cause) {
            if (failure == null) failure = cause; else failure.addSuppressed(cause);
        }''' : ''}
        ${state ? '''try { if (stateRuntime != null) stateRuntime.close(); } catch (RuntimeException | Error cause) {
            if (failure == null) failure = cause; else failure.addSuppressed(cause);
        }''' : ''}
        ${discovery ? '''try { if (discoveryRuntime != null) discoveryRuntime.close(); } catch (RuntimeException | Error cause) {
            if (failure == null) failure = cause; else failure.addSuppressed(cause);
        }
        ''' : ''}${nacosDirect ? _closeNacosDirect : ''}${leased ? _closeLeaseDirectory : ''}${network || localCalls ? '''for (var execution : new java.util.ArrayList<>(executions.values()).reversed()) {
            try { execution.close(); } catch (RuntimeException | Error cause) {
                if (failure == null) failure = cause; else failure.addSuppressed(cause);
            }
        }''' : ''}${kafkaLogExport ? '''
        try { if (logExportRuntime != null) logExportRuntime.close(); } catch (RuntimeException | Error cause) {
            if (failure == null) failure = cause; else if (failure != cause) failure.addSuppressed(cause);
        }''' : ''}
        ${csvReload ? '''try { csvReloads.close(); } catch (RuntimeException | Error cause) {
            if (failure == null) failure = cause; else failure.addSuppressed(cause);
        }
        ''' : ''}for (var owned : new java.util.ArrayList<>(resources.values()).reversed()) {
            try {
                ${localCalls || messages ? 'if (callRuntime.deferLocalResourceClose(owned)) continue;\n                ' : ''}owned.close();
                var drained = owned.drained().toCompletableFuture();
                if (!drained.isDone()) throw new IllegalStateException("state work remains after business and network drain");
                drained.join();
            } catch (RuntimeException | Error cause) {
                if (failure == null) failure = cause; else failure.addSuppressed(cause);
            }
        }
        ${tracing ? '''try { callRuntime.closeTracing(); } catch (RuntimeException | Error cause) {
            if (failure == null) failure = cause; else failure.addSuppressed(cause);
        }''' : ''}
        closeFailure = failure;
        if (failure instanceof Error error) throw error;
        if (failure instanceof RuntimeException exception) throw exception;
    }
    /** Java21入口：单进程沿用可选覆盖文件；多进程使用--process 标识 [覆盖文件]，本地模块使用--local。 */
    public static void main(final String[] args) throws Exception {
        String processId = null;
        boolean localOnly = args.length > 0 && "--local".equals(args[0]);
        int configurationIndex = localOnly ? 1 : 0;
        if (args.length > 0 && "--process".equals(args[0])) {
            if (args.length < 2) throw new IllegalArgumentException("process id required");
            processId = args[1];
            ServiceProcesses.services(processId);
            configurationIndex = 2;
        }
        if (args.length > configurationIndex + 1) throw new IllegalArgumentException("at most one configuration file");
        var settings = ServiceSettings.load(args.length == configurationIndex ? null : java.nio.file.Path.of(args[configurationIndex]));
        try (var app = processId != null ? forProcess(processId, settings)
                : localOnly ? forLocal(settings, ignored -> DefaultServiceBusiness::new, ignored -> new ServiceRules() { })
                : new ServiceApplication(settings)) {
            ${network || logCollection ? '''if (app.activeServices().stream().anyMatch(ServiceSpec::remote)) {
            var shutdown = new Thread(app::close, "service-shutdown");
            Runtime.getRuntime().addShutdownHook(shutdown);
            try {
                for (var spec : app.activeServices()) if (spec.remote()) {
                    System.out.println("SERVICE_READY " + spec.id()${network ? ''' + " tcp=" + app.port(spec.id(), group.zn.zero.net.ServerType.TCP)
                        + " websocket=" + app.port(spec.id(), group.zn.zero.net.ServerType.WEBSOCKET)''' : ' + " tcp=-1 websocket=-1"'}${kcp ? '\n                        + " kcp=" + app.port(spec.id(), group.zn.zero.net.ServerType.KCP)' : ''}${webIngress ? '\n                        + " httpIngress=" + app.webPort(spec.id())' : ''}${http ? '\n                        + " http=" + app.port(spec.id(), group.zn.zero.net.ServerType.HTTP)' : ''}${grpc ? '\n                        + " grpc=" + app.grpcPort(spec.id())' : ''}${additionalDirectTransports.map((transport) => '\n                        + " ${transport.listenerKind}=" + app.directPort(spec.id(), "${transport.name}")').join()});
                }
                ${metricsHttp ? 'app.metricObservations.ports().forEach((id, port) -> System.out.println("METRICS_READY " + id + " port=" + port));\n                ' : ''}System.out.flush(); System.in.read();
            } finally { Runtime.getRuntime().removeShutdownHook(shutdown); }
            } else {''' : ''}
            for (var spec : app.activeServices()) {
                ${data ? '''if (spec.userData()) {
                    System.out.println(app.executeLocal(spec.id(), ServiceJson.parse("{\\"operation\\":\\"userData\\",\\"request\\":{\\"operation\\":\\"create\\",\\"key\\":\\"demo\\",\\"expectedVersion\\":\\"0\\",\\"operationId\\":\\"demo-create\\",\\"document\\":{\\"message\\":\\"local\\"}}}")));
                }''' : ''}
                ${push ? '''if (spec.statePush()) System.out.println(app.executeLocal(spec.id(), ServiceJson.parse("{\\"operation\\":\\"snapshot\\"}")));''' : ''}
            }
            System.out.println("LOCAL_COMPLETE");
            ${network || logCollection ? '}' : ''}
        }
    }
}
''';

const _withdrawNacosDirect = r'''try { if (nacosDirect != null) nacosDirect.withdraw(); } catch (RuntimeException | Error cause) {
            if (failure == null) failure = cause; else failure.addSuppressed(cause);
        }''';

const _closeNacosDirect = r'''try { if (nacosDirect != null) nacosDirect.close(); } catch (RuntimeException | Error cause) {
            if (failure == null) failure = cause; else failure.addSuppressed(cause);
        }
        ''';

final _withdrawLeaseDirectory =
    _withdrawNacosDirect.replaceAll('nacosDirect', 'leaseDirectory');
final _closeLeaseDirectory =
    _closeNacosDirect.replaceAll('nacosDirect', 'leaseDirectory');

const _withdrawDiscovery =
    '''try { if (discoveryRuntime != null) discoveryRuntime.withdraw(); } catch (RuntimeException | Error cause) {
            if (failure == null) failure = cause; else failure.addSuppressed(cause);
        }''';
