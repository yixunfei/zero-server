import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

/// 捕获实际服务选择的渲染结果，不依赖 Java 或外部数据库。
class _CaptureWriter implements ProjectWriterPort {
  /// 完整生成服务提交的工程。
  GeneratedProject? project;

  @override
  Future<ProjectWriteReport> write(
      String outputDirectory, GeneratedProject project) async {
    this.project = project;
    return ProjectWriteReport(outputDirectory: outputDirectory);
  }
}

/// 与引导页面相同的应用用例创建已交付配方，避免绕过实际绑定流程。
Map<String, BlueprintDocument> _profiles() {
  const base =
      BlueprintDocument(project: ProjectSpec(id: 'pipeline', name: 'Pipeline'));
  final room = const RoomLifecycleRequirementUseCase().addTo(base);
  final account = const AccountAccessRequirementUseCase().addTo(room);
  final wallet = const WalletLedgerRequirementUseCase().addTo(account);
  final config = ConfigCsvSchema.parse(configCsvExample);
  final operations = LocalOperationsSchema.parse('{}');
  return {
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
BlueprintDocument _data(String store, {required bool http}) =>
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

/// 核对绑定指向的源码、来源摘要、报告与实际渲染文件的一致性。
void _assertDelivery(GeneratedProject project, BlueprintDocument blueprint) {
  expect(project.projectId, blueprint.project.id);
  final files = {for (final file in project.files) file.path: file.contents};
  expect(files.length, project.files.length, reason: '生成文件路径必须唯一');
  expect(
      files.keys,
      containsAll([
        'pom.xml',
        'README.md',
        'catalog/catalog-snapshot.json',
        'reports/repository-source.json',
        'reports/file-ownership.json'
      ]));
  final source = jsonDecode(files['reports/repository-source.json']!);
  final bound = const RepositoryImplementationBinding().bind(
      blueprint,
      ArtifactSource(
          kind: SourceKind.local,
          id: 'repository.working-tree',
          version: source['version'],
          digest: source['snapshotSha256'],
          license: 'MIT',
          relativeRoot: 'vendor',
          metadata: const {'manifest': 'reports/repository-source.json'}));
  for (final binding in bound.bindings) {
    for (final file in binding.generatedFiles) {
      expect(files.containsKey(file), isTrue,
          reason: '${project.profileId}: ${binding.contractRef} 承诺但未生成 $file');
    }
  }
  for (final record in source['files'] as List) {
    expect(files.containsKey(record['outputPath']), isTrue,
        reason: '源码清单不能声明不存在的输出');
    expect(sha256.convert(utf8.encode(files[record['outputPath']]!)).toString(),
        record['sha256'],
        reason: '来源快照与输出内容必须逐字节相符');
  }
  final ownership = jsonDecode(files['reports/file-ownership.json']!);
  expect(files['catalog/catalog-snapshot.json'],
      const CatalogCodec().encode(builtInCatalog()));
  final generated = {for (final file in project.files) file.path: file};
  for (final record in ownership['files'] as List) {
    final file = generated[record['path']]!;
    expect(record['owner'], file.owner.name);
    expect(record['sourceRef'], file.sourceRef);
    expect(record['requirementRefs'], file.requirementRefs);
  }
  expect(
      (ownership['files'] as List).map((file) => file['path']).toSet(),
      files.keys
          .where((name) => name != 'reports/file-ownership.json')
          .toSet());
}

void main() {
  _rejectedDesignTests();
  _snapshotConflictTests();
  _snapshotCollectionTests();
  final catalog = builtInCatalog();
  final repository = Directory('../../../..').absolute.path;
  test('离线生成只说明实际本地启动、快照和业务扩展', () async {
    const editing = ServiceDesignEditing();
    const roleId = 'role.local';
    final blueprint = editing.addDefaultDataDomain(
        editing.save(
            BlueprintDocument(
                project: const ProjectSpec(id: 'local-guide', name: '本地职责'),
                extensions: {
                  RuntimeBoundary.extensionKey:
                      RuntimeBoundary.offline().toJson()
                }),
            ServiceDesign(
                role: const BlueprintObject(
                    id: roleId,
                    kind: 'role',
                    name: '本地职责',
                    scope: ScopeKind.role),
                location: ServiceRuntimeLocation.local,
                features: [
                  OnlineCapability.userData,
                  OnlineCapability.statePush
                ])),
        roleId);
    final writer = _CaptureWriter();
    await RepositoryGenerationService(writer: writer).generate(
        repositoryRoot: repository,
        outputDirectory: '${Directory.systemTemp.path}/zero-local-guide-test',
        blueprint: blueprint,
        catalog: catalog);

    final project = writer.project!;
    expect(project.profileId, serviceAssemblyProfileId);
    expect(
        project.files.any((file) => file.path.endsWith('/ServiceNetwork.java')),
        isFalse);
    final readme =
        project.files.singleWhere((file) => file.path == 'README.md').contents;
    expect(readme, contains('ServiceApplication --local'));
    expect(readme, contains('ServiceApplication.forLocal(settings'));
    expect(readme, contains('executeLocal(serviceId, request)'));
    expect(readme, contains('`snapshot` 读取本地快照'));
    for (final onlineOnly in [
      '协议v2',
      'forProcess',
      'credentialsFile',
      'subscribe',
      'WebSocket'
    ]) {
      expect(readme, isNot(contains(onlineOnly)));
    }
    final exported = jsonDecode(project.files
        .singleWhere((file) => file.path == 'blueprint.json')
        .contents) as Map<String, dynamic>;
    final contracts = (exported['composition'] as Map)['contracts'] as List;
    final snapshots = contracts.singleWhere(
        (contract) => contract['id'] == 'contract.service.$roleId.statePush');
    final documents = contracts.singleWhere(
        (contract) => contract['id'] == 'contract.service.$roleId.userData');
    expect(snapshots['inputs'], ['local-subject-snapshot-request']);
    expect(
        snapshots['failurePolicy']['recovery'], 'read-current-local-snapshot');
    expect(documents['inputs'], ['local-subject-and-private-document-request']);
  });
  for (final entry in _profiles().entries) {
    test('complete repository pipeline delivers ${entry.key}', () async {
      final writer = _CaptureWriter();
      await RepositoryGenerationService(writer: writer).generate(
          repositoryRoot: repository,
          outputDirectory: '${Directory.systemTemp.path}/zero-pipeline-test',
          blueprint: entry.value,
          catalog: catalog);
      expect(writer.project!.profileId, entry.key);
      _assertDelivery(writer.project!, entry.value);
      await _assertRoundTrip(writer.project!, catalog, repository);
    });
  }
  for (final store in ['json', 'postgresql', 'mongo', 'redis']) {
    for (final http in [false, true]) {
      test('complete repository pipeline delivers $store with HTTP=$http',
          () async {
        final blueprint = _data(store, http: http);
        final writer = _CaptureWriter();
        await RepositoryGenerationService(writer: writer).generate(
            repositoryRoot: repository,
            outputDirectory: '${Directory.systemTemp.path}/zero-pipeline-test',
            blueprint: blueprint,
            catalog: catalog);
        _assertDelivery(writer.project!, blueprint);
        final files = {
          for (final file in writer.project!.files) file.path: file
        };
        expect(files, contains('catalog/catalog-snapshot.json'));
        expect(
            const CatalogCodec()
                .decode(files['catalog/catalog-snapshot.json']!.contents)
                .version,
            catalog.version);
        await _assertRoundTrip(writer.project!, catalog, repository);
      });
    }
  }
}

/// 使用真实导出的版本化蓝图再次进入共享生成入口，不能手工删掉来源或绑定。
Future<void> _assertRoundTrip(GeneratedProject original,
    CatalogSnapshot catalog, String repository) async {
  final files = {for (final file in original.files) file.path: file.contents};
  final snapshot = files['blueprint.json'] ?? files['plans/blueprint.json'];
  expect(snapshot, isNotNull, reason: '生成工程必须交付可重新导入的蓝图');
  final blueprint = const BlueprintCodec().decode(snapshot!);
  final writer = _CaptureWriter();
  await RepositoryGenerationService(writer: writer).generate(
      repositoryRoot: repository,
      outputDirectory: '${Directory.systemTemp.path}/zero-roundtrip-test',
      blueprint: blueprint,
      catalog: catalog);
  final regenerated = writer.project!;
  expect(regenerated.profileId, original.profileId);
  final next = {for (final file in regenerated.files) file.path: file.contents};
  expect(next.keys.toSet(), files.keys.toSet());
  for (final path in files.keys) {
    expect(next[path], files[path], reason: '同一设计/来源不能改变 $path');
  }
  final nextBlueprint = const BlueprintCodec()
      .decode((next['blueprint.json'] ?? next['plans/blueprint.json'])!);
  expect(const BlueprintCodec().normalize(nextBlueprint),
      const BlueprintCodec().normalize(blueprint));
}

/// 已保存来源与 provider 只能原样复用；不能把导入当作隐式来源升级许可。
void _snapshotConflictTests() {
  for (final field in ['digest', 'version', 'license', 'metadata']) {
    test('imported source rejects changed $field before writing', () async {
      final json = (await _boundRoom()).toJson();
      final artifact = (json['artifacts'] as List).single as Map;
      artifact[field] = switch (field) {
        'digest' => List.filled(64, '0').join(),
        'metadata' => {
            'manifest': 'reports/repository-source.json',
            'extra': true
          },
        _ => 'changed',
      };
      await _expectNoWrite(BlueprintDocument.fromJson(json));
    });
  }
  for (final field in ['providerId', 'generatedFiles', 'verificationRefs']) {
    test('imported binding rejects changed $field before writing', () async {
      final json = (await _boundRoom()).toJson();
      final binding = (json['bindings'] as List).single as Map;
      binding[field] = field == 'providerId' ? 'custom.provider' : ['changed'];
      await _expectNoWrite(BlueprintDocument.fromJson(json));
    });
  }
  test('imported source rejects missing binding before writing', () async {
    final json = (await _boundRoom()).toJson()..['bindings'] = [];
    await _expectNoWrite(BlueprintDocument.fromJson(json));
  });
}

/// 从本次实际源码生成绑定快照，避免手造摘要或复制 provider 注册规则。
Future<BlueprintDocument> _boundRoom({bool identity = false}) async {
  final writer = _CaptureWriter();
  await RepositoryGenerationService(writer: writer).generate(
      repositoryRoot: Directory('../../../..').absolute.path,
      outputDirectory: '${Directory.systemTemp.path}/zero-bound-room-test',
      blueprint: _profiles()[
          identity ? identityRoomProfileId : roomLifecycleProfileId]!,
      catalog: builtInCatalog());
  return const BlueprintCodec().decode(writer.project!.files
      .singleWhere((file) => file.path == 'plans/blueprint.json')
      .contents);
}

/// 来源与绑定是完整集合；重复、缺失必须拒绝，排列本身不能妨碍导入。
void _snapshotCollectionTests() {
  for (final kind in [
    'duplicate-source',
    'duplicate-binding',
    'missing-source'
  ]) {
    test('imported snapshot rejects $kind before writing', () async {
      final json = (await _boundRoom()).toJson();
      if (kind == 'missing-source') {
        json['artifacts'] = [];
      } else {
        final values =
            json[kind == 'duplicate-source' ? 'artifacts' : 'bindings'] as List;
        values.add(Map<String, dynamic>.from(values.single as Map));
      }
      await _expectNoWrite(BlueprintDocument.fromJson(json));
    });
  }
  test('imported snapshot accepts reordered complete bindings', () async {
    final original = await _boundRoom(identity: true);
    final json = original.toJson();
    json['bindings'] = (json['bindings'] as List).reversed.toList();
    final imported = BlueprintDocument.fromJson(json);
    final writer = _CaptureWriter();
    await RepositoryGenerationService(writer: writer).generate(
        repositoryRoot: Directory('../../../..').absolute.path,
        outputDirectory:
            '${Directory.systemTemp.path}/zero-reordered-bindings-test',
        blueprint: imported,
        catalog: builtInCatalog());
    expect(writer.project!.profileId, identityRoomProfileId);
    expect(
        imported.bindings.map((binding) => binding.contractRef).toList(),
        original.bindings.reversed
            .map((binding) => binding.contractRef)
            .toList());
  });
}

/// 拒绝发生在写入边界前；不修改输入蓝图或任何输出文件。
Future<void> _expectNoWrite(BlueprintDocument blueprint) async {
  final before = const BlueprintCodec().encode(blueprint);
  final writer = _CaptureWriter();
  await expectLater(
      RepositoryGenerationService(writer: writer).generate(
          repositoryRoot: Directory('../../../..').absolute.path,
          outputDirectory: '${Directory.systemTemp.path}/zero-conflict-test',
          blueprint: blueprint,
          catalog: builtInCatalog()),
      throwsA(isA<ProjectGenerationException>()));
  expect(writer.project, isNull);
  expect(const BlueprintCodec().encode(blueprint), before);
}

/// 未实现的设计留在资料包里，运行入口在读取来源和写盘之前拒绝。
void _rejectedDesignTests() {
  test('rejected runtime design remains complete in a plan-only bundle',
      () async {
    final json = _data('json', http: false).toJson();
    final domains = json['architecture']['dataDomains'] as List;
    final original = Map<String, dynamic>.from(domains.single as Map);
    domains.add({
      ...original,
      'id': 'data.planned',
      'attributes': {
        ...Map<String, dynamic>.from(original['attributes'] as Map),
        'generationMode': 'plan',
      }
    });
    final blueprint = BlueprintDocument.fromJson(json);
    final catalog = builtInCatalog();
    final writer = _CaptureWriter();
    final expected = const GenerationReadinessUseCase().check(
        blueprint: blueprint,
        plan: const PrototypeComposer()
            .compose(CompositionInput(blueprint: blueprint, catalog: catalog)));
    List<Object?> details(GenerationReadiness? readiness) => [
          for (final issue
              in readiness?.blockers ?? <GenerationReadinessIssue>[])
            [
              issue.area,
              issue.message,
              issue.diagnostic?.code,
              issue.diagnostic?.path
            ]
        ];
    await expectLater(
        RepositoryGenerationService(writer: writer).generate(
            repositoryRoot:
                '${Directory.systemTemp.path}/zero-source-must-not-be-read',
            outputDirectory:
                '${Directory.systemTemp.path}/zero-output-must-not-be-written',
            blueprint: blueprint,
            catalog: catalog),
        throwsA(isA<ProjectGenerationException>()
            .having((error) => error.message, 'runtime diagnostic',
                contains('data.planned'))
            .having((error) => details(error.readiness),
                'same structured admission as UI', details(expected))));
    expect(writer.project, isNull);
    await GeneratePlanOnlyProjectUseCase(
            renderer: const PlanOnlyProjectRenderer(), writer: writer)
        .generate(
            blueprint: blueprint,
            catalog: catalog,
            outputDirectory: 'captured-only');
    expect(writer.project!.profileId, planOnlyProfileId);
    final files = {
      for (final file in writer.project!.files) file.path: file.contents
    };
    final exported = jsonDecode(files['plans/blueprint.json']!);
    expect(exported['architecture']['dataDomains'], hasLength(2));
    expect(
        (exported['architecture']['dataDomains'] as List).singleWhere(
                (domain) => domain['id'] == 'data.planned')['attributes']
            ['generationMode'],
        'plan');
    expect(files['reports/diagnostics.json'], contains('data.planned'));
  });
}
