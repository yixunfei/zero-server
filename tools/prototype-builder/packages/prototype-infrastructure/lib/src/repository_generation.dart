import 'network_rpc_monitor_renderer.dart';
import 'network_rpc_query_renderer.dart';
import 'network_rpc_config_renderer.dart';
import 'network_rpc_config_monitor_renderer.dart';
import 'network_postgresql_config_monitor_renderer.dart';
import 'network_postgresql_config_renderer.dart';
import 'network_postgresql_monitor_renderer.dart';
import 'network_postgresql_data_renderer.dart';
import 'network_mongo_data_renderer.dart';
import 'network_monitor_renderer.dart';
import 'network_config_renderer.dart';
import 'network_memory_data_renderer.dart';
import 'config_monitor_renderer.dart';
import 'rpc_monitor_renderer.dart';
import 'foundation_sources.dart';
import 'monitor_renderer.dart';
import 'config_operations_renderer.dart';
import 'gm_renderer.dart';
import 'gm_sources.dart';
import 'monitor_sources.dart';
import 'config_csv_renderer.dart';
import 'config_csv_sources.dart';
import 'network_probe_renderer.dart';
import 'rpc_query_renderer.dart';
import 'rpc_query_sources.dart';
import 'owner_state_renderer.dart';
import 'owner_state_sources.dart';
import 'dart:convert';

import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'identity_room_renderer.dart';
import 'project_writer.dart';
import 'repository_project_renderer.dart';
import 'repository_source_snapshot.dart';
import 'repository_output_boundary.dart';
import 'repository_snapshot_binding.dart';
import 'repository_source_review.dart';
import 'room_lifecycle_renderer.dart';
import 'account_project_renderer.dart';
import 'account_room_composition_renderer.dart';
import 'account_room_composition_sources.dart';
import 'json_data_domain_renderer.dart';
import 'postgresql_data_domain_renderer.dart';
import 'mongo_data_domain_renderer.dart';
import 'redis_data_domain_renderer.dart';
import 'document_http_renderer.dart';
import 'operations_renderer.dart';
import 'operations_sources.dart';
import 'service_project_renderer.dart';

/// 本地仓库来源适配：先校验，再固定快照，最后交给注册生成器与安全 writer。
class RepositoryGenerationService {
  /// 只读取受控来源的适配器。
  final RepositorySourceLoader sourceLoader;

  /// 可注入写入边界，测试可证明拒绝路径无副作用。
  final ProjectWriterPort writer;

  RepositoryGenerationService({
    this.sourceLoader = const RepositorySourceLoader(),
    ProjectWriterPort? writer,
  }) : writer = writer ?? SafeProjectWriter();

  /// 显式准备服务装配或双玩家房间的来源更新；未知声明和设计错误保留。
  /// 与生成复用同一快照读取、绑定注册和准入；候选须由UI/CLI展示差异后应用。
  Future<RepositorySourceReview> reviewServiceSource({
    required String repositoryRoot,
    required BlueprintDocument blueprint,
    required CatalogSnapshot catalog,
  }) async {
    final unbound = const ServiceSourceReviewPreparation().unbound(blueprint);
    final evaluation = const PrototypeComposer()
        .evaluate(CompositionInput(blueprint: unbound, catalog: catalog));
    final readiness = const GenerationReadinessUseCase()
        .checkEvaluation(evaluation);
    if (!readiness.ready)
      throw ProjectGenerationException(readiness.blockers.first.message,
          readiness: readiness);
    if (readiness.profileId != serviceAssemblyProfileId &&
        readiness.profileId != roomLifecycleProfileId) {
      throw const ProjectGenerationException('当前生成方案未接入显式来源重审。');
    }
    final snapshot = await _snapshot(
        path.normalize(path.absolute(repositoryRoot)),
        unbound,
        const DataDomainGenerationResolver().resolve(unbound),
        usesAccountAccess(unbound));
    final candidate = _canonicalBlueprint(const ServiceSourceReviewPreparation()
        .bind(unbound, _sourceMetadata(snapshot)));
    final candidateEvaluation = const PrototypeComposer()
        .evaluate(CompositionInput(blueprint: candidate, catalog: catalog));
    final checked = const GenerationReadinessUseCase()
        .checkEvaluation(candidateEvaluation);
    if (!checked.ready)
      throw ProjectGenerationException(checked.blockers.first.message,
          readiness: checked);
    return RepositorySourceReview(
        original: blueprint,
        candidate: candidate,
        modules: snapshot.modules.map((module) => module.id));
  }

  ArtifactSource _sourceMetadata(RepositorySourceSnapshot snapshot) {
    final metadata = jsonDecode(snapshot.manifest) as Map<String, dynamic>;
    return ArtifactSource(
        kind: SourceKind.local,
        id: ServiceSourceState.repositoryId,
        version: metadata['version'] as String,
        digest: metadata['snapshotSha256'] as String,
        license: 'MIT',
        relativeRoot: 'vendor',
        metadata: const {'manifest': 'reports/repository-source.json'});
  }

  /// 预览不授予写权限；实际生成重新读取源码并在事务锁内再次检查文件。
  Future<ProjectWriteReport> preview({
    required String repositoryRoot,
    required String outputDirectory,
    required BlueprintDocument blueprint,
    required CatalogSnapshot catalog,
  }) {
    return _previewService(previewOnly: true).generate(
        repositoryRoot: repositoryRoot,
        outputDirectory: outputDirectory,
        blueprint: blueprint,
        catalog: catalog);
  }

  /// 将下一次生成限制在已确认的预览范围。保留原服务和复用目录的限制。
  RepositoryGenerationService forConfirmedPreview(String previewId) =>
      _previewService(previewOnly: false, expectedPreviewId: previewId);

  RepositoryGenerationService _previewService(
      {required bool previewOnly, String? expectedPreviewId}) {
    final current = writer;
    if (current is! SafeProjectWriter) {
      throw const ProjectGenerationException('当前写入端口不支持预览确认。');
    }
    return RepositoryGenerationService(
        sourceLoader: sourceLoader,
        writer: SafeProjectWriter(
            fileSystem: current.fileSystem,
            requireExistingProject: current.requireExistingProject,
            previewOnly: previewOnly,
            expectedPreviewId: expectedPreviewId));
  }

  /// 生成所选仓库快照支持的运行工程；不得把输出放在源码根或其祖先。
  /// 本机来源目录只用于读取，不进入蓝图或报告；错误向调用方传播。
  Future<ProjectWriteReport> generate({
    required String repositoryRoot,
    required String outputDirectory,
    required BlueprintDocument blueprint,
    required CatalogSnapshot catalog,
  }) async {
    final source = path.normalize(path.absolute(repositoryRoot));
    final output = path.normalize(path.absolute(outputDirectory));
    // 与已交付蓝图 codec 使用同一集合顺序；首次生成和重导入必须消费同一设计。
    blueprint = _canonicalBlueprint(blueprint, includeEditorView: false);
    final evaluation = const PrototypeComposer().evaluate(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    final readiness = const GenerationReadinessUseCase()
        .checkEvaluation(evaluation);
    if (!readiness.ready)
      throw ProjectGenerationException(readiness.blockers.first.message,
          readiness: readiness);
    // 先保留纯规则准入的诊断优先级；准入后、快照读取和写盘前校验真实路径。
    await validateRepositoryOutput(source, output);
    final dataPlan = const DataDomainGenerationResolver().resolve(blueprint);
    final account = usesAccountAccess(blueprint);
    final snapshot = await _snapshot(source, blueprint, dataPlan, account);
    final bound = _canonicalBlueprint(
        bindRepositorySnapshot(blueprint, _sourceMetadata(snapshot)));
    final boundPlan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: bound, catalog: catalog));
    return GeneratePrototypeProjectUseCase(
      renderers: {
        serviceAssemblyProfileId: ServiceProjectRenderer(snapshot),
        networkMonitorProfileId: NetworkMonitorProjectRenderer(snapshot),
        networkConfigProfileId: NetworkConfigProjectRenderer(snapshot),
        networkPostgresqlConfigMonitorProfileId:
            NetworkPostgresqlConfigMonitorProjectRenderer(snapshot),
        networkPostgresqlConfigProfileId:
            NetworkPostgresqlConfigProjectRenderer(snapshot),
        networkPostgresqlMonitorProfileId:
            NetworkPostgresqlMonitorProjectRenderer(snapshot),
        networkMongoDataProfileId: NetworkMongoDataProjectRenderer(snapshot),
        networkPostgresqlDataProfileId:
            NetworkPostgresqlDataProjectRenderer(snapshot),
        networkRpcMonitorProfileId: NetworkRpcMonitorProjectRenderer(snapshot),
        networkRpcQueryProfileId: NetworkRpcQueryProjectRenderer(snapshot),
        networkRpcConfigProfileId: NetworkRpcConfigProjectRenderer(snapshot),
        networkRpcConfigMonitorProfileId:
            NetworkRpcConfigMonitorProjectRenderer(snapshot),
        networkMemoryDataProfileId: NetworkMemoryDataProjectRenderer(snapshot),
        rpcMonitorProfileId: RpcMonitorProjectRenderer(snapshot),
        configMonitorProfileId: ConfigMonitorProjectRenderer(snapshot),
        configOperationsProfileId: ConfigOperationsProjectRenderer(snapshot),
        localOperationsProfileId: LocalOperationsProjectRenderer(snapshot),
        gmMaintenanceProfileId: GmMaintenanceProjectRenderer(snapshot),
        monitorProfileId: MonitorProjectRenderer(snapshot),
        configCsvProfileId: ConfigCsvProjectRenderer(snapshot),
        rpcQueryProfileId: RpcQueryProjectRenderer(snapshot),
        for (final profile in ownerStateProfileIds)
          profile: OwnerStateProjectRenderer(snapshot),
        networkProbeProfileId: NetworkProbeProjectRenderer(snapshot),
        genericJsonDataProfileId: DocumentHttpProjectRenderer(
            JsonDataDomainProjectRenderer(snapshot)),
        genericPostgresqlDataProfileId: DocumentHttpProjectRenderer(
            PostgresqlDataDomainProjectRenderer(snapshot)),
        genericMongoDataProfileId: DocumentHttpProjectRenderer(
            MongoDataDomainProjectRenderer(snapshot)),
        genericRedisDataProfileId: DocumentHttpProjectRenderer(
            RedisDataDomainProjectRenderer(snapshot)),
        accountRoomProfileId: AccountProjectRenderer(snapshot),
        for (final profile in accountRoomCompositionProfileIds)
          profile: AccountRoomCompositionProjectRenderer(snapshot),
        walletLedgerProfileId: AccountProjectRenderer(snapshot),
        walletOutboxDeliveryProfileId: AccountProjectRenderer(snapshot),
        roomLifecycleProfileId: RepositoryProjectRenderer(
            snapshot: snapshot, recipe: const FirstBatchProjectRenderer()),
        identityRoomProfileId: RepositoryProjectRenderer(
            snapshot: snapshot, recipe: const IdentityRoomProjectRenderer()),
      },
      writer: writer,
    ).generate(
        blueprint: bound,
        plan: boundPlan,
        catalog: catalog,
        outputDirectory: output);
  }

  /// 复用版本化 codec 的既有集合规范；不改变有序步骤、字符串列表或来源内容。
  /// 纯计算且不修改调用方蓝图，保证新绑定也遵循与再次导入相同的顺序。
  BlueprintDocument _canonicalBlueprint(BlueprintDocument blueprint,
      {bool includeEditorView = true}) {
    final normalized = const BlueprintCodec().normalize(blueprint);
    // 生成的运行蓝图不受编辑器位置影响；来源重审仍保留输入的视图记录。
    if (!includeEditorView) normalized.remove('editorView');
    return BlueprintDocument.fromJson(normalized);
  }

  Future<RepositorySourceSnapshot> _snapshot(
      String source,
      BlueprintDocument blueprint,
      DataDomainGenerationPlan data,
      bool account) async {
    if (ServiceAssemblyPlan.applies(blueprint)) {
      final assembly = ServiceAssemblyPlan.resolve(blueprint);
      return const RepositorySourceLoader(modules: serviceRepositoryModules)
          .load(source,
              selected: assembly.requiredModules.toList(),
              generatedDependencies: [
                if (assembly.grpcCalls.isNotEmpty) ...serviceGrpcDependencies,
                if (assembly.localPeriodicTaskModules.any((task) => task.quartz))
                  ...serviceQuartzDependencies,
                if (assembly.logExports.isNotEmpty || assembly.logCollectors.isNotEmpty)
                  serviceKafkaClientDependency,
              ]);
    }
    if (usesAccountRoomComposition(blueprint)) {
      final composition = AccountRoomCompositionPlan.resolve(blueprint);
      final config = composition.hasConfig;
      return RepositorySourceLoader(
              modules: config
                  ? accountRoomConfigMonitorModules
                  : accountRoomMonitorModules)
          .load(source,
              selected: accountRoomCompositionSelection(
                  config: config, monitoring: composition.hasMonitor));
    }
    if (usesNetworkPostgresqlConfigMonitor(blueprint)) {
      return const RepositorySourceLoader(modules: [
        ...postgresqlDataRepositoryModules,
        ...networkRuntimeRepositoryModules,
        foundationMonitor,
        foundationLog,
        foundationConfig,
      ]).load(source, selected: [
        'zero-net',
        'zero-data-json',
        'zero-data-postgresql',
        'zero-hot-update',
        'zero-monitor',
        'zero-runtime-bootstrap'
      ]);
    }
    if (usesNetworkPostgresqlConfig(blueprint)) {
      return const RepositorySourceLoader(modules: [
        ...postgresqlDataRepositoryModules,
        ...networkRuntimeRepositoryModules,
        foundationMonitor,
        foundationLog,
        foundationConfig,
      ]).load(source, selected: [
        'zero-net',
        'zero-data-json',
        'zero-data-postgresql',
        'zero-hot-update',
        'zero-runtime-bootstrap'
      ]);
    }
    if (usesNetworkPostgresqlMonitor(blueprint)) {
      return const RepositorySourceLoader(modules: [
        foundationMonitor,
        ...postgresqlDataRepositoryModules,
        ...networkRuntimeRepositoryModules,
      ]).load(source, selected: [
        'zero-net',
        'zero-data-json',
        'zero-data-postgresql',
        'zero-monitor',
        'zero-runtime-bootstrap'
      ]);
    }
    if (usesNetworkMongoData(blueprint)) {
      return const RepositorySourceLoader(modules: [
        ...mongoDataRepositoryModules,
        ...networkRuntimeRepositoryModules,
      ]).load(source, selected: [
        'zero-net',
        'zero-data-json',
        'zero-data-mongo',
        'zero-runtime-bootstrap'
      ]);
    }
    if (usesNetworkPostgresqlData(blueprint)) {
      return const RepositorySourceLoader(modules: [
        ...postgresqlDataRepositoryModules,
        ...networkRuntimeRepositoryModules,
      ]).load(source, selected: [
        'zero-net',
        'zero-data-json',
        'zero-data-postgresql',
        'zero-runtime-bootstrap'
      ]);
    }
    if (usesNetworkMemoryData(blueprint)) {
      return const RepositorySourceLoader(modules: [
        ...jsonDataRepositoryModules,
        ...networkRuntimeRepositoryModules,
      ]).load(source,
          selected: ['zero-net', 'zero-data-json', 'zero-runtime-bootstrap']);
    }
    if (usesNetworkConfig(blueprint)) {
      return const RepositorySourceLoader(modules: [
        foundationCore,
        foundationMonitor,
        foundationLog,
        foundationConfig,
        RepositoryModule('zero-protocol', ['zero-core']),
        ...networkRuntimeRepositoryModules,
      ]).load(source,
          selected: ['zero-net', 'zero-hot-update', 'zero-runtime-bootstrap']);
    }
    if (usesNetworkMonitor(blueprint)) {
      return const RepositorySourceLoader(modules: [
        foundationCore,
        RepositoryModule('zero-protocol', ['zero-core']),
        ...networkRuntimeRepositoryModules,
        foundationMonitor,
      ]).load(source,
          selected: ['zero-net', 'zero-runtime-bootstrap', 'zero-monitor']);
    }
    if (usesRpcMonitor(blueprint)) {
      return const RepositorySourceLoader(modules: [
        ...rpcQueryRepositoryModules,
      ]).load(source, selected: ['zero-rpc-query', 'zero-monitor']);
    }
    if (usesConfigMonitor(blueprint)) {
      return const RepositorySourceLoader(modules: configCsvRepositoryModules)
          .load(source, selected: [
        'zero-hot-update',
        'zero-monitor',
        'zero-runtime-bootstrap'
      ]);
    }
    if (usesConfigOperations(blueprint)) {
      return const RepositorySourceLoader(modules: configOperationsModules)
          .load(source, selected: [
        'zero-gm-rest',
        'zero-monitor',
        'zero-hot-update',
        'zero-runtime-bootstrap'
      ]);
    }
    if (usesLocalOperations(blueprint)) {
      return const RepositorySourceLoader(
              modules: localOperationsRepositoryModules)
          .load(source, selected: [
        'zero-gm-rest',
        'zero-monitor',
        'zero-runtime-bootstrap'
      ]);
    }
    if (usesMonitor(blueprint)) {
      return const RepositorySourceLoader(modules: monitorRepositoryModules)
          .load(source, selected: ['zero-monitor', 'zero-runtime-bootstrap']);
    }
    if (usesGmMaintenance(blueprint)) {
      return const RepositorySourceLoader(
              modules: gmMaintenanceRepositoryModules)
          .load(source, selected: ['zero-gm-rest', 'zero-runtime-bootstrap']);
    }
    if (usesConfigCsv(blueprint)) {
      return const RepositorySourceLoader(modules: configCsvRepositoryModules)
          .load(source,
              selected: ['zero-hot-update', 'zero-runtime-bootstrap']);
    }
    if (usesNetworkRpcConfig(blueprint) ||
        usesNetworkRpcConfigMonitor(blueprint)) {
      return RepositorySourceLoader(modules: [
        ...rpcQueryRepositoryModules,
        foundationConfig,
        ...networkRuntimeRepositoryModules
            .where((m) => const {'zero-event', 'zero-net'}.contains(m.id))
      ]).load(source,
          selected: ['zero-net', 'zero-rpc-query', 'zero-hot-update']);
    }
    if (usesNetworkRpcMonitor(blueprint)) {
      return RepositorySourceLoader(modules: [
        ...rpcQueryRepositoryModules,
        ...networkRuntimeRepositoryModules
            .where((m) => const {'zero-event', 'zero-net'}.contains(m.id))
      ]).load(source, selected: ['zero-net', 'zero-rpc-query', 'zero-monitor']);
    }
    if (usesNetworkRpcQuery(blueprint)) {
      return RepositorySourceLoader(modules: [
        ...rpcQueryRepositoryModules,
        ...networkRuntimeRepositoryModules
            .where((m) => const {'zero-event', 'zero-net'}.contains(m.id))
      ]).load(source, selected: ['zero-net', 'zero-rpc-query']);
    }
    if (usesRpcQuery(blueprint)) {
      return const RepositorySourceLoader(modules: rpcQueryRepositoryModules)
          .load(source, selected: ['zero-rpc-query']);
    }
    if (usesOwnerState(blueprint)) {
      return const RepositorySourceLoader(modules: ownerStateRepositoryModules)
          .load(source, selected: [
        OwnerStatePlan.resolve(blueprint).nacos
            ? 'zero-ownership-nacos'
            : 'zero-ownership-prototype'
      ]);
    }
    if (usesNetworkProbe(blueprint)) {
      return const RepositorySourceLoader(
              modules: networkProbeRepositoryModules)
          .load(source, selected: ['zero-net-probe', 'zero-runtime-bootstrap']);
    }
    if (data.hasRuntimeData && !account) {
      final modules = data.supportsPostgresqlJsonCrud
          ? postgresqlDataRepositoryModules
          : data.supportsMongoJsonCrud
              ? mongoDataRepositoryModules
              : data.supportsRedisJsonCrud
                  ? redisDataRepositoryModules
                  : jsonDataRepositoryModules;
      return RepositorySourceLoader(modules: [
        ...modules,
        if (data.httpEnabled) ...documentHttpRepositoryModules,
      ]).load(source, selected: [
        'zero-data-json',
        ...data.bindings.map((item) => item.moduleId).toSet(),
        if (data.httpEnabled) ...[
          'zero-data-json-http',
          'zero-runtime-bootstrap'
        ],
      ]);
    }
    if (account) {
      return const RepositorySourceLoader(modules: mongoGameRepositoryModules)
          .load(source, selected: [
        'zero-room',
        'zero-auth-redis',
        'zero-data-postgresql',
        'zero-game-persistence',
        if (usesWalletLedger(blueprint)) 'zero-game-persistence-mongo',
        'zero-data-mongo',
        if (usesWalletOutboxDelivery(blueprint)) 'zero-outbox-kafka',
      ]);
    }
    return sourceLoader.load(source);
  }
}
