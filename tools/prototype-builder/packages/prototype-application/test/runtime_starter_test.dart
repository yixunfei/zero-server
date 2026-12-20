import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

const source = BlueprintDocument(
  project: ProjectSpec(id: 'test-starter', name: 'Framework Starter'),
);

void main() {
  for (final starter in RuntimeStarter.values) {
    test('${starter.name} resolves through shared service assembly', () {
      final draft = starter.create(source);
      expect(draft.schemaVersion,
          starter.userData ? '1.2.0' : ModuleInstanceSpec.schemaVersion);
      final plan = ServiceAssemblyPlan.resolve(draft);
      expect(plan.diagnostics.where((issue) => issue.blocking), isEmpty);
      expect(draft.project.toJson(), source.project.toJson());
      expect(draft.architecture.roles.length, starter.worker == null ? 1 : 2);
      expect(draft.architecture.endpoints.length, starter.transports.length);
      expect(draft.architecture.links.length, starter.worker == null ? 0 : 1);
      expect(
          draft.architecture.deployments.length,
          starter.kafka
              ? 2
              : starter.transports.isEmpty
                  ? 0
                  : 1);
      final current = starter.create(BlueprintDocument(
        schemaVersion: ModuleInstanceSpec.schemaVersion,
        project: source.project,
      ));
      final roundTrip = const BlueprintCodec().decode(
        const BlueprintCodec().encode(current),
      );
      expect(roundTrip.schemaVersion,
          starter.userData ? '1.2.0' : ModuleInstanceSpec.schemaVersion);
      expect(roundTrip.architecture.toJson(), draft.architecture.toJson());
      expect(ServiceAssemblyPlan.resolve(roundTrip).valid, isTrue);
    });
  }

  test('三个协作和网关起点支持重复编辑，保留稳定关系和存储归属', () {
    for (final starter in [
      RuntimeStarter.workspace,
      RuntimeStarter.sharedContent,
      RuntimeStarter.browserGateway,
    ]) {
      final initial = starter.create(source);
      final graph = initial.architecture;
      final edited = starter.customize(initial,
          entryName: '入口', workerName: '接收端', listeners: {'tcp'});
      expect(edited.architecture.roles.map((role) => role.name), ['入口', '接收端']);
      expect(
          edited.architecture.endpoints.single.attributes['transport'], 'tcp');
      expect(edited.architecture.links.single.toJson(),
          graph.links.single.toJson());
      expect(edited.architecture.dataDomains.map((d) => d.toJson()),
          graph.dataDomains.map((d) => d.toJson()));
      final restored = starter.customize(edited,
          entryName: '再次编辑', listeners: starter.transports.toSet());
      expect(restored.architecture.endpoints.map((e) => e.id),
          unorderedEquals(graph.endpoints.map((e) => e.id)));
      expect(ServiceAssemblyPlan.resolve(restored).valid, isTrue);
      expect(() => starter.customize(initial, entryName: '入口', listeners: {}),
          throwsA(isA<ProjectGenerationException>()));
      expect(graph.roles.first.name, '接入服务');
    }
  });

  test('本地双缓存具有可独立配置的容量和稳定实例标识', () {
    final draft = RuntimeStarter.localCaches.create(source);
    const path = '${serviceLocalCacheParameterPrefix}maxEntries';
    final preview = const LocalCacheBatchEdit().preview(
      draft,
      [RuntimeStarter.fastCacheId],
      {path: 64},
    );
    final plan = ServiceAssemblyPlan.resolve(preview.accept(draft));
    expect(plan.valid, isTrue);
    expect(plan.network, isFalse);
    expect({
      for (final item in plan.localCacheModules)
        item.spec.id: item.configuration[path]!.value,
    }, {
      RuntimeStarter.fastCacheId: 64,
      RuntimeStarter.referenceCacheId: 2048
    });
    expect(preview.instances[RuntimeStarter.fastCacheId]!.before[path]!.value,
        128);
  });

  test('scope-specific invalid and unknown values only mark the owning service',
      () {
    final draft = RuntimeStarter.cooperative.create(source);
    final owner = draft.architecture.roles.first.id;
    final other = draft.architecture.roles.last.id;
    final json = draft.toJson();
    json['configuration'] = [
      for (final path in [
        'runtime.nonexistent',
        serviceRuntimeParameters.first.path
      ])
        {
          'path': path,
          'scope': 'role',
          'scopeRef': owner,
          'type': 'string',
          'value': 'invalid',
          'source': 'test',
        },
    ];
    final edited = BlueprintDocument.fromJson(json);
    final diagnostics = ServiceAssemblyPlan.resolve(edited)
        .diagnostics
        .where((issue) => issue.code == 'SERVICE-CONFIG-01');
    expect(diagnostics, hasLength(2));
    expect(
        diagnostics.every((issue) => issue.relatedIds.contains(owner)), isTrue);
    expect(
        diagnostics.any((issue) => issue.relatedIds.contains(other)), isFalse);
  });

  test(
      'planning dependencies and wire settings round-trip and block runtime assembly',
      () {
    const edit = ArchitectureDependencyEditing();
    final runnable = RuntimeStarter.custom.create(source);
    final withDb = edit.add(runnable, ArchitectureDependency.mongo);
    final db = withDb.architecture.components.single.id;
    final linked =
        edit.connect(withDb, runnable.architecture.roles.single.id, db);
    final link = linked.architecture.links.single;
    final updated = edit.update(linked, link.id, 'Mongo wire', '文档读写');
    final imported = BlueprintDocument.fromJson(updated.toJson());
    expect(imported.architecture.links.single.attributes['setting'], '文档读写');
    expect(ServiceAssemblyPlan.resolve(imported).valid, isFalse);
    final removed = edit.remove(imported, db);
    expect(removed.architecture.links, isEmpty);
    expect(ServiceAssemblyPlan.resolve(removed).valid, isTrue);
  });
}
