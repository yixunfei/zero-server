import 'dart:io';

import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late JsonFileBlueprintStore store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('prototype-builder-store-');
    store = JsonFileBlueprintStore(root: root);
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('saves and loads a versioned blueprint', () async {
    const blueprint = BlueprintDocument(
      project: ProjectSpec(id: 'demo', name: 'Demo'),
    );
    await store.save(blueprint);
    final loaded = await store.load('demo');
    expect(loaded?.project.name, 'Demo');
    expect(await File('${root.path}/blueprints/demo.json').exists(), isTrue);
  });

  test('persists drafts with unresolved architecture questions', () async {
    const blueprint = BlueprintDocument(
      project: ProjectSpec(id: 'draft', name: 'Draft'),
      requirements: RequirementGraph(
        nodes: [RequirementNode(id: 'need.owner', description: 'owner 待确认')],
      ),
    );
    await store.save(blueprint);
    expect((await store.load('draft'))?.requirements.nodes, hasLength(1));
  });

  test('schema upgrade keeps the previous draft bytes after later saves', () async {
    const project = ProjectSpec(id: 'demo', name: 'Demo');
    await store.save(const BlueprintDocument(project: project));
    final file = File('${root.path}/blueprints/demo.json');
    final legacy = await file.readAsBytes();
    const upgraded = BlueprintDocument(
        project: project, schemaVersion: ModuleInstanceSpec.schemaVersion);
    await store.save(upgraded);
    await store.save(upgraded);
    final backups = await file.parent
        .list(followLinks: false)
        .where((entry) => entry.path.contains('demo.json.backup.'))
        .toList();
    expect(backups, hasLength(1));
    expect(await File(backups.single.path).readAsBytes(), legacy);
    expect((await store.load('demo'))!.schemaVersion, '2.0.0');
    expect((await store.listDrafts()).single.id, 'demo');
  });

  test('rejects unsafe ids before writing', () async {
    const blueprint = BlueprintDocument(
      project: ProjectSpec(id: '../escape', name: 'Unsafe'),
    );
    expect(
      () => store.save(blueprint),
      throwsA(isA<BlueprintStoreException>()),
    );
  });

  test('protects non-blueprint user files', () async {
    final file = File('${root.path}/blueprints/demo.json');
    await file.parent.create(recursive: true);
    await file.writeAsString('user-owned');
    const blueprint = BlueprintDocument(
      project: ProjectSpec(id: 'demo', name: 'Demo'),
    );
    expect(
      () => store.save(blueprint),
      throwsA(isA<BlueprintStoreException>()),
    );
    expect(await file.readAsString(), 'user-owned');
  });

  test('rejects a blueprint with an absolute local source', () async {
    const blueprint = BlueprintDocument(
      project: ProjectSpec(id: 'demo', name: 'Demo'),
      artifacts: [
        ArtifactSource(
          kind: SourceKind.local,
          id: 'local',
          version: '0.1.0',
          digest: 'sha256:test',
          license: 'MIT',
          relativeRoot: r'C:\work\provider',
        ),
      ],
    );
    expect(
      () => store.save(blueprint),
      throwsA(isA<BlueprintStoreException>()),
    );
  });

  test('rejects sensitive imported values without changing the saved draft',
      () async {
    const safe = BlueprintDocument(
      project: ProjectSpec(id: 'demo', name: '已保存的安全草稿'),
    );
    await store.save(safe);
    final file = File('${root.path}/blueprints/demo.json');
    final before = await file.readAsBytes();
    const unsafe = BlueprintDocument(
      project: ProjectSpec(id: 'demo', name: '不得保存'),
      configuration: [
        ConfigValue(
          path: 'auth.credential',
          type: 'string',
          value: 'never-save-this-sentinel',
          source: 'user',
          scope: ScopeKind.project,
          sensitive: true,
        ),
      ],
    );
    await expectLater(
        store.save(unsafe), throwsA(isA<BlueprintSchemaException>()));
    expect(await file.readAsBytes(), before);
    expect(await file.parent.list().length, 1);
    expect((await store.load('demo'))?.project.name, safe.project.name);
  });

  test('rejects credential URLs before creating storage directories', () async {
    final untouched = Directory('${root.path}/untouched');
    final isolated = JsonFileBlueprintStore(root: untouched);
    const unsafe = BlueprintDocument(
      project: ProjectSpec(id: 'demo', name: '不得保存'),
      repositories: [
        RepositorySpec(
          id: 'unsafe',
          url: 'https://repo.invalid?token=never-save-this-sentinel',
        ),
      ],
    );
    await expectLater(
        isolated.save(unsafe), throwsA(isA<BlueprintSchemaException>()));
    expect(await untouched.exists(), isFalse);
  });
}
