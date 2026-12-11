import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'network_acceptance_config.dart';

/// 真实变化点只有入口参数与选中能力；准入仍由应用层共享规则决定。
class NetworkAcceptanceProfile {
  final String id;
  final String mainClass;
  final List<String> transports;
  final bool config;
  final bool monitor;
  final String? provider;
  const NetworkAcceptanceProfile(this.id, this.mainClass, this.transports,
      {this.config = false, this.monitor = false, this.provider});
  bool get documents => provider != null;
  bool get persistent => provider == 'postgresql' || provider == 'mongo';
  Set<String> get environmentKeys => switch (provider) {
        'postgresql' => const {
            'ZERO_POSTGRESQL_URL',
            'ZERO_POSTGRES_USER',
            'ZERO_POSTGRES_PASSWORD',
            'ZERO_POSTGRESQL_TABLE'
          },
        'mongo' => const {'ZERO_MONGO_URI', 'ZERO_MONGO_DATABASE'},
        _ => const {},
      };
  Set<String> get requiredEnvironmentKeys => switch (provider) {
        'postgresql' => const {
            'ZERO_POSTGRESQL_URL',
            'ZERO_POSTGRES_USER',
            'ZERO_POSTGRES_PASSWORD',
            'ZERO_POSTGRESQL_TABLE'
          },
        'mongo' => const {'ZERO_MONGO_URI', 'ZERO_MONGO_DATABASE'},
        _ => const {},
      };

  static NetworkAcceptanceProfile resolve(
      String id, BlueprintDocument blueprint) {
    final descriptor = _profiles[id];
    if (descriptor == null) {
      throw const NetworkAcceptanceFailure(
          'unsupported network acceptance profile');
    }
    final plan = const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
    final readiness = const GenerationReadinessUseCase()
        .check(blueprint: blueprint, plan: plan);
    if (!readiness.ready || readiness.profileId != id) {
      throw const NetworkAcceptanceFailure(
          'blueprint failed shared profile readiness');
    }
    final selected = blueprint.requirements.nodes
        .where((node) => node.attributes['transports'] is List)
        .map((node) => node.attributes['transports'] as List)
        .toList();
    if (selected.length != 1 ||
        selected.single.any((item) => item is! String)) {
      throw const NetworkAcceptanceFailure('invalid selected transports');
    }
    // 诊断工程仅验独立业务handler，明确不运行UDP/KCP诊断或取得其身份资源。
    final transports = selected.single
        .cast<String>()
        .where((t) => t == 'tcp' || t == 'websocket')
        .toList();
    if (transports.isEmpty || transports.toSet().length != transports.length) {
      throw const NetworkAcceptanceFailure(
          'TCP or WebSocket business handler required');
    }
    return NetworkAcceptanceProfile(
        id, descriptor.mainClass, List.unmodifiable(transports),
        config: descriptor.config,
        monitor: descriptor.monitor,
        provider: descriptor.provider);
  }

  List<String> arguments(String configDirectory) => [
        if (config) configDirectory,
        if (monitor) '0',
      ];
}

const _profiles = <String, NetworkAcceptanceProfile>{
  networkProbeProfileId: NetworkAcceptanceProfile(networkProbeProfileId,
      'group.zn.zero.prototype.handler.HandlerServer', []),
  networkConfigProfileId: NetworkAcceptanceProfile(
      networkConfigProfileId, 'group.zn.zero.prototype.NetworkConfigMain', [],
      config: true),
  networkMonitorProfileId: NetworkAcceptanceProfile(
      networkMonitorProfileId, 'group.zn.zero.prototype.NetworkMonitorMain', [],
      monitor: true),
  networkMemoryDataProfileId: NetworkAcceptanceProfile(
      networkMemoryDataProfileId,
      'group.zn.zero.prototype.NetworkMemoryDataMain',
      [],
      provider: 'memory'),
  networkPostgresqlDataProfileId: NetworkAcceptanceProfile(
      networkPostgresqlDataProfileId,
      'group.zn.zero.prototype.NetworkPostgresqlDataMain',
      [],
      provider: 'postgresql'),
  networkPostgresqlMonitorProfileId: NetworkAcceptanceProfile(
      networkPostgresqlMonitorProfileId,
      'group.zn.zero.prototype.NetworkPostgresqlMonitorMain',
      [],
      monitor: true,
      provider: 'postgresql'),
  networkPostgresqlConfigProfileId: NetworkAcceptanceProfile(
      networkPostgresqlConfigProfileId,
      'group.zn.zero.prototype.NetworkPostgresqlConfigMain',
      [],
      config: true,
      provider: 'postgresql'),
  networkPostgresqlConfigMonitorProfileId: NetworkAcceptanceProfile(
      networkPostgresqlConfigMonitorProfileId,
      'group.zn.zero.prototype.NetworkPostgresqlConfigMonitorMain',
      [],
      config: true,
      monitor: true,
      provider: 'postgresql'),
  // 新Mongo复用同一JSON/provider场景；shared readiness未接入时仍会拒绝。
  networkMongoDataProfileId: NetworkAcceptanceProfile(networkMongoDataProfileId,
      'group.zn.zero.prototype.NetworkMongoDataMain', [],
      provider: 'mongo'),
};
