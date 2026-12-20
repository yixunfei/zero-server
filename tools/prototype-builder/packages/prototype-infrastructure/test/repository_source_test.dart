import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

/// 捕获写入边界，路径拒绝不能依靠目标内碰巧存在同名文件。
class _PathCaptureWriter implements ProjectWriterPort {
  int calls = 0;
  @override
  Future<ProjectWriteReport> write(
      String outputDirectory, GeneratedProject project) async {
    calls++;
    return ProjectWriteReport(outputDirectory: outputDirectory);
  }
}

class _GrowingSourceFile implements File {
  final File delegate;
  var bytesRead = 0;

  _GrowingSourceFile(this.delegate);

  @override
  String get path => delegate.path;

  @override
  Future<String> resolveSymbolicLinks() => delegate.resolveSymbolicLinks();

  @override
  Future<int> length() => delegate.length();

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) =>
      delegate.open(mode: mode);

  Future<void> _grow() => delegate.writeAsBytes(
        Uint8List(2 * 1024 * 1024 + 64),
        mode: FileMode.append,
      );

  @override
  Future<Uint8List> readAsBytes() async {
    await _grow();
    final bytes = await delegate.readAsBytes();
    bytesRead += bytes.length;
    return bytes;
  }

  @override
  Stream<List<int>> openRead([int? start, int? end]) async* {
    await _grow();
    await for (final bytes in delegate.openRead(start, end)) {
      bytesRead += bytes.length;
      yield bytes;
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 创建最小仓库夹具，来源版本与工作树改动都可独立控制。
Future<Directory> _repository() async {
  final root = await Directory.systemTemp.createTemp('zero-source-test-');
  Future<void> put(String name, String contents) async {
    final file = File('${root.path}/$name');
    await file.parent.create(recursive: true);
    await file.writeAsString(contents);
  }

  await put(
      'pom.xml',
      '<project><groupId>group.zn.zero</groupId>'
          '<artifactId>zero-server</artifactId><version>0.1.2-SNAPSHOT</version></project>');
  await put('LICENSE', 'MIT fixture');
  for (final parent in ['zero-parent', 'zero-bom']) {
    await put('$parent/pom.xml', '<project/>');
  }
  for (final module in roomRepositoryModules) {
    final dependencies = module.dependencies
        .map((dependency) =>
            '<dependency><groupId>group.zn.zero</groupId><artifactId>$dependency</artifactId></dependency>')
        .join();
    await put(
        '${module.id}/pom.xml',
        '<project><parent><groupId>group.zn.zero</groupId>'
            '<artifactId>zero-parent</artifactId><version>0.1.2-SNAPSHOT</version></parent>'
            '<artifactId>${module.id}</artifactId><dependencies>$dependencies</dependencies></project>');
    await put('${module.id}/src/main/java/Fixture.java',
        '// ${module.id}\r\nclass Fixture {}\r\n');
    await put('${module.id}/target/secret.txt', 'not a source');
  }
  return root;
}

void main() {
  late Directory root;
  setUp(() async {
    root = await _repository();
  });
  tearDown(() async {
    await root.delete(recursive: true);
  });

  test('rejects source aliases and aliased ancestors before writer', () async {
    final aliases = await Directory.systemTemp.createTemp('zero-path-alias-');
    final alias = Link(path.join(aliases.path, 'source'));
    final ancestor = Link(path.join(aliases.path, 'ancestor'));
    try {
      await alias.create(root.path);
      await ancestor.create(root.parent.path);
      final writer = _PathCaptureWriter();
      final service = RepositoryGenerationService(writer: writer);
      final blueprint = const RoomLifecycleRequirementUseCase().addTo(
          const BlueprintDocument(
              project: ProjectSpec(id: 'isolation', name: 'Isolation')));
      for (final pair in [
        [alias.path, root.path],
        [alias.path, root.parent.path],
        [root.path, alias.path],
        [root.path, ancestor.path],
        [root.path, root.path],
        [root.path, root.parent.path],
      ]) {
        await expectLater(
            service.generate(
                repositoryRoot: pair[0],
                outputDirectory: pair[1],
                blueprint: blueprint,
                catalog: builtInCatalog()),
            throwsA(isA<ProjectGenerationException>()));
      }
      expect(writer.calls, 0);
      expect(
          await Directory(path.join(root.path, '.prototype-builder')).exists(),
          isFalse);
    } finally {
      if (await alias.exists()) await alias.delete();
      if (await ancestor.exists()) await ancestor.delete();
      await aliases.delete();
    }
  });

  test('unresolvable output alias fails without creating or writing', () async {
    final alias = Link(path.join(root.path, 'dangling'));
    await alias.create(path.join(root.path, 'absent'));
    try {
      final writer = _PathCaptureWriter();
      await expectLater(
          RepositoryGenerationService(writer: writer).generate(
              repositoryRoot: root.path,
              outputDirectory: path.join(alias.path, 'new', 'project'),
              blueprint: const RoomLifecycleRequirementUseCase().addTo(
                  const BlueprintDocument(
                      project:
                          ProjectSpec(id: 'isolation', name: 'Isolation'))),
              catalog: builtInCatalog()),
          throwsA(isA<FileSystemException>()));
      expect(writer.calls, 0);
      expect(await Directory(path.join(root.path, 'absent')).exists(), isFalse);
    } finally {
      await alias.delete();
    }
  });

  test('external alias with missing parents generates and protects user files',
      () async {
    final external =
        await Directory.systemTemp.createTemp('zero-path-external-');
    final alias = Link(path.join(root.path, 'external'));
    try {
      await alias.create(external.path);
      final output = path.join(alias.path, 'missing', 'project');
      final blueprint = const RoomLifecycleRequirementUseCase().addTo(
          const BlueprintDocument(
              project: ProjectSpec(id: 'isolation', name: 'Isolation')));
      final service = RepositoryGenerationService();
      Future<ProjectWriteReport> generate() => service.generate(
          repositoryRoot: root.path,
          outputDirectory: output,
          blueprint: blueprint,
          catalog: builtInCatalog());
      await generate();
      final user = File(path.join(output, 'UserOwned.txt'));
      await user.writeAsString('preserve user extension');
      await generate();
      expect(await user.readAsString(), 'preserve user extension');
      final managed = File(path.join(output, 'pom.xml'));
      await managed.writeAsString('user edited managed file');
      await expectLater(generate(), throwsA(isA<ProjectGenerationException>()));
      expect(await managed.readAsString(), 'user edited managed file');
      expect(await user.readAsString(), 'preserve user extension');
    } finally {
      if (await alias.exists()) await alias.delete();
      await external.delete(recursive: true);
    }
  });

  test('captures only the dependency closure and exact working-tree bytes',
      () async {
    const loader = RepositorySourceLoader();
    final first = await loader.load(root.path);
    final second = await loader.load(root.path);
    expect(first.manifest, second.manifest);
    expect(first.modules.map((module) => module.id),
        ['zero-core', 'zero-actor', 'zero-room']);
    expect(first.files.any((file) => file.path.contains('target/')), isFalse);
    final report = jsonDecode(first.manifest) as Map<String, dynamic>;
    for (final record in report['files'] as List) {
      final bytes =
          await File('${root.path}/${record['sourcePath']}').readAsBytes();
      expect(record['sha256'], sha256.convert(bytes).toString());
    }
    expect(first.manifest, isNot(contains(root.path)));
    await File('${root.path}/zero-room/src/main/java/Fixture.java')
        .writeAsString('// changed');
    expect((await loader.load(root.path)).manifest, isNot(first.manifest));
  });

  test('caps actual repository bytes when a source grows before reading',
      () async {
    final license = File(path.join(root.path, 'LICENSE'));
    final growing = _GrowingSourceFile(license);
    final realFileSystem = Zone.current;
    await expectLater(
      IOOverrides.runZoned(
        () => const RepositorySourceLoader().load(root.path),
        createFile: (name) => path.equals(name, license.path)
            ? growing
            : realFileSystem.run(() => File(name)),
        fseGetType: (name, followLinks) => realFileSystem
            .run(() => FileSystemEntity.type(name, followLinks: followLinks)),
      ),
      throwsA(isA<ProjectGenerationException>()
          .having((failure) => failure.message, 'message', contains('文件大小'))),
    );
    expect(growing.bytesRead, 2 * 1024 * 1024 + 1);
    expect(await license.length(), greaterThan(growing.bytesRead));
    await license.rename(path.join(root.path, 'released-license'));
  });

  test(
      'rejects dependency drift and missing source instead of emitting a partial project',
      () async {
    await File('${root.path}/zero-room/pom.xml').writeAsString('<project/>');
    await expectLater(const RepositorySourceLoader().load(root.path),
        throwsA(isA<ProjectGenerationException>()));
  });

  test('rejects dependency cycles and path-like module identifiers', () async {
    for (final modules in [
      const [
        RepositoryModule('zero-room', ['zero-core']),
        RepositoryModule('zero-core', ['zero-room'])
      ],
      const [RepositoryModule('../zero-room', [])],
    ]) {
      await expectLater(
          RepositorySourceLoader(modules: modules).load(root.path),
          throwsA(isA<ProjectGenerationException>()));
    }
  });

  test('new resource directories require an explicit generation rule',
      () async {
    await Directory('${root.path}/zero-room/src/main/resources').create();
    await expectLater(const RepositorySourceLoader().load(root.path),
        throwsA(isA<ProjectGenerationException>()));
  });

  test(
      'external dependencies require exact reviewed coordinates and parent version',
      () async {
    const dependency =
        RepositoryDependency('example', 'driver', '1.2.3', 'driver.version');
    const loader = RepositorySourceLoader(modules: [
      RepositoryModule('zero-core', []),
      RepositoryModule('zero-actor', ['zero-core']),
      RepositoryModule('zero-room', ['zero-actor'],
          externalDependencies: [dependency]),
    ]);
    final parent = File('${root.path}/zero-parent/pom.xml');
    await parent.writeAsString(
        '<project><properties><driver.version>1.2.3</driver.version></properties></project>');
    final pom = File('${root.path}/zero-room/pom.xml');
    await pom.writeAsString((await pom.readAsString()).replaceFirst(
        '</dependencies>',
        r'<dependency><groupId>example</groupId><artifactId>driver</artifactId><version>${driver.version}</version></dependency></dependencies>'));
    expect((await loader.load(root.path)).externalDependencies.single.version,
        '1.2.3');
    await parent.writeAsString(
        '<project><properties><driver.version>1.2.4</driver.version></properties></project>');
    await expectLater(
        loader.load(root.path), throwsA(isA<ProjectGenerationException>()));
  });

  test('optional dependencies must match the selected source exactly',
      () async {
    const loader = RepositorySourceLoader(modules: [
      ...roomRepositoryModules,
      protocolRepositoryModule,
    ]);
    final module = Directory('${root.path}/zero-protocol');
    final java = Directory('${module.path}/src/main/java');
    await java.create(recursive: true);
    await File('${java.path}/Example.java').writeAsString('class Example {}');
    final pom = File('${module.path}/pom.xml');
    final core = await File('${root.path}/zero-actor/pom.xml').readAsString();
    final parent = File('${root.path}/zero-parent/pom.xml');
    await parent.writeAsString(
        '<project><properties><jna.version>5.19.1</jna.version></properties></project>');
    for (final flag in [
      '',
      '<optional>false</optional>',
      '<optional>true</optional>'
    ]) {
      await pom.writeAsString(
          core.replaceFirst('zero-actor', 'zero-protocol').replaceFirst(
              '</dependencies>',
              r'<dependency><groupId>net.java.dev.jna</groupId><artifactId>jna</artifactId>'
                  r'<version>${jna.version}</version>'
                  '$flag</dependency></dependencies>'));
      final result = loader.load(root.path, selected: ['zero-protocol']);
      if (flag == '<optional>true</optional>') {
        expect((await result).externalDependencies.single.optional, isTrue);
      } else {
        await expectLater(result, throwsA(isA<ProjectGenerationException>()));
      }
    }
    expect((await loader.load(root.path)).externalDependencies, isEmpty);
  });

  test(
      'repository rendering calls zero-room and owns every emitted source file',
      () async {
    final snapshot = await const RepositorySourceLoader().load(root.path);
    final blueprint = const RoomLifecycleRequirementUseCase().addTo(
        const BlueprintDocument(
            project: ProjectSpec(id: 'repo', name: 'Repo')));
    final catalog = builtInCatalog();
    final plan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: blueprint, catalog: catalog));
    final project = RepositoryProjectRenderer(
            snapshot: snapshot, recipe: const FirstBatchProjectRenderer())
        .render(blueprint, plan, catalog);
    final files = {for (final file in project.files) file.path: file};
    expect(files['src/main/java/group/zn/zero/prototype/Room.java']!.contents,
        contains('completed(backend.settle'));
    expect(
        files['pom.xml']!.contents, contains('vendor/zero-room/src/main/java'));
    expect(files['pom.xml']!.contents, isNot(contains('net.java.dev.jna')));
    final ownership =
        jsonDecode(files['reports/file-ownership.json']!.contents);
    expect(
        (ownership['files'] as List).map((file) => file['path']).toSet(),
        files.keys
            .where((name) => name != 'reports/file-ownership.json')
            .toSet());
    final output = await Directory.systemTemp.createTemp('zero-source-output-');
    addTearDown(() => output.delete(recursive: true));
    final writer = SafeProjectWriter();
    await writer.write(output.path, project);
    await File('${output.path}/vendor/zero-room/src/main/java/Fixture.java')
        .writeAsString('// user edit');
    await expectLater(writer.write(output.path, project),
        throwsA(isA<ProjectGenerationException>()));
  });

  test('JSON data renderer vendors CRUD API and declares the runtime contract',
      () async {
    final repository = Directory.current.parent.parent.parent.parent;
    final snapshot = await const RepositorySourceLoader(
      modules: jsonDataRepositoryModules,
    ).load(repository.path, selected: const ['zero-data-json']);
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'json-domain', name: 'JSON domain'),
      architecture: const ArchitectureBlueprint(
        regions: [
          BlueprintObject(
            id: 'region.local',
            kind: 'region',
            name: 'Local',
            scope: ScopeKind.realm,
          ),
        ],
        components: [
          BlueprintObject(
            id: 'component.memory',
            kind: 'component',
            name: 'Memory',
            scope: ScopeKind.component,
            attributes: {'runtime': 'embedded', 'health': 'in-process'},
          ),
        ],
        dataDomains: [
          BlueprintObject(
            id: 'data.players',
            kind: 'dataDomain',
            name: 'Players',
            scope: ScopeKind.dataDomain,
            attributes: {
              'store': 'json',
              'provider': 'json.memory',
              'generationMode': 'runtime',
              'implementationRef': 'zero-data-json',
              'componentRef': 'component.memory',
              'regionScope': 'global',
              'regions': ['region.local'],
              'writeRegion': 'region.local',
            },
          ),
        ],
      ),
    );
    final catalog = builtInCatalog();
    final plan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: blueprint, catalog: catalog));
    final project = JsonDataDomainProjectRenderer(snapshot)
        .render(blueprint, plan, catalog);
    final files = {for (final item in project.files) item.path: item.contents};
    expect(project.profileId, genericJsonDataProfileId);
    expect(
        files.keys,
        contains(
            'vendor/zero-data-json/src/main/java/group/zn/zero/data/json/JsonDocumentApi.java'));
    expect(
        files['src/main/java/group/zn/zero/prototype/JsonDocumentService.java'],
        contains('BoundedDocumentMemoryStore'));
    expect(files['configuration/data-domains.json'], contains('data.players'));
    expect(files['reports/file-ownership.json'],
        contains('data-domain-implementation.json'));
    expect(
        files.values.any((value) => value.contains(repository.path)), isFalse);
  });

  test(
      'PostgreSQL JSON renderer vendors the reviewed driver closure and secrets',
      () async {
    final repository = Directory.current.parent.parent.parent.parent;
    final snapshot = await const RepositorySourceLoader(
      modules: postgresqlDataRepositoryModules,
    ).load(repository.path,
        selected: const ['zero-data-json', 'zero-data-postgresql']);
    final blueprint = BlueprintDocument(
      project:
          const ProjectSpec(id: 'postgres-domain', name: 'Postgres domain'),
      architecture: const ArchitectureBlueprint(
        regions: [
          BlueprintObject(
            id: 'region.local',
            kind: 'region',
            name: 'Local',
            scope: ScopeKind.realm,
          ),
        ],
        components: [
          BlueprintObject(
            id: 'component.database',
            kind: 'component',
            name: 'PostgreSQL',
            scope: ScopeKind.component,
            attributes: {'runtime': 'external', 'health': 'tcp'},
          ),
        ],
        dataDomains: [
          BlueprintObject(
            id: 'data.players',
            kind: 'dataDomain',
            name: 'Players',
            scope: ScopeKind.dataDomain,
            attributes: {
              'store': 'PostgreSQL',
              'provider': 'postgresql.primary',
              'generationMode': 'runtime',
              'implementationRef': 'zero-data-postgresql',
              'componentRef': 'component.database',
              'regionScope': 'global',
              'regions': ['region.local'],
              'writeRegion': 'region.local',
            },
          ),
        ],
      ),
    );
    final catalog = builtInCatalog();
    final plan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: blueprint, catalog: catalog));
    final project = PostgresqlDataDomainProjectRenderer(snapshot)
        .render(blueprint, plan, catalog);
    final files = {for (final item in project.files) item.path: item.contents};
    expect(project.profileId, genericPostgresqlDataProfileId);
    expect(files['pom.xml'], contains('<artifactId>HikariCP</artifactId>'));
    expect(files['pom.xml'], contains('<artifactId>postgresql</artifactId>'));
    expect(
        files.keys,
        contains(
            'vendor/zero-data-postgresql/src/main/java/group/zn/zero/data/postgresql/PostgresqlDriverEnvelopeStore.java'));
    expect(files['configuration/data-domains.json'],
        contains('ZERO_POSTGRES_PASSWORD'));
    expect(files['configuration/data-domains.json'],
        isNot(contains('password" : "')));
    expect(
        files[
            'src/main/java/group/zn/zero/prototype/PostgresqlJsonDocumentService.java'],
        contains('PostgresqlPool.create'));
    expect(files['reports/data-domain-implementation.json'],
        contains('postgresql-bytea-envelope'));
  });

  test('Mongo JSON renderer excludes wallet code and keeps runtime secrets out',
      () async {
    final repository = Directory.current.parent.parent.parent.parent;
    final snapshot = await const RepositorySourceLoader(
      modules: mongoDataRepositoryModules,
    ).load(repository.path, selected: const ['zero-data-mongo']);
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'mongo-domain', name: 'Mongo domain'),
      architecture: const ArchitectureBlueprint(
        regions: [
          BlueprintObject(
            id: 'region.local',
            kind: 'region',
            name: 'Local',
            scope: ScopeKind.realm,
          ),
        ],
        components: [
          BlueprintObject(
            id: 'component.mongo',
            kind: 'component',
            name: 'MongoDB',
            scope: ScopeKind.component,
            attributes: {'runtime': 'external', 'health': 'tcp'},
          ),
        ],
        dataDomains: [
          BlueprintObject(
            id: 'data.players',
            kind: 'dataDomain',
            name: 'Players',
            scope: ScopeKind.dataDomain,
            attributes: {
              'store': 'MongoDB',
              'provider': 'mongo.primary',
              'generationMode': 'runtime',
              'implementationRef': 'zero-data-mongo',
              'componentRef': 'component.mongo',
              'regionScope': 'global',
              'regions': ['region.local'],
              'writeRegion': 'region.local',
            },
          ),
        ],
      ),
    );
    final catalog = builtInCatalog();
    final plan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: blueprint, catalog: catalog));
    final project = MongoDataDomainProjectRenderer(snapshot)
        .render(blueprint, plan, catalog);
    final files = {for (final item in project.files) item.path: item.contents};
    expect(project.profileId, genericMongoDataProfileId);
    expect(files['pom.xml'],
        contains('<artifactId>mongodb-driver-sync</artifactId>'));
    expect(files['pom.xml'], isNot(contains('zero-game-persistence')));
    expect(files.keys,
        isNot(contains(startsWith('vendor/zero-game-persistence/'))));
    expect(files.keys, isNot(contains(contains('/mongo/wallet/'))));
    expect(
        files['configuration/data-domains.json'], contains('ZERO_MONGO_URI'));
    expect(files['configuration/data-domains.json'],
        isNot(contains('mongodb://')));
    expect(
        files[
            'src/main/java/group/zn/zero/prototype/MongoJsonDocumentService.java'],
        contains('client.close()'));
    expect(files['reports/data-domain-implementation.json'],
        contains('mongo-bson-envelope'));
    expect(snapshot.manifest, isNot(contains('excludedSourceSubtrees')));
    expect(snapshot.manifest, isNot(contains('excludedDependencies')));
    expect(snapshot.modules.map((m) => m.id),
        isNot(contains('zero-game-persistence-mongo')));
    expect(snapshot.modules.map((m) => m.id), isNot(contains('zero-player')));
  });

  test('Redis JSON renderer vendors the reviewed driver closure and secrets',
      () async {
    final repository = Directory.current.parent.parent.parent.parent;
    final snapshot = await const RepositorySourceLoader(
      modules: redisDataRepositoryModules,
    ).load(repository.path,
        selected: const ['zero-data-json', 'zero-data-redis']);
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'redis-domain', name: 'Redis domain'),
      architecture: const ArchitectureBlueprint(
        regions: [
          BlueprintObject(
            id: 'region.local',
            kind: 'region',
            name: 'Local',
            scope: ScopeKind.realm,
          ),
        ],
        components: [
          BlueprintObject(
            id: 'component.redis',
            kind: 'component',
            name: 'Redis',
            scope: ScopeKind.component,
            attributes: {'runtime': 'external', 'health': 'tcp'},
          ),
        ],
        dataDomains: [
          BlueprintObject(
            id: 'data.players',
            kind: 'dataDomain',
            name: 'Players',
            scope: ScopeKind.dataDomain,
            attributes: {
              'store': 'Redis',
              'provider': 'redis.primary',
              'generationMode': 'runtime',
              'implementationRef': 'zero-data-redis',
              'componentRef': 'component.redis',
              'regionScope': 'global',
              'regions': ['region.local'],
              'writeRegion': 'region.local',
            },
          ),
        ],
      ),
    );
    final catalog = builtInCatalog();
    final plan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: blueprint, catalog: catalog));
    final project = RedisDataDomainProjectRenderer(snapshot)
        .render(blueprint, plan, catalog);
    final files = {for (final item in project.files) item.path: item.contents};
    expect(project.profileId, genericRedisDataProfileId);
    expect(files['pom.xml'], contains('<artifactId>jedis</artifactId>'));
    expect(files['pom.xml'], contains('<artifactId>slf4j-simple</artifactId>'));
    expect(files['src/main/resources/simplelogger.properties'],
        contains('org.slf4j.simpleLogger.logFile=System.err'));
    expect(files['reports/data-domain-implementation.json'],
        contains('org.slf4j:slf4j-simple'));
    expect(files['pom.xml'], contains('vendor/zero-data-redis/src/main/java'));
    expect(files['pom.xml'], contains('vendor/zero-data-json/src/main/java'));
    expect(
        files['configuration/data-domains.json'], contains('ZERO_REDIS_URI'));
    expect(
        files['configuration/data-domains.json'], isNot(contains('redis://')));
    expect(
        files[
            'src/main/java/group/zn/zero/prototype/RedisJsonDocumentService.java'],
        contains('RedisDriverEnvelopeStore'));
    expect(files['reports/data-domain-implementation.json'],
        contains('persistent-no-ttl'));
    expect(
        files.values.any((value) => value.contains(repository.path)), isFalse);
  });
}
