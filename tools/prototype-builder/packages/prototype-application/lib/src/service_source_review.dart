import 'package:prototype_domain/prototype_domain.dart';
import 'config_csv_schema.dart' show configCsvSame;
import 'project_generation.dart';
import 'repository_implementation_binding.dart';
import 'room_lifecycle_example.dart';
import 'service_assembly_plan.dart';

/// 显式重审的纯输入边界；仅替换可完整识别的服务或双玩家房间来源与绑定。
/// 未知声明不丢弃；返回临时副本，调用方必须实际读取来源并展示差异后应用。
class ServiceSourceReviewPreparation {
  const ServiceSourceReviewPreparation();

  BlueprintDocument unbound(BlueprintDocument blueprint) {
    final room = blueprint.requirements.nodes.any((node) =>
        node.attributes['verticalCapabilityRef'] == roomLifecycleCapabilityId);
    if (ServiceAssemblyPlan.applies(blueprint) &&
        blueprint.artifacts.isEmpty &&
        blueprint.bindings.isEmpty) {
      return blueprint;
    }
    if ((!ServiceAssemblyPlan.applies(blueprint) && !room) ||
        blueprint.artifacts.length != 1) {
      throw const ProjectGenerationException('来源重审需要唯一的既有服务或双玩家房间仓库来源。');
    }
    final source = blueprint.artifacts.single;
    final expected = ArtifactSource(
      kind: SourceKind.local,
      id: 'repository.working-tree',
      version: source.version,
      digest: source.digest,
      license: 'MIT',
      relativeRoot: 'vendor',
      metadata: const {'manifest': 'reports/repository-source.json'},
    );
    if (!configCsvSame(source.toJson(), expected.toJson())) {
      throw const ProjectGenerationException('来源含有其他声明，请先审查这些内容；不能由服务来源重审覆盖。');
    }
    final contracts = <String>{};
    for (final binding in blueprint.bindings) {
      if (!_managed(binding, source.id) ||
          !contracts.add(binding.contractRef)) {
        throw const ProjectGenerationException('实现绑定包含未知、修改或重复声明；保留原内容，不自动替换。');
      }
    }
    final json = blueprint.toJson();
    json['artifacts'] = <Object>[];
    json['bindings'] = <Object>[];
    return BlueprintDocument.fromJson(json);
  }

  bool _managed(ProviderBinding binding, String artifactRef) {
    const contractPrefix = 'contract.';
    if (binding.contractRef.startsWith(contractPrefix) &&
        binding.contractRef.length > contractPrefix.length &&
        configCsvSame(
            binding.toJson(),
            RepositoryImplementationBinding.roomLifecycleBinding(
                    binding.contractRef, artifactRef)
                .toJson())) {
      return true;
    }
    const callPrefix = 'contract.serviceCall.';
    if (binding.contractRef.startsWith(callPrefix)) {
      final id = binding.contractRef.substring(callPrefix.length);
      return id.isNotEmpty &&
          ServiceCallTransport.values.any((transport) =>
              (transport == ServiceCallTransport.kafka || transport.direct) &&
              configCsvSame(
                  binding.toJson(),
                  ServiceAssemblyPlan.callBindingFor(id, transport: transport)
                      .toJson()));
    }
    for (final entry in {
      'contract.serviceMessage.': ServiceAssemblyPlan.kafkaMessageBindingFor,
      'contract.serviceState.': ServiceAssemblyPlan.stateBindingFor,
      'contract.serviceTrace.': ServiceAssemblyPlan.traceBindingFor,
      'contract.serviceTraceOtlp.': ServiceAssemblyPlan.otlpBindingFor,
      'contract.serviceCache.': ServiceAssemblyPlan.localCacheBindingFor,
      'contract.serviceLocalActor.': ServiceAssemblyPlan.localActorBindingFor,
      'contract.serviceLocalPeriodicTask.': ServiceAssemblyPlan.localPeriodicTaskBindingFor,
      'contract.serviceQuartzTask.': ServiceAssemblyPlan.quartzTaskBindingFor,
      'contract.serviceStartupConfig.': ServiceAssemblyPlan.startupConfigBindingFor,
      'contract.serviceCsvConfig.': ServiceAssemblyPlan.csvConfigBindingFor,
      'contract.serviceCsvReload.': ServiceAssemblyPlan.csvReloadBindingFor,
      'contract.serviceLocalLog.': ServiceAssemblyPlan.localLogBindingFor,
      'contract.serviceLogCollector.': ServiceAssemblyPlan.logCollectorBindingFor,
      'contract.serviceLogArchive.': ServiceAssemblyPlan.logArchiveBindingFor,
      'contract.serviceLogQuery.': ServiceAssemblyPlan.logQueryBindingFor,
      'contract.clickHouseView.': ServiceAssemblyPlan.clickHouseViewBindingFor,
      'contract.serviceLocalMetrics.': ServiceAssemblyPlan.localMetricsBindingFor,
      'contract.serviceRedisCache.': ServiceAssemblyPlan.redisCacheBindingFor,
      'contract.servicePostgresqlRepository.': ServiceAssemblyPlan.postgresqlRepositoryBindingFor,
      'contract.serviceMongoRepository.': ServiceAssemblyPlan.mongoRepositoryBindingFor,
      'contract.serviceDiscovery.': ServiceAssemblyPlan.discoveryBindingFor,
      'contract.nacosDirect.': ServiceAssemblyPlan.nacosDirectBindingFor,
      'contract.leaseDirectory.': ServiceAssemblyPlan.leaseDirectoryBindingFor,
    }.entries) {
      if (!binding.contractRef.startsWith(entry.key)) continue;
      final id = binding.contractRef.substring(entry.key.length);
      return id.isNotEmpty &&
          configCsvSame(binding.toJson(), entry.value(id).toJson());
    }
    const prefix = 'contract.service.';
    if (!binding.contractRef.startsWith(prefix)) return false;
    if (binding.contractRef.lastIndexOf('.') <= prefix.length) return false;
    final feature =
        binding.contractRef.substring(binding.contractRef.lastIndexOf('.') + 1);
    final role = binding.contractRef.substring(
        prefix.length, binding.contractRef.length - feature.length - 1);
    if (role.isEmpty) return false;
    final values =
        OnlineCapability.values.where((value) => value.name == feature);
    if (feature != 'customBusiness' && values.length != 1) return false;
    // 从同一绑定注册规则生成期望；不在重审入口复制provider/module/file映射。
    for (final location in ServiceRuntimeLocation.values) {
      final registered = ServiceAssemblyPlan.bindingFor(role,
          remote: location == ServiceRuntimeLocation.server,
          feature: values.isEmpty ? null : values.single);
      if (configCsvSame(binding.toJson(), registered.toJson())) return true;
    }
    return feature == 'customBusiness' &&
        configCsvSame(
            binding.toJson(),
            ServiceAssemblyPlan.bindingFor(role,
                    remote: false, localCalls: true)
                .toJson());
  }

  /// 候选使用现有绑定注册器；实际来源必须来自本次loader，不接受旧摘要充当核验。
  BlueprintDocument bind(BlueprintDocument unbound, ArtifactSource source) =>
      const RepositoryImplementationBinding().bind(unbound, source);
}
