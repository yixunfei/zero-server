import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 有限验收样本的选择；不是新的运行profile或生成准入规则。
class AcceptancePortfolioCase {
  final String directory;
  final String profileId;
  final String variant;
  final BlueprintDocument blueprint;

  const AcceptancePortfolioCase(this.directory, this.profileId, this.blueprint,
      {this.variant = 'default'});
}

/// 当前36个已承诺profile各一代表；四个数据HTTP边界另加变体，共40样本。
/// 所有能力均使用现有应用usecase；数据域只声明现有模型，仍由共享resolver准入。
/// 该函数是集中可审计的声明清单，长度来自40个选择，避免拆散维护同一支持范围。
List<AcceptancePortfolioCase> acceptancePortfolioCases() {
  final cases = <AcceptancePortfolioCase>[];
  final config = ConfigCsvSchema.parse(configCsvExample);
  final monitor = MonitorSchema.parse('{}');
  final operations = LocalOperationsSchema.parse('{}');
  const both = ['tcp', 'websocket'];
  void add(String directory, String profile,
      BlueprintDocument Function(BlueprintDocument) select,
      {String variant = 'default', bool account = false}) {
    final base = BlueprintDocument(
        project: ProjectSpec(
            id: 'acceptance-$directory', name: 'Acceptance $directory'),
        configuration: account
            ? const [
                ConfigValue(
                    path: 'auth.sessions[].ttl',
                    type: 'duration',
                    value: '10000ms',
                    source: 'user',
                    scope: ScopeKind.project,
                    changeMode: 'startup')
              ]
            : const []);
    cases.add(AcceptancePortfolioCase(directory, profile, select(base),
        variant: variant));
  }

  BlueprintDocument room(BlueprintDocument b) =>
      const RoomLifecycleRequirementUseCase().addTo(b);
  BlueprintDocument account(BlueprintDocument b) =>
      const AccountAccessRequirementUseCase().addTo(room(b));
  BlueprintDocument wallet(BlueprintDocument b) =>
      const WalletLedgerRequirementUseCase().addTo(account(b));

  add('room-lifecycle', roomLifecycleProfileId, room);
  add('identity-room', identityRoomProfileId,
      (b) => const IdentityAccessRequirementUseCase().addTo(room(b)));
  add('account', accountRoomProfileId, account, account: true);
  add('wallet', walletLedgerProfileId, wallet, account: true);
  add('wallet-outbox', walletOutboxDeliveryProfileId,
      (b) => const WalletOutboxDeliveryRequirementUseCase().addTo(wallet(b)),
      account: true);
  add(
      'account-room-core',
      accountRoomCoreProfileId,
      (b) => const AccountRoomCompositionRequirementUseCase()
          .apply(account(b), config: false, monitoring: false),
      account: true);
  add(
      'account-room-config',
      accountRoomConfigProfileId,
      (b) => const AccountRoomCompositionRequirementUseCase()
          .apply(account(b), monitoring: false),
      account: true);
  add(
      'account-room-monitor',
      accountRoomMonitorProfileId,
      (b) => const AccountRoomCompositionRequirementUseCase()
          .apply(account(b), config: false),
      account: true);
  add('account-room-config-monitor', accountRoomConfigMonitorProfileId,
      (b) => const AccountRoomCompositionRequirementUseCase().apply(account(b)),
      account: true);
  add('csv', configCsvProfileId,
      (b) => const ConfigCsvRequirementUseCase().apply(b, config));
  add('csv-monitor', configMonitorProfileId,
      (b) => const ConfigMonitorRequirementUseCase().apply(b, config, monitor));
  add('monitor', monitorProfileId,
      (b) => const MonitorRequirementUseCase().apply(b, monitor));
  add(
      'gm',
      gmMaintenanceProfileId,
      (b) => const GmMaintenanceRequirementUseCase()
          .apply(b, GmMaintenanceSchema.parse('{}')));
  add('operations', localOperationsProfileId,
      (b) => const LocalOperationsRequirementUseCase().apply(b, operations));
  add(
      'config-operations',
      configOperationsProfileId,
      (b) => const ConfigOperationsRequirementUseCase()
          .apply(b, config, operations));
  add('network-probe-both', networkProbeProfileId,
      (b) => const NetworkProbeRequirementUseCase().apply(b, both),
      variant: 'both');
  add('network-config-both', networkConfigProfileId,
      (b) => const NetworkConfigRequirementUseCase().apply(b, both, config),
      variant: 'both');
  add('network-monitor-both', networkMonitorProfileId,
      (b) => const NetworkMonitorRequirementUseCase().apply(b, both, monitor),
      variant: 'both');
  add('network-memory-both', networkMemoryDataProfileId,
      (b) => const NetworkMemoryDataRequirementUseCase().apply(b, both),
      variant: 'both');
  add('network-postgresql-both', networkPostgresqlDataProfileId,
      (b) => const NetworkPostgresqlDataRequirementUseCase().apply(b, both),
      variant: 'both');
  add('network-mongo-both', networkMongoDataProfileId,
      (b) => const NetworkMongoDataRequirementUseCase().apply(b, both),
      variant: 'both');
  add(
      'network-postgresql-monitor-both',
      networkPostgresqlMonitorProfileId,
      (b) => const NetworkPostgresqlMonitorRequirementUseCase()
          .apply(b, both, monitor),
      variant: 'both');
  add(
      'network-postgresql-config-both',
      networkPostgresqlConfigProfileId,
      (b) => const NetworkPostgresqlConfigRequirementUseCase()
          .apply(b, both, config),
      variant: 'both');
  add(
      'network-postgresql-config-monitor-both',
      networkPostgresqlConfigMonitorProfileId,
      (b) => const NetworkPostgresqlConfigMonitorRequirementUseCase()
          .apply(b, both, config, monitor),
      variant: 'both');
  add('rpc-query', rpcQueryProfileId,
      (b) => const RpcQueryRequirementUseCase().apply(b));
  add('rpc-monitor', rpcMonitorProfileId,
      (b) => const RpcMonitorRequirementUseCase().apply(b, monitor));
  add('network-rpc-both', networkRpcQueryProfileId,
      (b) => const NetworkRpcQueryRequirementUseCase().apply(b, both),
      variant: 'both');
  add(
      'network-rpc-monitor-both',
      networkRpcMonitorProfileId,
      (b) =>
          const NetworkRpcMonitorRequirementUseCase().apply(b, both, monitor),
      variant: 'both');
  add('network-rpc-config-both', networkRpcConfigProfileId,
      (b) => const NetworkRpcConfigRequirementUseCase().apply(b, both, config),
      variant: 'both');
  add(
      'network-rpc-config-monitor-both',
      networkRpcConfigMonitorProfileId,
      (b) => const NetworkRpcConfigMonitorRequirementUseCase()
          .apply(b, both, config, monitor),
      variant: 'both');
  for (final (store, profile) in const [
    ('json', genericJsonDataProfileId),
    ('postgresql', genericPostgresqlDataProfileId),
    ('mongo', genericMongoDataProfileId),
    ('redis', genericRedisDataProfileId)
  ]) {
    for (final http in [false, true]) {
      add('data-$store${http ? '-http' : ''}', profile,
          (b) => _data(b.project, store, http),
          variant: http ? 'http' : 'in-process');
    }
  }
  add('owner-static', ownerStateStaticProfileId,
      (b) => const OwnerStateRequirementUseCase().apply(b, nacos: false));
  add('owner-nacos', ownerStateNacosProfileId,
      (b) => const OwnerStateRequirementUseCase().apply(b, nacos: true));
  return List.unmodifiable(cases);
}

BlueprintDocument _data(ProjectSpec project, String store, bool http) =>
    BlueprintDocument(
      project: project,
      architecture: ArchitectureBlueprint(
        regions: const [
          BlueprintObject(
              id: 'region.local',
              kind: 'region',
              name: 'Local',
              scope: ScopeKind.realm)
        ],
        components: const [
          BlueprintObject(
              id: 'component.data',
              kind: 'component',
              name: 'Store',
              scope: ScopeKind.component,
              attributes: {'runtime': 'external', 'health': 'tcp'})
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
                  'httpAuthentication': 'service-bearer'
                }
              })
        ],
      ),
    );
