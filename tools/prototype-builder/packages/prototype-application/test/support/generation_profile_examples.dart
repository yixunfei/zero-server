import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

// 通过公开需求用例创建当前精确方案，与真实生成链使用同一输入。
Map<String, BlueprintDocument> runtimeProfileReviewExamples() {
  const base =
      BlueprintDocument(project: ProjectSpec(id: 'pipeline', name: 'Pipeline'));
  final room = const RoomLifecycleRequirementUseCase().addTo(base);
  final account = const AccountAccessRequirementUseCase().addTo(room);
  final wallet = const WalletLedgerRequirementUseCase().addTo(account);
  final config = ConfigCsvSchema.parse(configCsvExample);
  final operations = LocalOperationsSchema.parse('{}');
  return {
    ownerStateStaticProfileId:
        const OwnerStateRequirementUseCase().apply(base, nacos: false),
    ownerStateNacosProfileId:
        const OwnerStateRequirementUseCase().apply(base, nacos: true),
    genericJsonDataProfileId: reviewDataExample('json', http: false),
    genericPostgresqlDataProfileId:
        reviewDataExample('postgresql', http: false),
    genericMongoDataProfileId: reviewDataExample('mongo', http: false),
    genericRedisDataProfileId: reviewDataExample('redis', http: false),
    roomLifecycleProfileId: room,
    identityRoomProfileId: const IdentityAccessRequirementUseCase().addTo(room),
    accountRoomProfileId: account,
    walletLedgerProfileId: wallet,
    walletOutboxDeliveryProfileId:
        const WalletOutboxDeliveryRequirementUseCase().addTo(wallet),
    accountRoomCoreProfileId: const AccountRoomCompositionRequirementUseCase()
        .apply(account, config: false, monitoring: false),
    accountRoomConfigProfileId: const AccountRoomCompositionRequirementUseCase()
        .apply(account, monitoring: false),
    accountRoomMonitorProfileId:
        const AccountRoomCompositionRequirementUseCase()
            .apply(account, config: false),
    accountRoomConfigMonitorProfileId:
        const AccountRoomCompositionRequirementUseCase().apply(account),
    configCsvProfileId: const ConfigCsvRequirementUseCase().apply(base, config),
    configMonitorProfileId: const ConfigMonitorRequirementUseCase()
        .apply(base, config, MonitorSchema.parse('{}')),
    monitorProfileId: const MonitorRequirementUseCase()
        .apply(base, MonitorSchema.parse('{}')),
    gmMaintenanceProfileId: const GmMaintenanceRequirementUseCase()
        .apply(base, GmMaintenanceSchema.parse('{}')),
    localOperationsProfileId:
        const LocalOperationsRequirementUseCase().apply(base, operations),
    configOperationsProfileId: const ConfigOperationsRequirementUseCase()
        .apply(base, config, operations),
    networkProbeProfileId: const NetworkProbeRequirementUseCase()
        .apply(base, ['tcp', 'websocket', 'udp', 'kcp']),
    rpcQueryProfileId: const RpcQueryRequirementUseCase().apply(base),
    networkPostgresqlConfigMonitorProfileId:
        const NetworkPostgresqlConfigMonitorRequirementUseCase().apply(
            base, ['tcp', 'websocket'], config, MonitorSchema.parse('{}')),
    networkPostgresqlConfigProfileId:
        const NetworkPostgresqlConfigRequirementUseCase().apply(base,
            ['tcp', 'websocket'], ConfigCsvSchema.parse(configCsvExample)),
    networkPostgresqlMonitorProfileId:
        const NetworkPostgresqlMonitorRequirementUseCase()
            .apply(base, ['tcp', 'websocket'], MonitorSchema.parse('{}')),
    networkMongoDataProfileId: const NetworkMongoDataRequirementUseCase()
        .apply(base, ['tcp', 'websocket']),
    networkPostgresqlDataProfileId:
        const NetworkPostgresqlDataRequirementUseCase()
            .apply(base, ['tcp', 'websocket']),
    networkRpcMonitorProfileId: const NetworkRpcMonitorRequirementUseCase()
        .apply(base, ['tcp', 'websocket'], MonitorSchema.parse('{}')),
    networkRpcConfigMonitorProfileId:
        const NetworkRpcConfigMonitorRequirementUseCase().apply(
            base, ['tcp', 'websocket'], config, MonitorSchema.parse('{}')),
    networkRpcConfigProfileId: const NetworkRpcConfigRequirementUseCase()
        .apply(base, ['tcp', 'websocket'], config),
    networkRpcQueryProfileId: const NetworkRpcQueryRequirementUseCase()
        .apply(base, ['tcp', 'websocket']),
    networkMemoryDataProfileId: const NetworkMemoryDataRequirementUseCase()
        .apply(base, ['tcp', 'websocket']),
    networkConfigProfileId: const NetworkConfigRequirementUseCase().apply(
        base, ['tcp', 'websocket'], ConfigCsvSchema.parse(configCsvExample)),
    networkMonitorProfileId: const NetworkMonitorRequirementUseCase()
        .apply(base, ['tcp', 'websocket'], MonitorSchema.parse('{}')),
    rpcMonitorProfileId: const RpcMonitorRequirementUseCase()
        .apply(base, MonitorSchema.parse('{}')),
  };
}

/// 运行数据域的四种 provider 与可选 HTTP 边界使用相同声明结构。
BlueprintDocument reviewDataExample(String store, {required bool http}) =>
    BlueprintDocument(
      project: const ProjectSpec(id: 'pipeline', name: 'Pipeline'),
      architecture: ArchitectureBlueprint(
        regions: const [
          BlueprintObject(
              id: 'region.local',
              kind: 'region',
              name: 'Local',
              scope: ScopeKind.realm),
        ],
        components: const [
          BlueprintObject(
              id: 'component.data',
              kind: 'component',
              name: 'Store',
              scope: ScopeKind.component,
              attributes: {'runtime': 'external', 'health': 'tcp'}),
        ],
        dataDomains: [
          BlueprintObject(
              id: 'data.players',
              kind: 'dataDomain',
              name: 'Players',
              scope: ScopeKind.dataDomain,
              attributes: {
                'store': store,
                'provider': '$store.primary',
                'generationMode': 'runtime',
                'implementationRef': 'zero-data-$store',
                'componentRef': 'component.data',
                'regionScope': 'global',
                'regions': ['region.local'],
                'writeRegion': 'region.local',
                if (http) ...{
                  'httpApiRef': 'zero-data-json-http',
                  'httpAuthentication': 'service-bearer',
                },
              }),
        ],
      ),
    );
