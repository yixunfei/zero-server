import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'online_capability_contribution.dart';
import 'service_call_plan.dart';
import 'nacos_direct_directory_plan.dart';
import 'startup_configuration.dart';
import 'service_process_network_budget.dart';
import 'service_process_environment.dart';

/// 最终值与来源共同返回；不把蓝图中的值当作已生效运行证据。
class EffectiveServiceParameter {
  final ServiceRuntimeParameter parameter;
  final Object value;
  final String source;
  final List<String> sourceChain;
  final bool allowsOverride;

  const EffectiveServiceParameter(
      this.parameter, this.value, this.source, this.sourceChain,
      {this.allowsOverride = true});

  Map<String, dynamic> toJson() => {
        'value': value,
        if (parameter.unit case final unit?) 'unit': unit,
        'source': source,
        'sourceChain': sourceChain,
      };

  EffectiveServiceParameter forModule(ModuleInstanceSpec spec) {
    final override = spec.configuration[parameter.path];
    if (override == null) return this;
    final moduleSource = 'module:${spec.id}';
    return EffectiveServiceParameter(parameter, override, moduleSource,
        List.unmodifiable([...sourceChain, moduleSource]),
        allowsOverride: allowsOverride);
  }
}

class ServiceConfiguration {
  final Map<String, EffectiveServiceParameter> values;
  final List<Diagnostic> diagnostics;
  ServiceConfiguration(Map<String, EffectiveServiceParameter> values,
      Iterable<Diagnostic> diagnostics)
      : values = Map.unmodifiable(values),
        diagnostics = List.unmodifiable(diagnostics);

  int operator [](String path) => values[path]!.value as int;

  bool get callTracing => values[serviceTraceEnabledPath]?.value == true;

  bool get hasOtlpTrace => values.containsKey(serviceOtlpEnabledPath);
}

/// 共用 ConfigValue 输入：目录默认 → 项目 → 进程 → 职责 → 环境。
///
/// 这是启动配置，只接受已接通的覆盖。未知键、
/// 重复层、无效范围和跨字段矛盾均在取得资源之前拒绝，不采用最后写入获胜。
class ServiceConfigurationResolver {
  const ServiceConfigurationResolver();

  ServiceConfiguration resolve(
    BlueprintDocument blueprint,
    ServiceDesign service, {
    Set<String>? localOperationCandidates,
    Set<String>? kafkaCandidates,
    Set<String>? kafkaCallCandidates,
    Set<String>? kafkaReadRetryCandidates,
    Set<String>? nonKafkaTraceCandidates,
    Set<String>? nacosDirectCandidates,
    bool offerCallTracing = false,
  }) {
    final selectedPaths = <String>{};
    final directDiscovery = service.remote &&
        (nacosDirectCandidates ?? NacosDirectDirectoryPlan.candidates(blueprint.architecture))
            .contains(service.id);
    final localCall = !service.remote &&
        (localOperationCandidates ??
                ServiceCallPlan.localOperationCandidates(
                    blueprint.architecture))
            .contains(service.id);
    final kafka = service.remote &&
        (kafkaCandidates ??
                ServiceCallPlan.kafkaCandidates(blueprint.architecture))
            .contains(service.id);
    final kafkaCall = kafka &&
        (kafkaCallCandidates ?? ServiceCallPlan.kafkaCandidates(
            blueprint.architecture, includeMessages: false)).contains(service.id);
    final kafkaReadRetry = service.remote &&
        (kafkaReadRetryCandidates ?? ServiceCallPlan.kafkaReadRetryCandidates(
          blueprint.architecture,
        )).contains(service.id);
    final nonKafkaTrace = (nonKafkaTraceCandidates ??
            ServiceCallPlan.nonKafkaTraceCandidates(blueprint.architecture))
        .contains(service.id);
    final trace = kafkaCall ||
        ((kafka || nonKafkaTrace) &&
            (offerCallTracing ||
                blueprint.configuration.any((entry) =>
                    entry.path.startsWith(serviceTraceParameterPrefix) &&
                    (entry.scope == ScopeKind.project ||
                        (entry.scope == ScopeKind.role &&
                            entry.scopeRef == service.id)))));
    final localCache = service.localCache ||
        blueprint.architecture.moduleInstances.any((module) =>
            module.ownerRef == service.id &&
            module.definitionRef == LocalCacheModule.definitionRef &&
            module.providerRef == LocalCacheModule.providerRef);
    final redisCache = blueprint.architecture.moduleInstances.any((module) =>
        module.ownerRef == service.id && RedisCacheModule.matches(module.definitionRef, module.providerRef));
    final postgresqlRepository = blueprint.architecture.moduleInstances.any((module) =>
        module.ownerRef == service.id && PostgresqlRepositoryModule.matches(module.definitionRef, module.providerRef));
    final mongoRepository = blueprint.architecture.moduleInstances.any((module) =>
        module.ownerRef == service.id && MongoRepositoryModule.matches(module.definitionRef, module.providerRef));
    final localActor = blueprint.architecture.moduleInstances.any((module) =>
        module.ownerRef == service.id && LocalActorModule.matches(module.definitionRef, module.providerRef));
    final localPeriodicTask = blueprint.architecture.moduleInstances.any((module) =>
        module.ownerRef == service.id && LocalPeriodicTaskModule.matches(module.definitionRef, module.providerRef));
    final quartzTask = blueprint.architecture.moduleInstances.any((module) =>
        module.ownerRef == service.id && LocalPeriodicTaskModule.matchesQuartz(module.definitionRef, module.providerRef));
    final startupConfig = blueprint.architecture.moduleInstances.any((module) =>
        module.ownerRef == service.id && StartupConfigModule.matches(module.definitionRef, module.providerRef));
    final csvConfig = blueprint.architecture.moduleInstances.any((module) =>
        module.ownerRef == service.id && CsvConfigModule.matches(module.definitionRef, module.providerRef));
    final csvReload = blueprint.architecture.moduleInstances.any((module) =>
        module.ownerRef == service.id && module.definitionRef == CsvConfigModule.definitionRef &&
        module.providerRef == CsvConfigModule.reloadProviderRef);
    final localLog = blueprint.architecture.moduleInstances.any((module) =>
        module.ownerRef == service.id && LocalLogModule.matches(module.definitionRef, module.providerRef));
    final localMetrics = blueprint.architecture.moduleInstances.any((module) =>
        module.ownerRef == service.id && LocalMetricsModule.matches(module.definitionRef, module.providerRef));
    final otlp = service.otlpTrace ||
        blueprint.architecture.moduleInstances.any((module) =>
            module.isOtlpTrace && module.ownerRef == service.id);
    final nacos = service.nacosDiscovery ||
        blueprint.architecture.moduleInstances.any((module) =>
            module.isNacosDiscovery && module.ownerRef == service.id);
    final stateQuery = service.remote &&
        ServiceCallPlan.stateQueryCandidates(blueprint.architecture)
            .contains(service.id);
    for (final definition in _definitions) {
      final selected = switch (definition.appliesTo) {
        'stateQuery' => stateQuery,
        'state' => service.remote &&
            blueprint.architecture.dataDomains.any((domain) =>
                domain.attributes['purpose'] == ServiceStateDomain.purpose &&
                domain.attributes['ownerRef'] == service.id),
        'network' => service.remote,
        'localCall' => localCall,
        'localCache' => localCache,
        'redisCache' => redisCache,
        'postgresqlRepository' => postgresqlRepository,
        'mongoRepository' => mongoRepository,
        'localActor' => localActor,
        'localPeriodicTask' => localPeriodicTask,
        'quartzTask' => quartzTask,
        'startupConfig' => startupConfig,
        'csvConfig' => csvConfig,
        'csvReload' => csvReload,
        'localLog' => localLog,
        'localMetrics' => localMetrics,
        'discovery' => nacos || directDiscovery,
        'otlpTrace' => otlp,
        'rpc' => definition.path.startsWith(serviceTraceParameterPrefix)
            ? trace
            : kafka,
        'rpcReadRetry' => kafkaReadRetry,
        'topics' => service.features
            .any((f) => onlineCapabilityContribution(f).usesTopicSnapshots),
        _ => service.features.any((f) => f.name == definition.appliesTo),
      };
      if (selected) selectedPaths.add(definition.path);
    }
    final scoped = blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion;
    final hasEnvironmentBudget = scoped && service.remote &&
        blueprint.configuration.any(ServiceProcessNetworkBudget.isEnvironmentDeclaration);
    final hasProcessBudget = scoped && service.remote &&
        blueprint.configuration.any(ServiceProcessNetworkBudget.isDeclaration);
    final process = hasProcessBudget || hasEnvironmentBudget
        ? ServiceProcessNetworkBudget.processOfRole(blueprint.architecture, service.id)
        : null;
    final environment = hasEnvironmentBudget && process != null
        ? ServiceProcessEnvironment.forProcess(blueprint.architecture, process)
        : null;
    final resolved = const StartupConfigurationResolver().resolve(
        blueprint, service.id, _definitions,
        prefix: 'runtime.',
        diagnosticCode: 'SERVICE-CONFIG-01',
        selectedPaths: selectedPaths,
        deployment: scoped
            ? (
                id: process?.id,
                paths: ServiceProcessNetworkBudget.paths,
              )
            : null,
        environment: scoped
            ? (
                id: environment?.id,
                paths: ServiceProcessNetworkBudget.paths,
              )
            : null);
    final diagnostics = [...resolved.diagnostics];
    void issue(String path, String message) => diagnostics.add(Diagnostic(
        code: 'SERVICE-CONFIG-01',
        severity: DiagnosticSeverity.error,
        path: 'configuration.$path',
        relatedIds: [service.id],
        explanation: message,
        blocking: true));
    final values = <String, EffectiveServiceParameter>{
      for (final definition in _definitions)
        if (resolved.values[definition.path] case final value?)
          definition.path: EffectiveServiceParameter(
              definition, value.value, value.source, value.sourceChain,
              allowsOverride: value.allowsOverride),
    };
    for (final constraint in serviceRuntimeConstraints) {
      final smaller = values[constraint.smaller]?.value;
      final larger = values[constraint.larger]?.value;
      if (smaller is int &&
          larger is int &&
          constraint.violated(smaller, larger)) {
        issue(constraint.smaller, constraint.explanation);
      }
    }
    final buffer = values['runtime.rpc.connection.bufferBytes'];
    if (buffer != null && (buffer.value as int) < 262144) {
      issue(buffer.parameter.path,
          '自定义服务的消息发送缓冲至少262144字节，以容纳既有128KiB业务JSON及身份/路由元数据；不能通过缩小缓冲静默截断业务。');
    }
    return ServiceConfiguration(values, diagnostics);
  }
}

final _definitions = List<ServiceRuntimeParameter>.unmodifiable([
  ...serviceRuntimeParameters,
  ...RedisCacheModule.fields.values,
  ...PostgresqlRepositoryModule.fields.values,
  ...MongoRepositoryModule.fields.values,
  ...LocalActorModule.fields.values,
  ...LocalPeriodicTaskModule.fields.values,
  ...LocalPeriodicTaskModule.quartzFields.values,
  ...StartupConfigModule.fields.values,
  ...CsvConfigModule.fields.values,
  CsvConfigModule.reloadFields[CsvConfigModule.drainMillis]!,
  ...LocalLogModule.fields.values,
  ...LocalMetricsModule.fields.values,
]);
