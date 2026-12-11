import 'package:prototype_catalog/prototype_catalog.dart'
    show
        LocalActorModule,
        LocalCacheModule,
        LocalPeriodicTaskModule,
        MongoRepositoryModule,
        PostgresqlRepositoryModule,
        RedisCacheModule,
        StartupConfigModule,
        CsvConfigModule,
        LocalLogModule,
        LocalMetricsModule,
        serviceDiscoveryParameterPrefix,
        serviceLocalCallParameterPrefix,
        serviceLocalCacheParameterPrefix,
        serviceOtlpParameterPrefix,
        serviceRuntimeParameters,
        serviceTraceParameterPrefix;
import 'package:prototype_domain/prototype_domain.dart';
import 'architecture_dependency.dart';
import 'generation_default_scheme.dart';
import 'service_container_deployment.dart' show ServiceContainerSettings;
import 'service_editing_ids.dart';
import 'config_csv_schema.dart' show ConfigCsvSchema, configCsvSame;
import 'service_configuration.dart';
import 'service_process_network_budget.dart';
import 'service_process_environment.dart';
import 'local_cache_module_plan.dart';
import 'project_generation.dart' show ProjectGenerationException;
import 'local_actor_module_plan.dart';
import 'local_periodic_task_module_plan.dart';
import 'startup_config_module_plan.dart';
import 'csv_config_module_plan.dart';
import 'local_log_module_plan.dart';
import 'local_metrics_module_plan.dart';
import 'mongo_repository_module_plan.dart';
import 'postgresql_repository_module_plan.dart';
import 'redis_cache_module_plan.dart';
import 'online_capability_contribution.dart';
import 'service_requirement_resolution.dart';
import 'service_call_plan.dart';
import 'service_ingress_plan.dart';
import 'service_metric_observation_plan.dart';
import 'service_log_export_plan.dart';
import 'service_log_collection_plan.dart';
import 'service_log_query_plan.dart';
import 'clickhouse_view_module_plan.dart';
import 'service_message_plan.dart';
import 'service_state_plan.dart';
import 'scope_migration_plan.dart';
import 'service_material_reference.dart';
import 'stateless_replica_group.dart';
import 'nacos_direct_directory_plan.dart';
import 'nacos_publication_plan.dart';
import 'lease_directory_plan.dart';
export 'service_requirement_resolution.dart' show ServiceCapabilityContract;

/// 一个按职责贡献的输出器标识，不代表一个固定场景或架构快照。
const serviceAssemblyProfileId = 'service.assembly-v1';

/// 从既有服务/状态域/部署/入口解析实际贡献，不依赖整份蓝图规范相等。
///
/// 所有字段为本次纯计算结果。设计能表达尚未接线的职责时保留并报告缺口，
/// 不选择相近的旧房间配方，也不取得未选择的资源。
class ServiceAssemblyPlan {
  static const missingUserDataDomainDiagnosticCode =
      'SERVICE-USER-DATA-DOMAIN-REQUIRED';
  static const processNodeDiagnosticCode = 'SERVICE-PROCESS-NODE-01';
  static const planningModuleDiagnosticCode = 'MODULE-PLAN-UNBOUND';

  final List<ServiceDesign> services;
  final Map<String, ServiceConfiguration> configurations;
  final List<LocalCacheModulePlan> localCacheModules;
  final List<LocalCacheAccessPlan> localCacheAccesses;
  final List<LocalActorModulePlan> localActorModules;
  final List<LocalPeriodicTaskModulePlan> localPeriodicTaskModules;
  final List<StartupConfigModulePlan> startupConfigModules;
  final List<CsvConfigModulePlan> csvConfigModules;
  final ConfigCsvSchema? csvConfigSchema;
  final List<LocalLogModulePlan> localLogModules;
  final List<ServiceLogCollectionPlan> logCollectors;
  final List<ServiceLogQueryPlan> logQueries;
  final List<ClickHouseViewModulePlan> clickHouseViews;
  Iterable<ServiceLogExportPlan> get logExports =>
      localLogModules.map((module) => module.logExport).nonNulls;
  final List<LocalMetricsModulePlan> localMetricsModules;
  Iterable<ServiceMetricObservationPlan> get metricObservations =>
      localMetricsModules.map((module) => module.observation).whereType<ServiceMetricObservationPlan>();
  final List<RedisCacheModulePlan> redisCacheModules;
  final List<PostgresqlRepositoryModulePlan> postgresqlRepositoryModules;
  final List<MongoRepositoryModulePlan> mongoRepositoryModules;
  final List<ServiceIngressPlan> ingress;
  final List<ServiceMessagePlan> messages;
  final Map<String, BlueprintObject> dataDomains;

  /// 已解析的通用状态声明；运行是否接通须查看同一计划的阻断诊断。
  final List<ServiceStateDomain> stateDomains;
  final Map<String, DataScope> stateScopes;
  final List<ScopeMigrationPlan> scopeMigrations;
  final Map<String, List<BlueprintObject>> endpoints;

  /// 明确消费的远端进程；只是装配事实，不能据此跳过诊断或启动全部服务。
  final Map<String, BlueprintObject> processes;

  /// 已声明并校验的进程到部署节点映射。未分配的进程无条目。
  final Map<String, String> processNodes;
  final Map<String, String?> _processByService;
  final List<ServiceCallLink> calls;
  final List<StatelessReplicaAssembly> statelessReplicas;
  final Map<String, NacosDirectDirectoryPlan> nacosDirectDirectories;
  final Map<String, NacosPublicationPlan> nacosPublications;
  final List<LeaseDirectoryPlan> leaseDirectories;

  /// 共用接收端中，至少一条多节点关系要求在启动时使用非回环地址的配置键。
  final Set<String> nonLoopbackDirectAddresses;
  final Map<String, ServiceKafkaBroker> kafkaBrokers;
  final Map<String, ServiceMaterialReference> materialReferences;
  final Set<String> requiredModules;
  final List<Diagnostic> diagnostics;

  /// 已确认的在线需求中尚无远端服务承担的能力；与覆盖诊断共用同一差集。
  /// 这是只读设计事实，不代表目标可接收这些职责或工程已经准入。
  final Set<OnlineCapability> unassignedOnlineCapabilities;
  final ServiceRequirementResolution requirementResolution;

  /// One set of declarations shared with requirement association; no copied contracts.
  final List<ServiceCapabilityContract> serviceContracts;

  ServiceAssemblyPlan._(
      this.services,
      this.configurations,
      this.localCacheModules,
      this.localCacheAccesses,
      this.localActorModules,
      this.localPeriodicTaskModules,
      this.startupConfigModules,
      this.csvConfigModules,
      this.csvConfigSchema,
      this.localLogModules,
      this.logCollectors,
      this.logQueries,
      this.clickHouseViews,
      this.localMetricsModules,
      this.redisCacheModules,
      this.postgresqlRepositoryModules,
      this.mongoRepositoryModules,
      this.ingress,
      this.messages,
      this.dataDomains,
      this.stateDomains,
      this.stateScopes,
      this.scopeMigrations,
      this.endpoints,
      this.processes,
      this.processNodes,
      this._processByService,
      this.calls,
      this.statelessReplicas,
      this.nacosDirectDirectories,
      this.nacosPublications,
      this.leaseDirectories,
      this.nonLoopbackDirectAddresses,
      this.kafkaBrokers,
      this.materialReferences,
      this.requiredModules,
      this.diagnostics,
      this.unassignedOnlineCapabilities,
      this.requirementResolution,
      this.serviceContracts);

  bool get valid => diagnostics.every((d) => !d.blocking);

  String materialKey(String key) => materialReferences[key]?.externalKey ?? key;
  Iterable<ServiceCallLink> get directCalls =>
      calls.where((call) => call.direct != null);
  late final bool _hasWebIngress = ingress.any((route) => route.transport == 'http');

  String directListenerKind(ServiceCallTransport transport) =>
      _directListenerKind(transport, _hasWebIngress);

  static String _directListenerKind(
          ServiceCallTransport transport, bool webIngress) =>
      transport == ServiceCallTransport.http && webIngress
          ? 'httpRpc'
          : transport.listenerKind;
  late final Map<String, StatelessReplicaAssembly> replicasByService =
      Map.unmodifiable({for (final replica in statelessReplicas) replica.service: replica});
  Iterable<StatelessReplicaAssembly> get staticReplicas => statelessReplicas
      .where((replica) => replica.group.routing == StatelessReplicaRouting.staticDirectory);
  Iterable<StatelessReplicaAssembly> get nacosReplicas => statelessReplicas
      .where((replica) => replica.group.routing == StatelessReplicaRouting.nacosDirectory);
  Iterable<StatelessReplicaAssembly> get leaseReplicas => statelessReplicas
      .where((replica) => replica.group.routing == StatelessReplicaRouting.leaseDirectory);
  Iterable<ServiceCallLink> get httpCalls =>
      calls.where((call) => call.transport.httpFamily);
  Iterable<ServiceCallLink> get grpcCalls =>
      calls.where((call) => call.transport.grpcFamily);

  /// 同一接收服务与传输的关系共享这项约束。
  bool requiresNonLoopback(ServiceCallLink call) => nonLoopbackDirectAddresses
      .contains('${call.target}.${call.transport.name}.listenAddress');
  bool get network => services.any((s) => s.remote);

  bool get collectorOnly => logCollectors.isNotEmpty &&
      calls.isEmpty && messages.isEmpty && metricObservations.isEmpty &&
      services.where((service) => service.remote).every((service) =>
          service.features.isEmpty && !service.nacosDiscovery &&
          endpoints[service.id]!.isEmpty &&
          logCollectors.any((collector) => collector.module.ownerRef == service.id));
  late final Set<String> localCallServices =
      Set.unmodifiable(_localCallServices(services, calls, messages));
  Iterable<String> get tracedServices => configurations.entries
      .where((entry) => entry.value.callTracing)
      .map((entry) => entry.key);
  Iterable<String> get otlpServices => configurations.entries
      .where((entry) => entry.value.hasOtlpTrace)
      .map((entry) => entry.key);
  Iterable<String> get localCacheServices => services
      .where((service) => service.localCache)
      .map((service) => service.id);
  Iterable<String> get discoveryServices => services
      .where((service) => service.nacosDiscovery)
      .map((service) => service.id);
  Set<String> get readRetryServices => {
        for (final call in calls)
          if (call.retryReadOnly) call.source,
      };
  Set<String> get discoveredCallTargets => {
        for (final call in calls)
          if (call.discoverTarget) call.target,
      };

  /// 服务在唯一进程中的归属；非法/歧义设计返回空，由诊断阻断生成。
  String? processFor(String serviceId) => _processByService[serviceId];

  /// 服务所在进程的部署节点，缺失或歧义时为空。
  String? nodeFor(String serviceId) => processNodes[processFor(serviceId)];

  List<ProviderBinding> get bindings => [
        for (final service in services.where((s) => s.features.isEmpty))
          bindingFor(service.id,
              remote: service.remote,
              localCalls: localCallServices.contains(service.id)),
        for (final service in services)
          for (final feature in service.features)
            bindingFor(service.id, remote: service.remote, feature: feature),
        for (final call
            in calls.where((c) => c.transport == ServiceCallTransport.kafka))
          callBindingFor(call.id),
        for (final message in messages.where((route) => route.broker != null))
          kafkaMessageBindingFor(message.id),
        for (final call in directCalls)
          callBindingFor(call.id, transport: call.transport),
        for (final service in tracedServices) traceBindingFor(service),
        for (final service in otlpServices) otlpBindingFor(service),
        for (final service in localCacheServices) localCacheBindingFor(service),
        for (final module in localCacheModules)
          localCacheBindingFor(module.spec.id),
        for (final module in localActorModules)
          localActorBindingFor(module.spec.id),
        for (final module in localPeriodicTaskModules)
          if (module.quartz) quartzTaskBindingFor(module.spec.id)
          else localPeriodicTaskBindingFor(module.spec.id),
        for (final module in startupConfigModules)
          startupConfigBindingFor(module.spec.id),
        for (final module in csvConfigModules)
          if (module.reload) csvReloadBindingFor(module.spec.id)
          else csvConfigBindingFor(module.spec.id),
        for (final module in localLogModules)
          localLogBindingFor(module.spec.id),
        for (final collector in logCollectors) ...[
          logCollectorBindingFor(collector.module.id),
          if (collector.archive != null) logArchiveBindingFor(collector.module.id),
        ],
        for (final query in logQueries) logQueryBindingFor(query.id),
        for (final view in clickHouseViews) clickHouseViewBindingFor(view.spec.id),
        for (final module in localMetricsModules)
          localMetricsBindingFor(module.spec.id),
        for (final module in redisCacheModules)
          redisCacheBindingFor(module.spec.id),
        for (final module in postgresqlRepositoryModules)
          postgresqlRepositoryBindingFor(module.spec.id),
        for (final module in mongoRepositoryModules)
          mongoRepositoryBindingFor(module.spec.id),
        for (final service in discoveryServices) discoveryBindingFor(service),
        for (final call in directCalls.where((call) => call.nacosDirectoryRef != null))
          nacosDirectBindingFor(call.id),
        for (final directory in leaseDirectories)
          leaseDirectoryBindingFor(directory.id),
        for (final domain in stateDomains) stateBindingFor(domain.id),
      ];

  static ProviderBinding nacosDirectBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.nacosDirect.$id',
        providerId: 'repository.nacosDirect.directory',
        moduleId: 'zero-discovery-nacos',
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceNacosDirectDirectory.java',
        ],
      );

  static ProviderBinding leaseDirectoryBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.leaseDirectory.$id',
        providerId: 'repository.leaseDirectory.local',
        moduleId: 'zero-discovery',
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceLeaseRegistry.java',
          'src/main/java/group/zn/zero/prototype/ServiceLeaseDirectory.java',
          'src/main/java/group/zn/zero/prototype/ServiceLeaseProtocol.java',
        ],
      );

  static ProviderBinding localCacheBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.serviceCache.$id',
        providerId: 'repository.serviceCache.local',
        moduleId: 'zero-cache',
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceLocalCache.java'
        ],
      );

  static ProviderBinding redisCacheBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.serviceRedisCache.$id',
        providerId: RedisCacheModule.providerRef,
        moduleId: RedisCacheModule.moduleId,
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceRedisCache.java',
          'src/main/java/group/zn/zero/prototype/ServiceRedisCacheRuntime.java',
        ],
      );

  static ProviderBinding localActorBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.serviceLocalActor.$id',
        providerId: LocalActorModule.providerRef,
        moduleId: LocalActorModule.moduleId,
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceLocalActorRuntime.java',
        ],
      );

  static ProviderBinding localPeriodicTaskBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.serviceLocalPeriodicTask.$id',
        providerId: LocalPeriodicTaskModule.providerRef,
        moduleId: LocalPeriodicTaskModule.moduleId,
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServicePeriodicTask.java',
          'src/main/java/group/zn/zero/prototype/ServiceLocalPeriodicTaskRuntime.java',
        ],
      );

  static ProviderBinding startupConfigBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.serviceStartupConfig.$id',
        providerId: StartupConfigModule.providerRef,
        moduleId: StartupConfigModule.moduleId,
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceStartupConfigRuntime.java',
        ],
      );

  static ProviderBinding quartzTaskBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.serviceQuartzTask.$id',
        providerId: LocalPeriodicTaskModule.quartzProviderRef,
        moduleId: LocalPeriodicTaskModule.moduleId,
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServicePeriodicTask.java',
          'src/main/java/group/zn/zero/prototype/ServiceLocalPeriodicTaskRuntime.java',
          'src/main/java/group/zn/zero/prototype/ServiceQuartzTask.java',
        ],
      );

  static ProviderBinding csvConfigBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.serviceCsvConfig.$id',
        providerId: CsvConfigModule.providerRef,
        moduleId: CsvConfigModule.moduleId,
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceCsvConfigRuntime.java',
        ],
      );

  static ProviderBinding localLogBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.serviceLocalLog.$id',
        providerId: LocalLogModule.providerRef,
        moduleId: LocalLogModule.moduleId,
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceLocalLog.java',
          'src/main/java/group/zn/zero/prototype/ServiceLocalLogRuntime.java',
        ],
      );

  static ProviderBinding csvReloadBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.serviceCsvReload.$id',
        providerId: CsvConfigModule.reloadProviderRef,
        moduleId: CsvConfigModule.moduleId,
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceCsvConfigRuntime.java',
          'src/main/java/group/zn/zero/prototype/ServiceCsvReload.java',
          'src/main/java/group/zn/zero/prototype/ServiceCsvReloadRuntime.java',
          'src/main/java/group/zn/zero/prototype/config/ConfigView.java',
        ],
      );

  static ProviderBinding logCollectorBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.serviceLogCollector.$id',
        providerId: ModuleInstanceSpec.logCollectorProviderRef,
        moduleId: 'zero-runtime-bootstrap',
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceLogCollectorRuntime.java',
          'src/main/java/group/zn/zero/prototype/ServiceClickHouseLogWriter.java',
        ],
      );

  static ProviderBinding logArchiveBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.serviceLogArchive.$id',
        providerId: 'repository.serviceLogArchive.webHdfs',
        moduleId: 'zero-runtime-bootstrap',
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceWebHdfsLogArchive.java',
        ],
      );

  static ProviderBinding logQueryBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.serviceLogQuery.$id',
        providerId: 'repository.serviceLogQuery.clickhouse',
        moduleId: 'zero-net',
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceLogQueryRuntime.java',
          'src/main/java/group/zn/zero/prototype/ServiceClickHouseLogReader.java',
        ],
      );

  static ProviderBinding clickHouseViewBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.clickHouseView.$id',
        providerId: ModuleInstanceSpec.clickHouseViewProviderRef,
        moduleId: 'zero-core',
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceClickHouseView.java',
        ],
      );

  static ProviderBinding localMetricsBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.serviceLocalMetrics.$id',
        providerId: LocalMetricsModule.providerRef,
        moduleId: LocalMetricsModule.moduleId,
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceLocalMetricsRuntime.java',
        ],
      );

  static ProviderBinding postgresqlRepositoryBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.servicePostgresqlRepository.$id',
        providerId: PostgresqlRepositoryModule.providerRef,
        moduleId: PostgresqlRepositoryModule.moduleId,
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServicePostgresqlRepositoryRuntime.java',
        ],
      );

  static ProviderBinding mongoRepositoryBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.serviceMongoRepository.$id',
        providerId: MongoRepositoryModule.providerRef,
        moduleId: MongoRepositoryModule.moduleId,
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceMongoRepositoryRuntime.java',
        ],
      );

  static ProviderBinding discoveryBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.serviceDiscovery.$id',
        providerId: 'repository.serviceDiscovery.nacos',
        moduleId: 'zero-discovery-nacos',
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceDiscoveryRuntime.java',
          'src/main/java/group/zn/zero/prototype/ServiceDiscoveryDirectory.java',
        ],
      );

  static ProviderBinding traceBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.serviceTrace.$id',
        providerId: 'repository.serviceTrace.bounded',
        moduleId: 'zero-log',
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceTracing.java'
        ],
      );

  static ProviderBinding otlpBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.serviceTraceOtlp.$id',
        providerId: 'repository.serviceTrace.otlpHttp',
        moduleId: 'zero-log-otlp-http',
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceTracing.java'
        ],
      );

  /// 通信绑定复用于显式来源重审；不从旧蓝图复制不可信映射。
  static ProviderBinding callBindingFor(String id,
          {ServiceCallTransport transport = ServiceCallTransport.kafka}) =>
      ProviderBinding(
        contractRef: 'contract.serviceCall.$id',
        providerId: 'repository.serviceCall.${transport.name}',
        moduleId: transport.direct ? 'zero-rpc' : 'zero-rpc-kafka',
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: [
          transport.direct
              ? 'src/main/java/group/zn/zero/prototype/ServiceDirectRuntime.java'
              : 'src/main/java/group/zn/zero/prototype/ServiceRemoteRuntime.java'
        ],
      );

  static ProviderBinding kafkaMessageBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.serviceMessage.$id',
        providerId: 'repository.serviceMessage.kafka',
        moduleId: 'zero-rpc-kafka',
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceKafkaMessageRuntime.java',
        ],
      );

  /// 持久状态来源与用户能力独立；声明不代表运行已验收。
  static ProviderBinding stateBindingFor(String id) => ProviderBinding(
        contractRef: 'contract.serviceState.$id',
        providerId: 'repository.serviceState.postgresql',
        moduleId: 'zero-ownership-postgresql',
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: const [
          'src/main/java/group/zn/zero/prototype/ServiceStateRuntime.java'
        ],
      );

  /// 同一实现绑定元数据供装配与显式来源重审使用；声明不代表准入或运行验证。
  static ProviderBinding bindingFor(String serviceId,
          {required bool remote,
          bool localCalls = false,
          OnlineCapability? feature}) =>
      ProviderBinding(
        contractRef:
            'contract.service.$serviceId.${feature?.name ?? 'customBusiness'}',
        providerId:
            'repository.service.${feature?.name ?? (localCalls ? 'localCall' : 'customBusiness')}',
        moduleId: feature == null
            ? (remote || localCalls ? 'zero-runtime-bootstrap' : 'zero-core')
            : onlineCapabilityContribution(feature).module,
        artifactRef: 'repository.working-tree',
        templateRef: serviceAssemblyProfileId,
        generatedFiles: List.unmodifiable([
          'src/main/java/group/zn/zero/prototype/ServiceApplication.java',
          feature == null
              ? 'src/main/java/group/zn/zero/prototype/ServiceBusiness.java'
              : 'src/main/java/group/zn/zero/prototype/ServiceResources.java',
        ]),
      );

  static bool applies(BlueprintDocument blueprint) =>
      blueprint.extensions.containsKey(RuntimeBoundary.extensionKey) ||
      blueprint.extensions.containsKey(ScopeMigrationSpec.extensionKey) ||
      blueprint.extensions.containsKey(ReferenceMappingProvenance.extensionKey) ||
      blueprint.architecture.moduleInstances.isNotEmpty ||
      blueprint.architecture.ports.isNotEmpty ||
      blueprint.architecture.links.any(ArchitecturePortLink.isDeclared) ||
      blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion;

  factory ServiceAssemblyPlan.resolve(BlueprintDocument blueprint) {
    final builder = _AssemblyResolver(blueprint);
    builder.resolve();
    return builder.snapshot();
  }

  /// 派生契约只读取服务职责，不作为另一份可编辑的需求事实源。
  List<CapabilityContract> get contracts => List.unmodifiable([
        ...serviceContracts.map((entry) => entry.contract),
        for (final domain in stateDomains)
          CapabilityContract(
            id: 'contract.serviceState.${domain.id}',
            requirementRef: 'serviceState.${domain.id}',
            portRef: 'port.serviceState.${domain.id}',
            inputs: const [
              'trusted-subject',
              'authorized-pure-mutation',
              'original-intent',
              'expected-version',
              'original-request-deadline'
            ],
            outputs: const [
              'atomic-state-and-original-response',
              'receipt-or-unobserved',
              'explicit-unknown-outcome'
            ],
            stateOwnerRef: domain.owner,
            executionDomainRef: 'managed.${domain.owner}',
            failurePolicy: const {
              'retry': 'none',
              'fallback': 'none',
              'leaseLoss': 'stop-writes',
              'recovery': 'query-original-intent'
            },
            resourceBudget: {
              'actualWork': configurations[domain.owner]
                  ?['runtime.state.maxInflight'],
              'connections': configurations[domain.owner]
                  ?['runtime.state.maxConnections'],
            },
            acceptanceRefs: const [],
            status: const ObjectStatus(
                tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          ),
        for (final call in calls
            .where((c) => c.transport != ServiceCallTransport.inProcess))
          CapabilityContract(
            id: 'contract.serviceCall.${call.id}',
            requirementRef: 'serviceCall.${call.id}',
            portRef: 'port.serviceCall.${call.id}',
            inputs: [
              'trusted-subject',
              call.stateDomainRef == null
                  ? 'declared-read-only-operation'
                  : 'original-state-intent',
              'original-request-deadline',
              if (call.commitsState)
                'authoritative-owner-fence',
            ],
            outputs: const [
              'bounded-business-result',
              'explicit-unknown-or-rejected-result'
            ],
            stateOwnerRef: call.target,
            executionDomainRef: 'managed.${call.target}',
            failurePolicy: {
              'retry': call.retryReadOnly ? 'bounded-read-only' : 'none',
              'fallback': 'none',
              'routing': call.stateDomainRef == null
                  ? (call.discoverTarget
                      ? 'nacos-round-robin-instance'
                      : call.direct?.routing ?? 'declared-stateless-service')
                  : call.commitsState
                      ? 'authoritative-lease-exact-incarnation'
                      : 'direct-original-receipt-query',
              'mutation': call.commitsState
                  ? 'persistent-idempotent-commit'
                  : 'forbidden-by-read-only-contract',
            },
            resourceBudget: {
              'targetActualWork': configurations[call.target]
                  ?['runtime.network.maxInflight'],
              if (call.retryReadOnly)
                'sourceLogicalCalls': configurations[call.source]
                    ?['runtime.rpc.maxInflight'],
            },
            acceptanceRefs: const [],
            status: const ObjectStatus(
                tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          ),
        for (final message in messages.where((route) => route.broker != null))
          CapabilityContract(
            id: 'contract.serviceMessage.${message.id}',
            requirementRef: 'serviceMessage.${message.id}',
            portRef: message.link.targetPortRef,
            inputs: ['trusted-subject', message.contract.wireMessage, 'original-message-deadline'],
            outputs: message.subscription
                ? const ['independent-subscription-disposition']
                : const ['broker-producer-acknowledgement'],
            stateOwnerRef: message.target.id,
            executionDomainRef: 'managed.${message.target.id}',
            failurePolicy: const {
              'businessRetry': 'none',
              'delivery': 'broker-redelivery-before-commit',
              'persistentState': 'requires-separate-owner-contract',
            },
            resourceBudget: {
              'sourcePublish': configurations[message.source.id]?['runtime.rpc.maxInflight'],
              'targetActualWork': configurations[message.target.id]?['runtime.network.maxInflight'],
            },
            acceptanceRefs: const [],
            status: const ObjectStatus(
                tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          ),
        for (final service in discoveryServices)
          CapabilityContract(
            id: 'contract.serviceDiscovery.$service',
            requirementRef: 'serviceDiscovery.$service',
            portRef: 'port.serviceDiscovery.$service',
            inputs: const ['ready-listener', 'fixed-project-scope'],
            outputs: const ['ephemeral-endpoint', 'healthy-directory-snapshot'],
            stateOwnerRef: service,
            executionDomainRef: 'managed.$service',
            failurePolicy: const {
              'startup': 'fail-and-withdraw-owned-registrations',
              'lookup': 'no-local-fallback',
              'shutdown': 'withdraw-before-drain',
            },
            resourceBudget: {
              for (final entry in configurations[service]!.values.entries)
                if (entry.key.startsWith(serviceDiscoveryParameterPrefix))
                  entry.key: entry.value.value,
            },
            acceptanceRefs: const [],
            status: const ObjectStatus(
                tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          ),
        for (final call in directCalls)
          if (nacosDirectDirectories[call.source] case final directory?
              when call.nacosDirectoryRef == directory.id)
            CapabilityContract(
              id: 'contract.nacosDirect.${call.id}',
              requirementRef: call.id,
              portRef: call.portLink!.sourcePortRef,
              stateOwnerRef: directory.id,
              executionDomainRef: 'managed.${call.source}',
              inputs: const ['explicit-directory-node', 'ready-tcp-listener'],
              outputs: const ['ephemeral-endpoint', 'signed-incarnation-bound-response'],
              failurePolicy: const {
                'lookup': 'fresh-unique-healthy-match',
                'retry': 'none',
                'shutdown': 'withdraw-before-drain',
              },
              resourceBudget: {
                for (final entry in configurations[call.source]!.values.entries)
                  if (entry.key.startsWith(serviceDiscoveryParameterPrefix))
                    entry.key: entry.value.value,
              },
              status: const ObjectStatus(
                  tool: ToolCapabilityState.plannable,
                  implementation: ImplementationState.contractExists),
            ),
        for (final directory in leaseDirectories)
          CapabilityContract(
            id: 'contract.leaseDirectory.${directory.id}',
            requirementRef: directory.call.id,
            portRef: directory.call.portLink!.sourcePortRef,
            stateOwnerRef: directory.id,
            executionDomainRef: 'managed.${directory.id}',
            inputs: ['signed-registration', 'renewal-sequence',
              if (directory.replica != null) 'declared-replica-member'],
            outputs: ['bounded-lease-snapshot',
              if (directory.replica != null) 'member-and-incarnation-bound-endpoint'
              else 'incarnation-bound-endpoint'],
            failurePolicy: const {
              'expiredLease': 'withdraw-from-directory',
              'registryRestart': 'new-epoch-and-reregister',
              'businessRetry': 'none',
            },
            resourceBudget: {
              'leaseMillis': directory.target.leaseMillis,
              'heartbeatMillis': directory.target.heartbeatMillis,
              'requestTimeoutMillis': directory.target.requestTimeoutMillis,
            },
            status: const ObjectStatus(
                tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          ),
        for (final service in localCacheServices)
          _cacheContract(service, service, configurations[service]!.values),
        for (final module in localCacheModules)
          _cacheContract(
              module.spec.id, module.spec.ownerRef, module.configuration),
        for (final module in redisCacheModules)
          CapabilityContract(
            id: 'contract.serviceRedisCache.${module.spec.id}',
            requirementRef: 'serviceRedisCache.${module.spec.id}',
            portRef: module.link.sourcePortRef,
            stateOwnerRef: module.spec.ownerRef,
            executionDomainRef: 'managed.${module.spec.id}',
            inputs: const ['bounded-cache-key', 'bounded-cache-value'],
            outputs: const ['isolated-ttl-cache-entry'],
            failurePolicy: const {'fallback': 'none', 'writeOutcome': 'possibly-unknown'},
            resourceBudget: {
              'connections': module.configuration['${RedisCacheModule.prefix}maxConnections']!.value,
            },
            status: const ObjectStatus(tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          ),
        for (final module in localActorModules)
          CapabilityContract(
            id: 'contract.serviceLocalActor.${module.spec.id}',
            requirementRef: 'serviceLocalActor.${module.spec.id}',
            portRef: 'port.localActor.${module.spec.id}',
            stateOwnerRef: module.spec.ownerRef,
            executionDomainRef: 'managed.${module.spec.id}',
            inputs: const ['actor-lane-key', 'user-actor-message'],
            outputs: const ['ordered-handler-stage'],
            failurePolicy: const {'timeout': 'observe-and-isolate-lane', 'close': 'drain-actual-stage'},
            resourceBudget: {
              'pending': module.configuration['${LocalActorModule.prefix}maxPendingTotal']!.value,
            },
            status: const ObjectStatus(tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          ),
        for (final module in localPeriodicTaskModules)
          CapabilityContract(
            id: 'contract.${module.quartz ? 'serviceQuartzTask' : 'serviceLocalPeriodicTask'}.${module.spec.id}',
            requirementRef: '${module.quartz ? 'serviceQuartzTask' : 'serviceLocalPeriodicTask'}.${module.spec.id}',
            portRef: 'port.localPeriodicTask.${module.spec.id}',
            stateOwnerRef: module.spec.ownerRef,
            executionDomainRef: 'managed.${module.spec.id}',
            inputs: const ['user-periodic-action'],
            outputs: const ['tracked-maintenance-stage'],
            failurePolicy: {'overlap': 'skip-tick', 'failure': 'count-and-continue', 'close': 'drain-actual-stage',
              if (module.quartz) 'misfire': 'skip'},
            resourceBudget: const {'actualInFlight': 1},
            status: const ObjectStatus(tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          ),
        for (final module in startupConfigModules)
          CapabilityContract(
            id: 'contract.serviceStartupConfig.${module.spec.id}',
            requirementRef: 'serviceStartupConfig.${module.spec.id}',
            portRef: 'port.startupConfig.${module.spec.id}',
            stateOwnerRef: module.spec.ownerRef,
            executionDomainRef: 'startup.${module.spec.ownerRef}',
            inputs: const ['external-utf8-properties'],
            outputs: const ['immutable-config-with-file-origin'],
            failurePolicy: const {'missing-or-invalid': 'stop-before-service-factories'},
            resourceBudget: {
              'bytes': module.configuration['${StartupConfigModule.prefix}maxFileBytes']!.value,
              'entries': module.configuration['${StartupConfigModule.prefix}maxEntries']!.value,
            },
            status: const ObjectStatus(tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          ),
        for (final module in csvConfigModules)
          CapabilityContract(
            id: 'contract.${module.reload ? 'serviceCsvReload' : 'serviceCsvConfig'}.${module.spec.id}',
            requirementRef: '${module.reload ? 'serviceCsvReload' : 'serviceCsvConfig'}.${module.spec.id}',
            portRef: 'port.csvConfig.${module.spec.id}',
            stateOwnerRef: module.spec.ownerRef,
            executionDomainRef: 'startup.${module.spec.ownerRef}',
            inputs: [module.nacosSource == null ? 'external-utf8-csv-package' : 'nacos-config-item',
              'explicit-typed-schema'],
            outputs: ['immutable-typed-table-snapshots', if (module.reload) 'versioned-package-refresh'],
            failurePolicy: {'missing-or-invalid': 'stop-before-service-factories',
              if (module.reload) 'refresh-failed': 'retain-last-published-package'},
            resourceBudget: {
              'bytesPerTable': module.configuration[CsvConfigModule.maxFileBytes]!.value,
              'rowsPerTable': module.configuration[CsvConfigModule.maxRows]!.value,
              'bytesPerCell': module.configuration[CsvConfigModule.maxCellBytes]!.value,
              if (module.reload) ...{
                'maxInFlight': 1,
                'drainMillis': module.configuration[CsvConfigModule.drainMillis]!.value,
              },
            },
            status: const ObjectStatus(tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          ),
        for (final module in localLogModules)
          CapabilityContract(
            id: 'contract.serviceLocalLog.${module.spec.id}',
            requirementRef: 'serviceLocalLog.${module.spec.id}',
            portRef: 'port.localLog.${module.spec.id}',
            stateOwnerRef: module.spec.ownerRef,
            executionDomainRef: 'local.${module.spec.ownerRef}',
            inputs: const ['diagnostic-records'],
            outputs: const ['bounded-local-record-history'],
            failurePolicy: const {'overflow': 'evict-oldest-record', 'invalid-record': 'reject'},
            resourceBudget: {'records': module.recordCapacity.value},
            status: const ObjectStatus(tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          ),
        for (final collector in logCollectors)
          CapabilityContract(
            id: 'contract.serviceLogCollector.${collector.module.id}',
            requirementRef: 'serviceLogCollector.${collector.module.id}',
            portRef: collector.collection.sourcePortRef,
            stateOwnerRef: collector.module.ownerRef,
            executionDomainRef: 'managed.${collector.module.id}',
            inputs: const ['versioned-kafka-log-record'],
            outputs: [
              if (collector.output != null) 'confirmed-clickhouse-log-row',
              if (collector.archive != null) 'confirmed-hdfs-log-file',
              'committed-kafka-offset',
            ],
            failurePolicy: const {
              'unconfirmed-write': 'retain-offset-and-redeliver',
              'invalid-record': 'stop-and-retain-offset',
            },
            resourceBudget: {
              'recordsPerPoll': collector.input.batchSize,
              if (collector.output case final output?) 'writeMillis': output.writeTimeoutMillis,
              if (collector.archiveOutput case final archive?) 'archiveMillis': archive.writeTimeoutMillis,
            },
            status: const ObjectStatus(tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          ),
        for (final collector in logCollectors)
          if (collector.archive case final archive?)
            CapabilityContract(
              id: 'contract.serviceLogArchive.${collector.module.id}',
              requirementRef: 'serviceLogArchive.${collector.module.id}',
              portRef: archive.sourcePortRef,
              stateOwnerRef: collector.module.ownerRef,
              executionDomainRef: 'managed.${collector.module.id}',
              inputs: const ['versioned-kafka-log-record', 'webhdfs-delegation-token'],
              outputs: const ['confirmed-hdfs-log-file'],
              failurePolicy: const {'existing-file': 'confirm-exact-bytes', 'conflict': 'retain-offset'},
              resourceBudget: {'writeMillis': collector.archiveOutput!.writeTimeoutMillis},
              status: const ObjectStatus(tool: ToolCapabilityState.plannable,
                  implementation: ImplementationState.contractExists),
            ),
        for (final query in logQueries)
          CapabilityContract(
            id: 'contract.serviceLogQuery.${query.id}',
            requirementRef: 'serviceLogQuery.${query.id}',
            portRef: query.link.targetPortRef,
            stateOwnerRef: query.service,
            executionDomainRef: 'network.${query.service}',
            inputs: const ['authenticated-subject', 'kafka-coordinate-cursor'],
            outputs: const ['bounded-collected-log-page'],
            failurePolicy: const {'storage-unavailable': 'reject', 'coordinate-conflict': 'reject'},
            resourceBudget: {'maxPageSize': query.binding.maxPageSize,
              'deadlineMillis': query.binding.deadlineMillis, 'maxInFlight': query.binding.maxInFlight},
            status: const ObjectStatus(tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          ),
        for (final view in clickHouseViews)
          CapabilityContract(
            id: 'contract.clickHouseView.${view.spec.id}',
            requirementRef: 'clickHouseView.${view.spec.id}',
            portRef: view.link.sourcePortRef,
            stateOwnerRef: view.spec.ownerRef,
            executionDomainRef: 'managed.${view.spec.id}',
            inputs: ['bound-equality-key:${view.view.keyType}'],
            outputs: const ['bounded-view-projection'],
            failurePolicy: const {'unavailable': 'reject', 'overflow': 'reject'},
            resourceBudget: {'rows': view.view.rowLimit, 'deadlineMillis': view.view.timeoutMillis,
              'maxInFlight': view.view.maxInFlight},
            status: const ObjectStatus(tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          ),
        for (final module in localMetricsModules)
          CapabilityContract(
            id: 'contract.serviceLocalMetrics.${module.spec.id}',
            requirementRef: 'serviceLocalMetrics.${module.spec.id}',
            portRef: 'port.localMetrics.${module.spec.id}',
            stateOwnerRef: module.spec.ownerRef,
            executionDomainRef: 'local.${module.spec.ownerRef}',
            inputs: const ['metric-definitions', 'metric-samples'],
            outputs: const ['bounded-local-sample-history'],
            failurePolicy: const {'overflow': 'evict-oldest-sample', 'invalid-sample': 'reject'},
            resourceBudget: {'samples': module.sampleCapacity.value},
            status: const ObjectStatus(tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          ),
        for (final module in postgresqlRepositoryModules)
          CapabilityContract(
            id: 'contract.servicePostgresqlRepository.${module.spec.id}',
            requirementRef: 'servicePostgresqlRepository.${module.spec.id}',
            portRef: module.link.sourcePortRef,
            stateOwnerRef: module.spec.ownerRef,
            executionDomainRef: 'managed.${module.spec.id}',
            inputs: const ['typed-repository-definition', 'versioned-entity'],
            outputs: const ['typed-crud-repository'],
            failurePolicy: const {'fallback': 'none', 'writeOutcome': 'possibly-unknown'},
            resourceBudget: {
              'connections': module.configuration['${PostgresqlRepositoryModule.prefix}maxConnections']!.value,
            },
            status: const ObjectStatus(tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          ),
        for (final module in mongoRepositoryModules)
          CapabilityContract(
            id: 'contract.serviceMongoRepository.${module.spec.id}',
            requirementRef: 'serviceMongoRepository.${module.spec.id}',
            portRef: module.link.sourcePortRef,
            stateOwnerRef: module.spec.ownerRef,
            executionDomainRef: 'managed.${module.spec.id}',
            inputs: const ['typed-repository-definition', 'versioned-entity'],
            outputs: const ['typed-crud-repository'],
            failurePolicy: const {'fallback': 'none', 'writeOutcome': 'possibly-unknown'},
            resourceBudget: {
              'connections': module.configuration['${MongoRepositoryModule.prefix}maxConnections']!.value,
            },
            status: const ObjectStatus(tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          ),
        for (final service in tracedServices)
          CapabilityContract(
            id: 'contract.serviceTrace.$service',
            requirementRef: 'serviceTrace.$service',
            portRef: 'port.serviceTrace.$service',
            inputs: const [
              'authenticated-framework-call',
              'signed-parent',
              'actual-completion'
            ],
            outputs: const [
              'bounded-in-memory-spans',
              'fixed-diagnostic-counters'
            ],
            stateOwnerRef: service,
            executionDomainRef: 'managed.$service',
            failurePolicy: const {
              'saturation': 'omit-observation-with-counter',
              'businessOutcome': 'preserve',
              'close': 'drain-actual-work-before-exporter',
            },
            resourceBudget: {
              'samplePerMille': configurations[service]![
                  '${serviceTraceParameterPrefix}samplePerMille'],
              'activeAndExportEach': configurations[service]![
                  '${serviceTraceParameterPrefix}maxInflight'],
              'retainedSpans': configurations[service]![
                  '${serviceTraceParameterPrefix}retainedSpans'],
            },
            acceptanceRefs: const [],
            status: const ObjectStatus(
                tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          ),
        for (final service in otlpServices)
          CapabilityContract(
            id: 'contract.serviceTraceOtlp.$service',
            requirementRef: 'serviceTraceOtlp.$service',
            portRef: 'port.serviceTraceOtlp.$service',
            inputs: const ['admitted-sampled-framework-span'],
            outputs: const ['loopback-otlp-http-json', 'export-failure-count'],
            stateOwnerRef: service,
            executionDomainRef: 'managed.$service',
            failurePolicy: const {
              'export': 'bounded-without-application-retry',
              'businessOutcome': 'preserve',
              'close': 'drain-then-close-owned-transport',
            },
            resourceBudget: {
              for (final entry in configurations[service]!.values.entries)
                if (entry.key.startsWith(serviceOtlpParameterPrefix))
                  entry.key: entry.value.value,
            },
            acceptanceRefs: const [],
            status: const ObjectStatus(
                tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          ),
        for (final service in services.where((s) => s.features.isEmpty))
          CapabilityContract(
            id: 'contract.service.${service.id}.customBusiness',
            requirementRef: 'service.${service.id}.customBusiness',
            portRef: 'port.service.${service.id}.customBusiness',
            inputs: [
              service.remote ? 'authenticated-request' : 'local-request'
            ],
            outputs: const [
              'business-result',
              'explicit-unsupported-operation'
            ],
            stateOwnerRef: service.id,
            executionDomainRef: service.remote
                ? 'managed.${service.id}'
                : 'caller.${service.id}',
            failurePolicy: {
              'retry': 'none',
              'businessRules': 'developer-owned',
              'timeout': service.remote
                  ? 'result-unknown-after-dispatch;developer-provides-write-query'
                  : 'caller-owned;no-background-timeout',
            },
            resourceBudget: Map.unmodifiable({
              for (final entry in configurations[service.id]!.values.entries)
                entry.key: entry.value.value,
            }),
            acceptanceRefs: const [],
            status: const ObjectStatus(
              tool: ToolCapabilityState.plannable,
              implementation: ImplementationState.contractExists,
            ),
          ),
      ]);
}

CapabilityContract _cacheContract(String id, String owner,
        Map<String, EffectiveServiceParameter> configuration) =>
    CapabilityContract(
      id: 'contract.serviceCache.$id',
      requirementRef: 'serviceCache.$id',
      portRef: 'port.serviceCache.$id',
      inputs: const ['bounded-utf8-key', 'bounded-utf8-value'],
      outputs: const ['cache-hit-or-miss', 'explicit-invalidation'],
      stateOwnerRef: owner,
      executionDomainRef: 'managed.$owner',
      failurePolicy: const {
        'capacity': 'evict-oldest-entry',
        'lifetime': 'service-instance-only',
      },
      resourceBudget: {
        for (final entry in configuration.entries)
          if (entry.key.startsWith(serviceLocalCacheParameterPrefix))
            entry.key: entry.value.value,
      },
      acceptanceRefs: const [],
      status: const ObjectStatus(
          tool: ToolCapabilityState.plannable,
          implementation: ImplementationState.contractExists),
    );

List<ServiceCapabilityContract> _serviceContracts(List<ServiceDesign> services,
    Map<String, ServiceConfiguration> configurations) {
  final contracts = <ServiceCapabilityContract>[];
  for (final service in services) {
    for (final feature in service.features) {
      final contribution =
          serviceCapabilityContribution(feature, service.location);
      contracts.add(ServiceCapabilityContract(
          service,
          feature,
          CapabilityContract(
            id: 'contract.service.${service.id}.${feature.name}',
            requirementRef: 'service.${service.id}.${feature.name}',
            portRef: 'port.service.${service.id}.${feature.name}',
            inputs: contribution.inputs,
            outputs: contribution.outputs,
            stateOwnerRef: service.id,
            executionDomainRef: service.remote
                ? 'managed.${service.id}'
                : 'caller.${service.id}',
            failurePolicy: contribution.failurePolicy,
            resourceBudget: Map.unmodifiable({
              for (final entry in configurations[service.id]!.values.entries)
                entry.key: entry.value.value,
            }),
            acceptanceRefs: const [],
            status: const ObjectStatus(
                tool: ToolCapabilityState.plannable,
                implementation: ImplementationState.contractExists),
          )));
    }
  }
  return List.unmodifiable(contracts);
}

Set<String> _localCallServices(List<ServiceDesign> services,
    List<ServiceCallLink> calls, List<ServiceMessagePlan> messages) {
  final local = {
    for (final service in services)
      if (!service.remote) service.id
  };
  return {
    for (final call in calls)
      if (call.operationContract != null &&
          local.contains(call.source) &&
          local.contains(call.target)) ...[call.source, call.target],
    for (final message in messages)
      if (!message.source.remote) ...[message.source.id, message.target.id],
  };
}

class _AssemblyResolver {
  final BlueprintDocument blueprint;
  late final _frameworkModules = {
    for (final module in blueprint.architecture.moduleInstances)
      if (module.isOtlpTrace || module.isNacosDiscovery)
        (module.ownerRef, module.definitionRef): module,
  };
  final services = <ServiceDesign>[];
  final configurations = <String, ServiceConfiguration>{};
  final localCacheModules = <LocalCacheModulePlan>[];
  final localCacheAccesses = <LocalCacheAccessPlan>[];
  final localActorModules = <LocalActorModulePlan>[];
  final localPeriodicTaskModules = <LocalPeriodicTaskModulePlan>[];
  final startupConfigModules = <StartupConfigModulePlan>[];
  final csvConfigModules = <CsvConfigModulePlan>[];
  ConfigCsvSchema? csvConfigSchema;
  final localLogModules = <LocalLogModulePlan>[];
  List<ServiceLogCollectionPlan> logCollectors = const [];
  List<ServiceLogQueryPlan> logQueries = const [];
  final clickHouseViews = <ClickHouseViewModulePlan>[];
  Iterable<ServiceLogExportPlan> get logExports =>
      localLogModules.map((module) => module.logExport).nonNulls;
  final localMetricsModules = <LocalMetricsModulePlan>[];
  final redisCacheModules = <RedisCacheModulePlan>[];
  final postgresqlRepositoryModules = <PostgresqlRepositoryModulePlan>[];
  final mongoRepositoryModules = <MongoRepositoryModulePlan>[];
  final ingress = <ServiceIngressPlan>[];
  final messages = <ServiceMessagePlan>[];
  final domains = <String, BlueprintObject>{};
  final stateDomains = <ServiceStateDomain>[];
  Map<String, DataScope> stateScopes = const {};
  List<ScopeMigrationPlan> scopeMigrations = const [];
  final endpoints = <String, List<BlueprintObject>>{};
  final processes = <String, BlueprintObject>{};
  final processNodes = <String, String>{};
  final processByService = <String, String?>{};
  final calls = <ServiceCallLink>[];
  List<StatelessReplicaAssembly> statelessReplicas = const [];
  Map<String, NacosDirectDirectoryPlan> nacosDirectDirectories = const {};
  Map<String, NacosPublicationPlan> nacosPublications = const {};
  List<LeaseDirectoryPlan> leaseDirectories = const [];
  final nonLoopbackDirectAddresses = <String>{};
  Map<String, ServiceKafkaBroker> kafkaBrokers = const {};
  Map<String, ServiceMaterialReference> materials = const {};
  final modules = <String>{};
  final diagnostics = <Diagnostic>[];
  final unassignedOnlineCapabilities = <OnlineCapability>{};
  ServiceRequirementResolution requirementResolution =
      const ServiceRequirementResolution.empty();
  List<ServiceCapabilityContract> serviceContracts = const [];
  _AssemblyResolver(this.blueprint);

  ServiceAssemblyPlan snapshot() => ServiceAssemblyPlan._(
        List.unmodifiable(services),
        Map.unmodifiable(configurations),
        List.unmodifiable(localCacheModules),
        List.unmodifiable(localCacheAccesses),
        List.unmodifiable(localActorModules),
        List.unmodifiable(localPeriodicTaskModules),
        List.unmodifiable(startupConfigModules),
        List.unmodifiable(csvConfigModules),
        csvConfigSchema,
        List.unmodifiable(localLogModules),
        logCollectors,
        logQueries,
        List.unmodifiable(clickHouseViews),
        List.unmodifiable(localMetricsModules),
        List.unmodifiable(redisCacheModules),
        List.unmodifiable(postgresqlRepositoryModules),
        List.unmodifiable(mongoRepositoryModules),
        List.unmodifiable(ingress),
        List.unmodifiable(messages),
        Map.unmodifiable(domains),
        List.unmodifiable(stateDomains),
        stateScopes,
        scopeMigrations,
        Map.unmodifiable(endpoints),
        Map.unmodifiable(processes),
        Map.unmodifiable(processNodes),
        Map.unmodifiable(processByService),
        List.unmodifiable(calls),
        statelessReplicas,
        nacosDirectDirectories,
        nacosPublications,
        leaseDirectories,
        Set.unmodifiable(nonLoopbackDirectAddresses),
        kafkaBrokers,
        materials,
        Set.unmodifiable(modules),
        List.unmodifiable(diagnostics),
        Set.unmodifiable(unassignedOnlineCapabilities),
        requirementResolution,
        List.unmodifiable(serviceContracts),
      );

  void reject(
    String path,
    String message, {
    String code = 'SERVICE-ASSEMBLY-01',
    List<String> relatedIds = const [],
  }) =>
      diagnostics.add(Diagnostic(
          code: code,
          severity: DiagnosticSeverity.error,
          path: path,
          relatedIds: relatedIds,
          explanation: message,
          blocking: true));

  void _validateKafkaIdentity(String relation, String source, String target) {
    final from = kafkaBrokers[source];
    final to = kafkaBrokers[target];
    if (from == null || to == null || from.id != to.id ||
        from.expectedClusterId != null) return;
    if (from.bootstrap == to.bootstrap &&
        (from.bootstrap != null || from.environmentRef == to.environmentRef)) {
      return;
    }
    final broker = from.name;
    reject(
        'architecture.links.$relation',
        '关系 $relation 的两端通过不同 Kafka 入口连接 $broker。'
        '请配置同一地址，或在 Kafka 节点上登记两端实际连接的同一个集群 ID。',
        code: ServiceKafkaBroker.diagnosticCode,
        relatedIds: [relation, from.id, source, target]);
  }

  void resolve() {
    RuntimeBoundary? boundary;
    try {
      boundary = RuntimeBoundary.read(blueprint.extensions);
    } on FormatException catch (e) {
      reject('extensions.runtimeBoundary', e.message);
    }
    if (boundary == null) {
      _blockUnboundDesign();
      if (!blueprint.extensions.containsKey(RuntimeBoundary.extensionKey) &&
          ServiceAssemblyPlan.applies(blueprint)) {
        reject('extensions.runtimeBoundary', '模块装配需要明确的自定义服务运行边界。');
      }
      return;
    }
    final localCandidates =
        ServiceCallPlan.localOperationCandidates(blueprint.architecture);
    final kafkaCandidates =
        ServiceCallPlan.kafkaCandidates(blueprint.architecture);
    final kafkaCallCandidates = ServiceCallPlan.kafkaCandidates(
        blueprint.architecture, includeMessages: false);
    final kafkaReadRetryCandidates =
        ServiceCallPlan.kafkaReadRetryCandidates(blueprint.architecture);
    final nonKafkaTraceCandidates =
        ServiceCallPlan.nonKafkaTraceCandidates(blueprint.architecture);
    final nacosCandidates = NacosDirectDirectoryPlan.candidates(blueprint.architecture);
    for (final role in blueprint.architecture.roles) {
      try {
        final service = ServiceDesign.read(role,
            hasNacosModule: _frameworkModules.containsKey(
                (role.id, ModuleInstanceSpec.nacosDiscoveryDefinitionRef)));
        if (service == null) {
          reject('architecture.roles.${role.id}',
              '请说明“${role.name}”承担的职责和运行位置；已有设计不会被忽略。');
        } else {
          services.add(service);
          if (blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion &&
              service.features.isNotEmpty) {
            reject('architecture.roles.${service.id}.serviceFeatures',
                '旧参考业务仅支持原 v1 装配。请在 v2 服务扩展中自行实现业务。',
                relatedIds: [service.id]);
          }
          final configuration = const ServiceConfigurationResolver().resolve(
              blueprint, service,
              localOperationCandidates: localCandidates,
              kafkaCandidates: kafkaCandidates,
              kafkaCallCandidates: kafkaCallCandidates,
              kafkaReadRetryCandidates: kafkaReadRetryCandidates,
              nonKafkaTraceCandidates: nonKafkaTraceCandidates,
              nacosDirectCandidates: nacosCandidates);
          configurations[service.id] = configuration;
          diagnostics.addAll(configuration.diagnostics);
          _service(service, boundary);
        }
      } on FormatException catch (e) {
        final field = const {
          ServiceDesign.localCacheAttribute,
          ServiceDesign.discoveryAttribute,
          ServiceDesign.otlpTraceAttribute,
        }.contains(e.source)
            ? '.${e.source}'
            : '';
        reject('architecture.roles.${role.id}$field', e.message);
      }
    }
    _resolveResourceModules();
    localCacheAccesses.addAll(LocalCacheAccessPlan.resolve(
        blueprint, localCacheModules, diagnostics));
    final remoteFeatures =
        services.where((s) => s.remote).expand((s) => s.features).toSet();
    unassignedOnlineCapabilities
        .addAll(boundary.onlineCapabilities.difference(remoteFeatures));
    for (final capability in unassignedOnlineCapabilities) {
      reject('extensions.runtimeBoundary.onlineCapabilities',
          '${capability.label}尚未分配给一个远端服务。');
    }
    for (final feature
        in remoteFeatures.difference(boundary.onlineCapabilities)) {
      reject('extensions.runtimeBoundary.onlineCapabilities',
          '服务选择了${feature.label}，请在需求阶段确认这项在线功能。');
    }
    if (boundary.roomRequired || boundary.playersMutuallyVisible) {
      reject(
          'extensions.runtimeBoundary', '当前职责装配尚未接入房间和多人可见行为；需求保留，不能用无房间输出代替。');
    }
    if (boundary.networkRequired && !services.any((s) => s.remote)) {
      reject('extensions.runtimeBoundary.networkRequired',
          '联网需求尚无远端服务承担；不会把本地模块当作在线功能。');
    }
    final statePlan =
        ServiceStatePlan.resolve(blueprint.architecture, services);
    stateDomains.addAll(statePlan.domains);
    stateScopes = statePlan.scopesByDomain;
    if (stateDomains.isNotEmpty) {
      modules.addAll([
        'zero-ownership-rpc',
        'zero-ownership-postgresql',
        'zero-data-postgresql'
      ]);
    }
    diagnostics.addAll(statePlan.diagnostics);
    // 主要业务执行位置不等于业务实现完成度；用户Service承接规则，框架校验实际装配边界。
    serviceContracts = _serviceContracts(services, configurations);
    requirementResolution = ServiceRequirementResolution.resolve(
        graph: blueprint.requirements,
        declarations: serviceContracts,
        dataDomains: domains);
    diagnostics.addAll(requirementResolution.diagnostics);
    _unconsumed();
    final migrationPlan = resolveScopeMigrationPlans(
        blueprint, stateDomains, stateScopes, processByService);
    scopeMigrations = migrationPlan.plans;
    diagnostics.addAll(migrationPlan.diagnostics);
    _blockUnboundDesign();
    _ports(separateNodes: _validateDeployment(boundary));
    materials = ServiceMaterialReference.resolve(
        services, stateDomains, calls, endpoints, diagnostics,
        kafkaServices: kafkaBrokers.keys.toSet());
    if (services.isEmpty)
      reject('architecture.roles', '尚未选择需要运行的服务或本地模块；不会为离线需求强造远端服务。');
    _sources();
  }

  void _blockUnboundDesign() {
    final architecture = blueprint.architecture;
    final declared = {for (final port in architecture.ports) port.id};
    final bound = [
      for (final call in calls)
        if (call.portLink case final link?) link,
      ...localCacheAccesses.map((access) => access.link),
      ...redisCacheModules.map((cache) => cache.link),
      ...postgresqlRepositoryModules.map((repository) => repository.link),
      ...mongoRepositoryModules.map((repository) => repository.link),
      ...nacosPublications.values.map((publication) => publication.link),
      ...ingress.map((route) => route.link),
      ...messages.map((route) => route.link),
      for (final module in localMetricsModules)
        if (module.observation case final observation?) observation.link,
      ...logExports.map((export) => export.link),
      ...logQueries.map((route) => route.link),
      ...clickHouseViews.map((view) => view.link),
      for (final module in csvConfigModules)
        if (module.nacosSource case final source?) source.link,
      for (final collector in logCollectors) ...[
        collector.collection,
        if (collector.storage case final link?) link,
        if (collector.archive case final link?) link,
      ],
    ];
    final boundLinks = {for (final link in bound) link.object.id};
    final boundPorts = {
      for (final link in bound) ...[link.sourcePortRef, link.targetPortRef],
    };
    final requestModulePorts = {
      for (final call in calls) ...[
        if (call.sourceModuleRef != null) call.portLink!.sourcePortRef,
        if (call.targetModuleRef != null) call.portLink!.targetPortRef,
      ],
      for (final route in ingress)
        if (route.targetModuleRef != null) route.link.targetPortRef,
    };
    final messageModulePorts = {
      for (final route in messages) ...[
        if (route.sourceModuleRef != null) route.link.sourcePortRef,
        if (route.targetModuleRef != null) route.link.targetPortRef,
      ],
    };
    for (final port
        in architecture.ports.where((port) => !boundPorts.contains(port.id))) {
      reject('architecture.ports.${port.id}', '该设计端口尚无运行绑定。',
          code: 'ARCH-PORT-UNBOUND', relatedIds: [port.id, port.ownerRef]);
    }
    for (final module in architecture.moduleInstances) {
      if (module.isPlanningOnly) {
        reject('architecture.moduleInstances.${module.id}.providerRef',
            '规划模块“${module.name}”尚未绑定运行实现。',
            code: ServiceAssemblyPlan.planningModuleDiagnosticCode,
            relatedIds: [module.id, module.ownerRef]);
        if (module.configuration.isNotEmpty) {
          reject('architecture.moduleInstances.${module.id}.configuration',
              '规划模块没有可生效的启动参数。',
              code: ServiceAssemblyPlan.planningModuleDiagnosticCode,
              relatedIds: [module.id, module.ownerRef]);
        }
      }
      if (module.isRequestPortModule &&
          (module.configuration.isNotEmpty ||
              module.portRefs.isEmpty ||
              !module.portRefs.every(requestModulePorts.contains))) {
        reject('architecture.moduleInstances.${module.id}.portRefs',
            '请求端口模块的每个端口都需要明确接通运行请求，配置由关系声明。',
            code: 'ARCH-PORT-UNBOUND',
            relatedIds: [module.id, ...module.portRefs]);
      }
      if (module.isMessagePortModule &&
          (module.configuration.isNotEmpty ||
              module.portRefs.isEmpty ||
              !module.portRefs.every(messageModulePorts.contains))) {
        reject('architecture.moduleInstances.${module.id}.portRefs',
            '消息端口模块的每个端口都需要明确接通单向消息或发布订阅，配置由关系声明。',
            code: 'ARCH-PORT-UNBOUND',
            relatedIds: [module.id, ...module.portRefs]);
      }
      if (module.portRefs.any((id) => !declared.contains(id))) {
        reject('architecture.moduleInstances.${module.id}.portRefs',
            '模块端口清单引用了缺失的设计端口。',
            code: 'ARCH-PORT-UNBOUND', relatedIds: [module.id]);
      }
    }
    for (final link in architecture.links
        .where(ArchitecturePortLink.isDeclared)
        .where((link) => !boundLinks.contains(link.id))) {
      reject('architecture.links.${link.id}', '该端口关系尚无协议和运行装配贡献。',
          code: 'ARCH-PORT-UNBOUND', relatedIds: [link.id, ...link.refs]);
    }
  }

  void _resolveResourceModules() {
    if (blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion) {
      for (final service in services.where((service) => service.role.attributes
          .containsKey(ServiceDesign.localCacheAttribute))) {
        reject('architecture.roles.${service.id}.localCache',
            'schema 2.0.0 使用模块实例，请通过迁移转换旧缓存开关。');
      }
      for (final value in blueprint.configuration.where((value) =>
          LocalCacheModule.fields.containsKey(value.path) || RedisCacheModule.fields.containsKey(value.path) ||
          PostgresqlRepositoryModule.fields.containsKey(value.path) || MongoRepositoryModule.fields.containsKey(value.path) ||
          LocalActorModule.fields.containsKey(value.path) || LocalPeriodicTaskModule.fields.containsKey(value.path) ||
          LocalPeriodicTaskModule.quartzFields.containsKey(value.path) ||
          StartupConfigModule.fields.containsKey(value.path) || LocalMetricsModule.fields.containsKey(value.path) ||
          LocalLogModule.fields.containsKey(value.path) ||
          CsvConfigModule.reloadFields.containsKey(value.path))) {
        final used = value.scope == ScopeKind.role
            ? configurations[value.scopeRef]?.values.containsKey(value.path) ==
                true
            : configurations.values
                .any((config) => config.values.containsKey(value.path));
        if (!used) {
          final label = PostgresqlRepositoryModule.fields.containsKey(value.path) ? 'PostgreSQL '
              : MongoRepositoryModule.fields.containsKey(value.path) ? 'MongoDB '
              : LocalActorModule.fields.containsKey(value.path) ? 'Actor '
              : LocalPeriodicTaskModule.fields.containsKey(value.path) ? '周期维护任务'
              : LocalPeriodicTaskModule.quartzFields.containsKey(value.path) ? 'Quartz 调度'
              : StartupConfigModule.fields.containsKey(value.path) ? '启动文件'
              : LocalMetricsModule.fields.containsKey(value.path) ? '本地指标'
              : LocalLogModule.fields.containsKey(value.path) ? '本地日志'
              : CsvConfigModule.reloadFields.containsKey(value.path) ? 'CSV 配置' : '缓存';
          reject('configuration.${value.path}', '${label}配置没有模块消费者，请检查其作用域。');
        }
      }
    }
    final observations = ServiceMetricObservationPlan.resolve(
      blueprint, {for (final service in services) if (service.remote) service.id}, diagnostics,
    );
    final logExports = ServiceLogExportPlan.resolve(
      blueprint, {for (final service in services) if (service.remote) service.id}, diagnostics,
    );
    logCollectors = ServiceLogCollectionPlan.resolve(
      blueprint, {for (final service in services) if (service.remote) service.id}, diagnostics,
    );
    logQueries = ServiceLogQueryPlan.resolve(blueprint, logCollectors, diagnostics);
    final specs = [...blueprint.architecture.moduleInstances]
      ..sort((left, right) => left.id.compareTo(right.id));
    final frameworkOwners = <(String, String)>{};
    for (final spec in specs) {
      if (spec.isPlanningOnly || spec.isPortModule || spec.isLogCollector) continue;
      if (spec.isClickHouseView) {
        final view = ClickHouseViewModulePlan.resolve(
            blueprint, spec, configurations[spec.ownerRef], diagnostics);
        if (view != null) clickHouseViews.add(view);
        continue;
      }
      if (spec.isOtlpTrace || spec.isNacosDiscovery) {
        _validateFrameworkModule(spec, frameworkOwners);
        continue;
      }
      if (RedisCacheModule.matches(spec.definitionRef, spec.providerRef)) {
        final plan = RedisCacheModulePlan.resolve(blueprint, spec, configurations[spec.ownerRef], diagnostics);
        if (plan != null) redisCacheModules.add(plan);
        continue;
      }
      if (PostgresqlRepositoryModule.matches(spec.definitionRef, spec.providerRef)) {
        final plan = PostgresqlRepositoryModulePlan.resolve(blueprint, spec, configurations[spec.ownerRef], diagnostics);
        if (plan != null) postgresqlRepositoryModules.add(plan);
        continue;
      }
      if (MongoRepositoryModule.matches(spec.definitionRef, spec.providerRef)) {
        final plan = MongoRepositoryModulePlan.resolve(blueprint, spec, configurations[spec.ownerRef], diagnostics);
        if (plan != null) mongoRepositoryModules.add(plan);
        continue;
      }
      if (LocalActorModule.matches(spec.definitionRef, spec.providerRef)) {
        final plan = LocalActorModulePlan.resolve(blueprint, spec, configurations[spec.ownerRef], diagnostics);
        if (plan != null) localActorModules.add(plan);
        continue;
      }
      if (LocalPeriodicTaskModule.matches(spec.definitionRef, spec.providerRef) ||
          LocalPeriodicTaskModule.matchesQuartz(spec.definitionRef, spec.providerRef)) {
        final plan = LocalPeriodicTaskModulePlan.resolve(blueprint, spec, configurations[spec.ownerRef], diagnostics);
        if (plan != null) localPeriodicTaskModules.add(plan);
        continue;
      }
      if (StartupConfigModule.matches(spec.definitionRef, spec.providerRef)) {
        final plan = StartupConfigModulePlan.resolve(blueprint, spec, configurations[spec.ownerRef], diagnostics);
        if (plan != null) startupConfigModules.add(plan);
        continue;
      }
      if (CsvConfigModule.matches(spec.definitionRef, spec.providerRef)) {
        final plan = CsvConfigModulePlan.resolve(blueprint, spec, configurations[spec.ownerRef], diagnostics);
        if (plan != null) csvConfigModules.add(plan);
        continue;
      }
      if (LocalLogModule.matches(spec.definitionRef, spec.providerRef)) {
        final plan = LocalLogModulePlan.resolve(
          blueprint, spec, configurations[spec.ownerRef], diagnostics,
          logExport: logExports[spec.id],
        );
        if (plan != null) localLogModules.add(plan);
        continue;
      }
      if (LocalMetricsModule.matches(spec.definitionRef, spec.providerRef)) {
        final plan = LocalMetricsModulePlan.resolve(
          blueprint, spec, configurations[spec.ownerRef], diagnostics,
          observation: observations[spec.id],
        );
        if (plan != null) localMetricsModules.add(plan);
        continue;
      }
      final plan = LocalCacheModulePlan.resolve(
          blueprint, spec, configurations[spec.ownerRef], diagnostics);
      if (plan != null) localCacheModules.add(plan);
    }
    if (localCacheModules.isNotEmpty) modules.add(LocalCacheModule.moduleId);
    if (clickHouseViews.isNotEmpty) modules.add('zero-core');
    if (localActorModules.isNotEmpty) modules.addAll([LocalActorModule.moduleId, 'zero-runtime-bootstrap']);
    if (localPeriodicTaskModules.isNotEmpty) modules.add(LocalPeriodicTaskModule.moduleId);
    if (startupConfigModules.isNotEmpty) modules.add(StartupConfigModule.moduleId);
    if (csvConfigModules.isNotEmpty) {
      try {
        csvConfigSchema = ConfigCsvSchema.fromObjects(blueprint.architecture.configSets);
      } on ProjectGenerationException catch (failure) {
        reject('architecture.configSets', failure.message);
      }
      modules.addAll([CsvConfigModule.moduleId, 'zero-runtime-bootstrap']);
    }
    if (localLogModules.isNotEmpty) modules.add(LocalLogModule.moduleId);
    if (logExports.isNotEmpty || logCollectors.isNotEmpty) modules.add('zero-runtime-bootstrap');
    if (localMetricsModules.isNotEmpty) modules.add(LocalMetricsModule.moduleId);
    if (redisCacheModules.isNotEmpty) modules.addAll([RedisCacheModule.moduleId, 'zero-runtime-bootstrap']);
    if (postgresqlRepositoryModules.isNotEmpty) {
      modules.addAll([PostgresqlRepositoryModule.moduleId, 'zero-runtime-bootstrap']);
    }
    if (mongoRepositoryModules.isNotEmpty) {
      modules.addAll([MongoRepositoryModule.moduleId, 'zero-runtime-bootstrap']);
    }
    final repositoriesByTarget = <(String, String, String), String>{};
    for (final repository in postgresqlRepositoryModules) {
      final target = repository.target;
      final key = (target.endpoint, target.database, target.table);
      final previous = repositoriesByTarget[key];
      if (previous != null) {
        reject('architecture.moduleInstances.${repository.spec.id}.portRefs',
            '同一 PostgreSQL 表只允许一个 Repository 模块拥有。',
            code: PostgresqlRepositoryModulePlan.diagnosticCode,
            relatedIds: [previous, repository.spec.id, repository.backend.id]);
      } else {
        repositoriesByTarget[key] = repository.spec.id;
      }
    }
    final mongoOwners = <(String, String), String>{};
    for (final repository in mongoRepositoryModules) {
      final target = repository.target;
      final previous = mongoOwners.putIfAbsent((target.endpoint, target.database), () => repository.spec.id);
      if (previous != repository.spec.id) {
        reject('architecture.moduleInstances.${repository.spec.id}.portRefs',
            '同一 MongoDB 数据库只允许一个 Repository 模块拥有。',
            code: MongoRepositoryModulePlan.diagnosticCode,
            relatedIds: [previous, repository.spec.id, repository.backend.id]);
      }
    }
  }

  /// 返回监听是否可以按已确认的部署节点分开校验。
  bool _validateDeployment(RuntimeBoundary boundary) {
    if (!services.any((service) => service.remote)) return false;
    if (boundary.deployment == ServerDeployment.none) {
      reject('extensions.runtimeBoundary.deployment', '远端服务需要明确的进程部署边界。');
      return false;
    }
    final nodes = processNodes.values.toSet();
    if (boundary.deployment != ServerDeployment.multipleNodes) {
      if (nodes.length > 1) {
        reject('extensions.runtimeBoundary.deployment',
            '当前运行边界只使用一台机器。请统一进程的部署节点，或选择“多台机器”。',
            code: ServiceAssemblyPlan.processNodeDiagnosticCode,
            relatedIds: processNodes.keys.toList());
      }
      return false;
    }
    final hasPlacement = processes.values.any(
        (process) => process.attributes.containsKey(serviceProcessNodeField));
    final allPlaced = hasPlacement && processNodes.length == processes.length;
    if (hasPlacement && !allPlaced) {
      for (final process in processes.values.where((process) =>
          !process.attributes.containsKey(serviceProcessNodeField))) {
        reject(
            'architecture.deployments.${process.id}.$serviceProcessNodeField',
            '请为“${process.name}”选择部署节点，完成后按各节点检查监听端口。',
            code: ServiceAssemblyPlan.processNodeDiagnosticCode,
            relatedIds: [process.id]);
      }
    }
    if (allPlaced && nodes.length < 2) {
      reject('extensions.runtimeBoundary.deployment',
          '“多台机器”需要至少两个不同的部署节点，请核对进程归属或调整运行边界。',
          code: ServiceAssemblyPlan.processNodeDiagnosticCode,
          relatedIds: processNodes.keys.toList());
    } else if ((!hasPlacement || allPlaced) &&
        (processes.length < 2 ||
            !calls.any((call) =>
                call.direct?.crossNode == true && !_onSameNode(call)))) {
      reject('extensions.runtimeBoundary.deployment',
          '多节点装配需要至少两个进程和一条跨节点 TLS 直连，明确监听地址和调用目标。');
    }
    if (stateDomains.isNotEmpty) {
      reject(
          'extensions.runtimeBoundary.deployment', '多节点静态直连暂未装配持久状态域的跨节点路由。');
    }
    for (final call in calls
        .where((call) => call.transport != ServiceCallTransport.inProcess)) {
      final route = call.direct;
      if (route != null) {
        if (_onSameNode(call)) continue;
        nonLoopbackDirectAddresses
            .addAll(route.addressProperties(call.target).keys);
        if (route.crossNode) continue;
      }
      reject(
          'architecture.links.${call.id}',
          route == null
              ? '多台机器的运行装配使用同进程调用或 HTTP/gRPC 直连，请调整传输方式。'
              : '跨节点或归属未确认的调用需要 HTTPS 或 gRPC TLS，并配置非回环的监听地址及调用目标。',
          code: ServiceCallLink.diagnosticCode,
          relatedIds: [call.id]);
    }
    return allPlaced && nodes.length > 1;
  }

  String? _nodeFor(String serviceId) =>
      processNodes[processByService[serviceId]];

  bool _onSameNode(ServiceCallLink call) {
    final source = _nodeFor(call.source);
    return source != null && source == _nodeFor(call.target);
  }

  void _sources() {
    if (blueprint.bindings.isEmpty && blueprint.artifacts.isEmpty) return;
    final expected = snapshot().bindings;
    if (blueprint.bindings.length != expected.length ||
        expected.any((binding) =>
            blueprint.bindings
                .where((b) => configCsvSame(b.toJson(), binding.toJson()))
                .length !=
            1)) {
      reject('bindings', '职责已变化或实现绑定不匹配，请显式重新审查来源，不自动替换绑定。');
    }
    if (blueprint.artifacts.length != 1) {
      reject('artifacts', '职责装配需要唯一已审查的仓库源码来源。');
      return;
    }
    final a = blueprint.artifacts.single;
    if (a.id != 'repository.working-tree' ||
        a.kind != SourceKind.local ||
        a.relativeRoot != 'vendor' ||
        a.repositoryId != null ||
        a.url != null ||
        a.ref != null ||
        a.credentialRef != null ||
        a.license != 'MIT' ||
        a.version.isEmpty ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(a.digest) ||
        !configCsvSame(
            a.metadata, {'manifest': 'reports/repository-source.json'})) {
      reject('artifacts', '仓库来源字段无效；必须由实际快照装配，不接收隐式外部依赖。');
    }
  }

  void _validateFrameworkModule(
      ModuleInstanceSpec spec, Set<(String, String)> owners) {
    final role = services.where((service) => service.id == spec.ownerRef)
        .singleOrNull;
    final legacy = spec.isOtlpTrace
        ? ServiceDesign.otlpTraceAttribute
        : ServiceDesign.discoveryAttribute;
    final graph = blueprint.architecture;
    final occupied = [
      blueprint.project.id,
      ...graph.allObjects.map((item) => item.id),
      ...graph.ports.map((item) => item.id),
      ...graph.moduleInstances.map((item) => item.id),
      ...blueprint.requirements.nodes.map((item) => item.id),
      ...blueprint.requirements.acceptanceCases.map((item) => item.id),
    ];
    if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion ||
        occupied.where((id) => id == spec.id).length != 1 ||
        occupied.where((id) => id == spec.ownerRef).length != 1 ||
        role == null ||
        role.role.attributes.containsKey(legacy) ||
        !owners.add((spec.ownerRef, spec.definitionRef)) ||
        (spec.isOtlpTrace && spec.portRefs.isNotEmpty) ||
        spec.configuration.isNotEmpty ||
        (spec.isOtlpTrace && graph.ports.any((port) => port.ownerRef == spec.id))) {
      final name = spec.isOtlpTrace ? '本机 OTLP 出口' : 'Nacos 发现';
      reject('architecture.moduleInstances.${spec.id}',
          '$name 需要唯一职责、单个实例和职责级参数。请先解决旧开关、重复实例或额外端口和参数。',
          relatedIds: [spec.id, spec.ownerRef]);
    }
  }

  void _service(ServiceDesign service, RuntimeBoundary boundary) {
    final path = 'architecture.roles.${service.id}';
    _fields(path, service.role.attributes, {
      'runtimeLocation',
      'serviceFeatures',
      'stateOwnerFor',
      ServiceDesign.localCacheAttribute,
      ServiceDesign.discoveryAttribute,
      ServiceDesign.otlpTraceAttribute,
      ServiceMaterialReference.attribute,
    });
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,95}$').hasMatch(service.id)) {
      reject(path, '服务稳定标识需要1–96位ASCII字母、数字、点、横线或下划线，首位为字母或数字。');
    }
    // 服务本身提供真实业务扩展入口；附加样例能力不是创建服务器的先决条件。
    if (service.features.isEmpty) modules.add('zero-core');
    if (service.localCache) modules.add('zero-cache');
    if (service.nacosDiscovery) modules.add('zero-discovery-nacos');
    for (final feature in service.features) {
      final contribution = onlineCapabilityContribution(feature);
      modules.addAll(contribution.requiredModules);
      if (contribution.runtimeGap != null) {
        reject('$path.serviceFeatures',
            '${feature.label}属于本轮必做功能，${contribution.runtimeGap}不能生成未接通的入口。');
      }
    }
    if (service.remote &&
        (!boundary.networkRequired ||
            boundary.deployment == ServerDeployment.none)) {
      reject(path, '远端服务需要明确的联网和部署需求，不能从本地玩法自动推导。');
    }
    if (service.remote) {
      modules.addAll(['zero-net', 'zero-runtime-bootstrap']);
      final processes = blueprint.architecture.deployments
          .where(isSimpleServiceProcess)
          .where((d) => deploymentReferencesRole(d, service.id))
          .toList();
      if (processes.length != 1) reject(path, '请将“${service.name}”放入唯一服务进程。');
    }
    final selectedEndpoints = blueprint.architecture.endpoints
        .where((e) => e.attributes['ownerRef'] == service.id)
        .toList();
    endpoints[service.id] = List.unmodifiable(selectedEndpoints);
    if (service.nacosDiscovery) {
      final discoverable = selectedEndpoints.where((endpoint) =>
          const {'tcp', 'websocket'}.contains(endpoint.attributes['transport']));
      if (!service.remote || discoverable.isEmpty) {
        final module = _frameworkModules[
            (service.id, ModuleInstanceSpec.nacosDiscoveryDefinitionRef)];
        reject(module == null
                ? '$path.${ServiceDesign.discoveryAttribute}'
                : 'architecture.moduleInstances.${module.id}',
            'Nacos 发现需要服务器的真实 TCP 或 WebSocket 入口。',
            relatedIds: module == null ? [] : [module.id, service.id]);
      }
      for (final endpoint in discoverable) {
        final bind = endpoint.attributes['bind'];
        final address = bind is Map ? bind['address'] : null;
        if (address is String &&
            !ServiceEndpointSecurity.discoverableAddress(address)) {
          reject('architecture.endpoints.${endpoint.id}.bind.address',
              '发布到 Nacos 的入口需要具体 IP，不能使用通配地址或主机名。');
        }
      }
    }
    if (!service.remote && selectedEndpoints.isNotEmpty)
      reject(path, '本地模块不创建网络监听，请移除其入口或调整运行位置。');
    if (service.features.contains(OnlineCapability.userData)) {
      final owned = blueprint.architecture.dataDomains
          .where((d) =>
              d.attributes['ownerRef'] == service.id &&
              d.attributes['serviceFeature'] == 'userData')
          .toList();
      if (owned.isEmpty) {
        reject(path, '“${service.name}”已选择用户数据，请添加一个私有数据域。可以使用默认内存数据域。',
            code: ServiceAssemblyPlan.missingUserDataDomainDiagnosticCode,
            relatedIds: [service.id]);
      } else if (owned.length > 1) {
        reject('architecture.dataDomains',
            '“${service.name}”有多个私有用户数据域，请在数据域详情核对并保留唯一负责的数据域。',
            relatedIds: owned.map((domain) => domain.id).toList());
      } else {
        domains[service.id] = owned.single;
        final attrs = owned.single.attributes;
        _fields('architecture.dataDomains.${owned.single.id}', attrs, {
          'ownerRef',
          'regionScope',
          'serviceFeature',
          'store',
          'provider',
          'implementationRef',
          'generationMode',
          'componentRef'
        });
        if (attrs['implementationRef'] != 'zero-data-json' ||
            attrs['generationMode'] != 'runtime' ||
            attrs['provider'] != 'bounded-memory' ||
            attrs['regionScope'] != 'process') {
          reject('architecture.dataDomains.${owned.single.id}',
              '该职责的外部数据 provider 尚待接线；不会自动切换到内存。');
        }
        final stores = blueprint.architecture.components
            .where((c) => c.id == attrs['componentRef']);
        if (stores.length != 1 ||
            stores.single.attributes['runtime'] != 'inProcess' ||
            stores.single.attributes['provider'] != 'bounded-memory' ||
            stores.single.attributes['ownerRef'] != service.id ||
            stores.single.attributes['health'] != 'constructed') {
          reject('architecture.dataDomains.${owned.single.id}.componentRef',
              '内存数据必须绑定该服务拥有的进程内 provider，不能忽略外部来源或生命周期声明。');
        } else {
          _fields(
              'architecture.components.${stores.single.id}',
              stores.single.attributes,
              {'runtime', 'health', 'provider', 'ownerRef'});
        }
      }
    }
  }

  void _ports({required bool separateNodes}) {
    final listeners = _FixedTcpListeners();
    final datagrams = _FixedTcpListeners(udp: true);
    for (final entry in endpoints.entries) {
      final transports = <String>{};
      for (final endpoint in entry.value) {
        final attrs = endpoint.attributes;
        _fields('architecture.endpoints.${endpoint.id}', attrs,
            {'ownerRef', 'transport', 'bind', 'security'});
        final bind = attrs['bind'];
        final transport = attrs['transport'];
        if (!{'tcp', 'websocket', 'kcp', 'http'}.contains(transport) ||
            !transports.add('$transport') ||
            bind is! Map ||
            bind['transport'] != transport ||
            bind['address'] is! String ||
            bind['port'] is! int ||
            bind['port'] < 0 ||
            bind['port'] > 65535) {
          reject('architecture.endpoints.${endpoint.id}',
              '入口需要不重复的 TCP/WebSocket/KCP/HTTP、明确地址和 0–65535 端口，0 表示系统分配临时端口。');
          continue;
        }
        final address = bind['address'] as String;
        try {
          final security = ServiceEndpointSecurity.read(endpoint);
          if (transport == 'kcp') {
            final dataPort = bind.containsKey('dataPort') ? bind['dataPort'] : 0;
            if (security != ServiceEndpointSecurity.tls ||
                !ServiceEndpointSecurity.discoverableAddress(address) ||
                dataPort is! int || dataPort < 0 || dataPort > 65535) {
              reject('architecture.endpoints.${endpoint.id}',
                  'KCP 需要 TLS 控制连接、可发布的具体监听 IP 和 0–65535 的 UDP 数据端口。');
              continue;
            }
            final connections = configurations[entry.key]?.values['runtime.network.maxConnections']?.value;
            if (connections is int && connections > 65536) {
              reject('architecture.endpoints.${endpoint.id}',
                  'KCP 的实际会话容量上限为 65536，请调低职责的网络连接上限。');
              continue;
            }
            if (!ingress.any((route) => route.endpoint.id == endpoint.id)) {
              reject('architecture.endpoints.${endpoint.id}',
                  'KCP 需要至少一条已绑定的类型化客户端入口关系。');
              continue;
            }
            datagrams.reserve(dataPort, address, (entry.key, 'kcp'), endpoint.id,
                node: separateNodes ? _nodeFor(entry.key) : null);
            modules.add('zero-net-kcp');
          } else if (bind.containsKey('dataPort')) {
            reject('architecture.endpoints.${endpoint.id}',
                'UDP 数据端口仅用于 KCP。');
            continue;
          }
          if (transport == 'http' && !ingress.any((route) => route.endpoint.id == endpoint.id)) {
            reject('architecture.endpoints.${endpoint.id}',
                'HTTP 监听需要至少一条已绑定的类型化客户端入口关系。');
            continue;
          }
          if (!security.acceptsAddress(address)) {
            reject(
                'architecture.endpoints.${endpoint.id}',
                security == ServiceEndpointSecurity.plaintext
                    ? '明文入口只允许本机回环地址；跨机器接入请选择TLS加密。'
                    : 'TLS监听地址需要明确的IPv4、IPv6或localhost，不使用URL、域名或区域标识。');
            continue;
          }
        } on FormatException catch (error) {
          reject('architecture.endpoints.${endpoint.id}', error.message);
          continue;
        }
        listeners.reserve(bind['port'] as int, address,
            (entry.key, transport as String), endpoint.id,
            node: separateNodes ? _nodeFor(entry.key) : null);
      }
    }
    final webIngress = ingress.any((route) => route.transport == 'http');
    for (final call in calls) {
      final route = call.direct;
      if (route == null) continue;
      listeners.reserve(route.port, route.listenAddress,
          (call.target, ServiceAssemblyPlan._directListenerKind(call.transport, webIngress)), call.id,
          node: separateNodes ? _nodeFor(call.target) : null, direct: true);
    }
    for (final module in localMetricsModules) {
      if (module.observation case final route?) {
        listeners.reserve(route.port, ServiceMetricObservationPlan.address,
            (route.service, 'metrics:${route.module}'), route.link.object.id,
            node: separateNodes ? _nodeFor(route.service) : null, direct: true);
      }
    }
    diagnostics.addAll(listeners.conflicts());
    diagnostics.addAll(datagrams.conflicts());
  }

  void _unconsumed() {
    final architecture = blueprint.architecture;
    nacosPublications = NacosPublicationPlan.resolve(architecture, diagnostics);
    ingress
        .addAll(ServiceIngressPlan.resolve(blueprint, endpoints, diagnostics));
    final consumed = <String>{
      ...services.map((s) => s.id),
      ...domains.values.map((d) => d.id),
      ...stateDomains.map((d) => d.id),
      ...stateScopes.values.map((scope) => scope.id),
      ...?csvConfigSchema?.tables.map((table) => table.id),
      ...redisCacheModules.map((cache) => cache.backend.id),
      ...postgresqlRepositoryModules.map((repository) => repository.backend.id),
      ...mongoRepositoryModules.map((repository) => repository.backend.id),
      ...nacosPublications.values.map((publication) => publication.nodeRef),
      ...logExports.map((export) => export.broker.id),
      ...logQueries.map((route) => route.client),
      ...clickHouseViews.map((view) => view.backend.id),
      for (final module in csvConfigModules)
        if (module.nacosSource case final source?) source.backend.id,
      for (final collector in logCollectors) ...[
        collector.broker.id,
        if (collector.clickhouse case final node?) node.id,
        if (collector.hadoop case final node?) node.id,
      ],
      for (final module in localMetricsModules)
        if (module.observation case final observation?) observation.observer,
      ...endpoints.values.expand((list) => list).map((e) => e.id)
    };
    for (final route in ingress) {
      consumed.addAll([route.client, route.contract.id]);
    }
    final stores = {
      ...domains.values.map((d) => d.attributes['componentRef']),
      ...stateDomains.map((d) => d.component),
    };
    consumed.addAll(architecture.components
        .where((c) => stores.contains(c.id))
        .map((c) => c.id));
    final remote = services.where((s) => s.remote).map((s) => s.id).toSet();
    final selectedProcesses = architecture.deployments
        .where(isSimpleServiceProcess)
        .where((d) =>
            d.refs.any(remote.contains) ||
            (d.attributes['roleRefs'] is List &&
                (d.attributes['roleRefs'] as List).any(remote.contains)))
        .toList();
    for (final process in selectedProcesses) {
      final refs = process.attributes['roleRefs'];
      if (refs is! List ||
          refs.any((id) => id is! String || !remote.contains(id)) ||
          refs.toSet().length != refs.length) {
        reject('architecture.deployments.${process.id}',
            '进程只能放置不重复的已选远端服务；失效引用须先修正。');
        continue;
      }
      if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,95}$').hasMatch(process.id)) {
        reject('architecture.deployments.${process.id}',
            '进程稳定标识需要1–96位ASCII字母、数字、点、横线或下划线，首位为字母或数字。');
      }
      if (process.refs.isNotEmpty &&
          (process.refs.length != refs.length ||
              !process.refs.toSet().containsAll(refs))) {
        reject('architecture.deployments.${process.id}',
            '进程的服务引用与职责列表不一致，请明确修正，不能猜测运行归属。');
      }
      processes[process.id] = process;
    }
    if (selectedProcesses.length > 1 &&
        RuntimeBoundary.read(blueprint.extensions)?.deployment ==
            ServerDeployment.singleProcess)
      reject('architecture.deployments', '同一进程装配不能把多个部署默默合并，请明确进程边界。');
    consumed.addAll(selectedProcesses.map((p) => p.id));
    if (blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion) {
      consumed.addAll(
        architecture.environments
            .where((item) => ServiceProcessEnvironment.target(architecture, item.id) != null)
            .map((item) => item.id),
      );
    }
    _resolveProcessPlacement();
    messages.addAll(ServiceMessagePlan.resolve(
        blueprint, services, processByService, diagnostics));
    consumed.addAll(messages.map((route) => route.contract.id));
    final callPlan = ServiceCallPlan.resolve(
        architecture, services, processes, processByService);
    calls.addAll(callPlan.calls);
    for (final call in calls.where((call) => call.discoverTarget)) {
      final source = nacosPublications[call.source]?.target;
      final target = nacosPublications[call.target]?.target;
      if (source?.group != target?.group || source != null && target != null &&
          (source.serverAddr != target.serverAddr || source.namespace != target.namespace || source.tls != target.tls)) {
        reject('architecture.links.${call.id}',
            '通过 Nacos 发现目标的调用需要两端选择相同的地址、命名空间、服务分组和传输方式。',
            code: 'SERVICE-NACOS-PUBLICATION-01',
            relatedIds: [call.id, call.source, call.target]);
      }
    }
    nacosDirectDirectories = NacosDirectDirectoryPlan.resolve(
        architecture, calls, services, diagnostics);
    if (nacosDirectDirectories.isNotEmpty) {
      modules.add('zero-discovery-nacos');
      consumed.addAll(nacosDirectDirectories.values.map((directory) => directory.id));
    }
    statelessReplicas = StatelessReplicaAssembly.resolve(
        blueprint, processes, processByService, services, endpoints, calls,
        messages, configurations, diagnostics);
    leaseDirectories = LeaseDirectoryPlan.resolve(
        architecture, calls, services, processByService,
        nacosDirectDirectories.keys.toSet(), statelessReplicas, diagnostics);
    if (leaseDirectories.isNotEmpty) {
      modules.add('zero-discovery');
      consumed.addAll(leaseDirectories.map((directory) => directory.id));
    }
    consumed.addAll(statelessReplicas.map((item) => item.group.id));
    final localCalls = _localCallServices(services, calls, messages);
    if (localCalls.isNotEmpty) modules.add('zero-runtime-bootstrap');
    final brokers = {...callPlan.brokersByService};
    for (final route in messages) {
      final broker = route.broker;
      if (broker == null) continue;
      for (final service in [route.source, route.target]) {
        final previous = brokers.putIfAbsent(service.id, () => broker);
        if (previous.id != broker.id) {
          reject('architecture.links.${route.id}.messageBinding',
              '“${service.name}”的 Kafka 关系需要共用同一个外部节点与部署材料。',
              code: 'ARCH-MESSAGE-01', relatedIds: [route.id, service.id]);
        }
      }
    }
    kafkaBrokers = Map.unmodifiable({
      for (final entry in brokers.entries)
        entry.key: entry.value.forEnvironment(
          switch (processes[processByService[entry.key]]) {
            final process? => ServiceProcessEnvironment.forProcess(architecture, process)?.id,
            null => null,
          },
        ),
    });
    for (final call in calls.where((call) => call.brokerRef != null)) {
      _validateKafkaIdentity(call.id, call.source, call.target);
    }
    for (final route in messages.where((route) => route.broker != null)) {
      _validateKafkaIdentity(route.id, route.source.id, route.target.id);
    }
    consumed.addAll(kafkaBrokers.values.map((broker) => broker.id));
    if (messages.any((route) => route.broker != null) ||
        calls.any((call) => call.transport == ServiceCallTransport.kafka)) {
      modules.add('zero-rpc-kafka');
    }
    final traceParticipants = {
      for (final call in calls) ...[call.source, call.target],
      for (final route in messages) ...[route.source.id, route.target.id],
    };
    if (traceParticipants.any((id) => configurations[id]?.callTracing == true)) {
      modules.add('zero-log');
    }
    if (calls.any((call) => call.direct != null)) modules.add('zero-rpc');
    diagnostics.addAll(callPlan.diagnostics);
    consumed.addAll([
      ...calls.map((call) => call.id),
      for (final call in calls)
        if (call.operationContract case final contract?) contract.id,
      ...architecture.links
          .where(ServiceDirectRoute.isDeclared)
          .map((link) => link.id),
    ]);
    for (final service in services) {
      final effective = configurations[service.id]!;
      if (!effective.hasOtlpTrace) continue;
      if (!traceParticipants.contains(service.id) || !effective.callTracing) {
        final module = _frameworkModules[
            (service.id, ModuleInstanceSpec.otlpTraceDefinitionRef)];
        reject(
            module == null
                ? 'architecture.roles.${service.id}.${ServiceDesign.otlpTraceAttribute}'
                : 'architecture.moduleInstances.${module.id}',
            '本机 OTLP 出口要求该服务参与已装配的通信关系，并开启调用链诊断。',
            relatedIds: module == null ? [] : [module.id, service.id]);
      } else {
        modules.add('zero-log-otlp-http');
      }
    }
    for (final service in services.where((s) => s.remote)) {
      if (endpoints[service.id]!.isEmpty &&
          !calls.any((call) => call.target == service.id) &&
          !logCollectors.any((collector) => collector.module.ownerRef == service.id) &&
          !messages.any((route) => route.broker != null && route.target.id == service.id)) {
        reject('architecture.roles.${service.id}',
            '“${service.name}”需要一个外部业务入口或明确调用它的服务；仅内部使用的服务可以不监听TCP/WebSocket。');
      }
    }
    if (blueprint.extensions.containsKey(ReferenceMappingProvenance.extensionKey)) {
      try {
        final reference = ReferenceMappingProvenance.fromJson(
            blueprint.extensions[ReferenceMappingProvenance.extensionKey]);
        for (final entry in reference.externalArrows.entries) {
          final endpoints = entry.value.endpointRefs;
          if (endpoints.every((id) => isExternalReferenceClient(architecture, id))) {
            consumed.addAll(endpoints);
          } else {
            reject('extensions.${ReferenceMappingProvenance.extensionKey}.externalArrows.${entry.key}',
                '外部关系引用的客户端已失效，请修正参考图登记。',
                relatedIds: endpoints);
          }
        }
      } on FormatException catch (failure) {
        reject('extensions.${ReferenceMappingProvenance.extensionKey}', failure.message);
      }
    }
    for (final object in architecture.allObjects) {
      if (consumed.contains(object.id) ||
          (object.kind == 'link' && ArchitecturePortLink.isDeclared(object))) {
        continue;
      }
      final type = ArchitectureInterface.read(object);
      final path = 'architecture.${object.kind}.${object.id}';
      if (type != null) {
        reject(path, type.pendingMessage(object),
            code: ArchitectureInterface.diagnosticCode,
            relatedIds: [object.id]);
      } else {
        reject(path, '“${object.name}”尚未纳入本次职责装配；请审查其用途，不能静默丢弃。');
      }
    }
    for (final field in <String, bool>{
      'selections': blueprint.selections.isNotEmpty,
      'contracts': blueprint.contracts.isNotEmpty,
      'repositories': blueprint.repositories.isNotEmpty,
      'openQuestions': blueprint.openQuestions.isNotEmpty,
    }.entries) {
      if (field.value)
        reject(field.key, '现有选项、显式契约、外部来源或问题仍需接入职责装配，不能被新运行边界覆盖。');
    }
    for (final value in blueprint.configuration
        .where((c) => !c.path.startsWith('runtime.'))) {
      reject('configuration.${value.path}', '该参数尚无本次装配的读取方，保留输入等待接线。');
    }
    _requireNetworkConfigurationConsumer();
    for (final value in blueprint.configuration
        .where((c) => c.path.startsWith(serviceTraceParameterPrefix))) {
      final consumed = traceParticipants.any((id) =>
          (value.scope != ScopeKind.role || value.scopeRef == id) &&
          configurations[id]?.values.containsKey(value.path) == true);
      if (!consumed) {
        reject('configuration.${value.path}', '调用链追踪需要配置作用域内存在已装配的通信关系。');
      }
    }
    for (final value in blueprint.configuration
        .where((c) => c.path.startsWith(serviceLocalCallParameterPrefix))) {
      if (value.scope == ScopeKind.role
          ? !localCalls.contains(value.scopeRef)
          : localCalls.isEmpty) {
        reject('configuration.${value.path}', '本地调用参数需要作用域内有实际装配的同进程自定义调用。');
      }
    }
    try {
      ServiceStateDomain.readAllocationCursor(blueprint.extensions);
    } on FormatException catch (failure) {
      reject('extensions.${ServiceStateDomain.allocationExtension}',
          failure.message);
    }
    try {
      ServiceEditingIds.read(blueprint.extensions);
    } on FormatException catch (failure) {
      reject('extensions.${ServiceEditingIds.extensionKey}', failure.message);
    }
    try {
      GenerationDefaultScheme.read(blueprint);
    } on FormatException catch (failure) {
      diagnostics.add(GenerationDefaultScheme.diagnostic(failure));
    }
    for (final key in blueprint.extensions.keys.where((k) =>
        k != RuntimeBoundary.extensionKey &&
        k != ServiceStateDomain.allocationExtension &&
        k != GenerationDefaultScheme.extensionKey &&
        k != ServiceContainerSettings.extensionKey &&
        k != ServiceEditingIds.extensionKey &&
        k != ScopeMigrationSpec.extensionKey &&
        k != ReferenceMappingProvenance.extensionKey)) {
      reject('extensions.$key', '扩展字段尚未纳入本次运行装配，不能声称已经生效。');
    }
  }

  void _resolveProcessPlacement() {
    for (final process in processes.values) {
      if (process.attributes.containsKey(serviceProcessEnvironmentField) &&
          (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion ||
              ServiceProcessEnvironment.forProcess(blueprint.architecture, process) == null)) {
        reject(
          'architecture.deployments.${process.id}.$serviceProcessEnvironmentField',
          '运行环境引用需要 schema 2.0.0 及唯一、已接通的环境对象。',
          code: 'SERVICE-CONFIG-01',
          relatedIds: [process.id],
        );
      }
      try {
        final node = serviceProcessNodeId(process);
        if (node != null) processNodes[process.id] = node;
      } on FormatException catch (failure) {
        reject(
            'architecture.deployments.${process.id}.$serviceProcessNodeField',
            failure.message,
            code: ServiceAssemblyPlan.processNodeDiagnosticCode,
            relatedIds: [process.id]);
      }
      for (final id
          in (process.attributes['roleRefs'] as List).cast<String>()) {
        processByService.update(id, (_) => null, ifAbsent: () => process.id);
      }
    }
  }

  void _requireNetworkConfigurationConsumer() {
    if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion ||
        blueprint.configuration.isEmpty) {
      return;
    }
    final networkPaths = {
      for (final parameter in serviceRuntimeParameters)
        if (parameter.appliesTo == 'network') parameter.path,
    };
    late final connectionReceivers = {
      for (final entry in endpoints.entries)
        if (entry.value.isNotEmpty) entry.key,
      for (final call in calls)
        if (call.direct != null) call.target,
    };
    for (final value in blueprint.configuration) {
      if (!networkPaths.contains(value.path)) continue;
      final scopedConnectionLimit =
          value.path == ServiceProcessNetworkBudget.maxConnections &&
          (value.scope == ScopeKind.deployment || value.scope == ScopeKind.environment);
      final scopes = switch (value.scope) {
        ScopeKind.project
            when value.scopeRef == null || value.scopeRef == blueprint.project.id =>
          configurations.entries,
        ScopeKind.role when configurations.containsKey(value.scopeRef) =>
          [MapEntry(value.scopeRef!, configurations[value.scopeRef]!)],
        ScopeKind.deployment when ServiceProcessNetworkBudget.isDeclaration(value) =>
          configurations.entries.where((entry) =>
              processes.containsKey(value.scopeRef) &&
              processByService[entry.key] == value.scopeRef),
        ScopeKind.environment when ServiceProcessNetworkBudget.isEnvironmentDeclaration(value) =>
          configurations.entries.where((entry) =>
              value.scopeRef != null &&
              ServiceProcessNetworkBudget.environmentFor(blueprint.architecture, entry.key) ==
                  value.scopeRef),
        _ => null,
      };
      if (scopes == null ||
          scopes.any((entry) =>
              (!scopedConnectionLimit || connectionReceivers.contains(entry.key)) &&
              entry.value.values.containsKey(value.path))) {
        continue;
      }
      reject(
        'configuration.${value.path}',
        switch (value.scope) {
          ScopeKind.deployment || ScopeKind.environment when scopedConnectionLimit =>
            '连接准入上限需要作用域内有实际接收监听。请选择有监听的进程或环境，或清除该值。',
          ScopeKind.deployment =>
            '进程预算需要指向唯一、明确且有网络职责的运行进程。请修正作用域或清除该值。',
          ScopeKind.environment =>
            '环境预算需要作用于至少一个明确部署在此环境的网络职责。请修正环境归属或清除该值。',
          _ => '该作用域没有启用网络运行的职责。请移除参数或改到有网络职责的作用域。',
        },
        code: 'SERVICE-CONFIG-01',
        relatedIds: [value.scopeRef ?? blueprint.project.id],
      );
    }
  }

  void _fields(String path, Map<String, dynamic> fields, Set<String> consumed) {
    if (fields.keys.any((key) => !consumed.contains(key))) {
      reject(path, '该对象还有尚未接入的配置或策略；保留原输入，不能把它们当作已生效。');
    }
  }
}

typedef _TcpBinding = ({
  (String, String) listener,
  String address,
  String id,
  bool direct,
});

/// 各协议使用同一 TCP 绑定空间。并行路由按接收方和协议共享一个监听。
class _FixedTcpListeners {
  _FixedTcpListeners({this.udp = false});

  final bool udp;
  final _byPort = <(String?, int), Map<String, List<_TcpBinding>>>{};

  void reserve(int port, String address, (String, String) listener, String id,
      {String? node, bool direct = false}) {
    if (port == 0) return;
    final key = ServiceEndpointSecurity.listenerAddressKey(address);
    if (key == null) return;
    final byAddress = _byPort[(node, port)] ??= {};
    (byAddress[key] ??= [])
        .add((listener: listener, address: address, id: id, direct: direct));
  }

  Iterable<Diagnostic> conflicts() sync* {
    for (final entry in _byPort.entries) {
      for (final bindings in _overlapping(entry.value)) {
        final first = bindings.first.listener;
        if (!bindings.any((binding) => binding.listener != first)) continue;
        final (node, port) = entry.key;
        yield _conflict(node, port, bindings);
      }
    }
  }

  Iterable<List<_TcpBinding>> _overlapping(
      Map<String, List<_TcpBinding>> byAddress) sync* {
    if (byAddress.containsKey('::')) {
      yield [for (final bindings in byAddress.values) ...bindings];
      return;
    }
    final local = byAddress['localhost'];
    if (local != null) {
      // localhost 可解析到任一回环族，合为一条诊断；两个具体回环不互斥。
      yield [...local, ...?byAddress['127.0.0.1'], ...?byAddress['::1']];
    }
    for (final entry in byAddress.entries) {
      if (local == null ||
          !const {'localhost', '127.0.0.1', '::1'}.contains(entry.key)) {
        yield entry.value;
      }
    }
  }

  Diagnostic _conflict(String? node, int port, List<_TcpBinding> bindings) {
    final links = <String>{};
    final endpoints = <String>{};
    final addresses = <String>{};
    for (final binding in bindings) {
      (binding.direct ? links : endpoints).add(binding.id);
      addresses.add(binding.address);
    }
    final linkIds = links.toList()..sort();
    final endpointIds = endpoints.toList()..sort();
    final direct = linkIds.isNotEmpty;
    final kcp = bindings.any((binding) => binding.listener.$2 == 'kcp');
    final context = udp
        ? '多个 KCP UDP 数据监听'
        : !direct
            ? kcp ? '多个 TCP 监听（含 KCP 控制端）' : '多个 TCP/WebSocket 入口'
            : endpoints.isEmpty
                ? '多个直连监听'
                : kcp ? '直连监听与客户端 TCP 监听（含 KCP 控制端）'
                      : '直连监听与 TCP/WebSocket 入口';
    final preview = addresses.take(3).join(' / ');
    final more = addresses.length > 3 ? ' 等 ${addresses.length} 个地址' : '';
    final placement = node == null ? '' : '部署节点 $node 上的';
    return Diagnostic(
      code: direct ? ServiceCallLink.diagnosticCode : 'SERVICE-ASSEMBLY-01',
      path: direct
          ? 'architecture.links.${linkIds.first}'
          : 'architecture.endpoints.${endpointIds.first}',
      relatedIds: [...linkIds, ...endpointIds],
      severity: DiagnosticSeverity.error,
      explanation:
          '$placement${context}在端口 $port 的监听地址重叠（$preview$more）。请改用独立的监听地址或端口。',
      blocking: true,
    );
  }
}
