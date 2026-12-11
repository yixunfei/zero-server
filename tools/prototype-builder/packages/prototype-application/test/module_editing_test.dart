import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

const _owner = 'role.service1';
const _capacity = 'runtime.cache.local.maxEntries';
const _editing = ModuleEditing();
const _ports = ArchitecturePortEditing();

BlueprintDocument _resourceLink(BlueprintDocument document,
    {required String module, String source = _owner}) {
  for (final command in <PortEdit>[
    AddArchitecturePort(ArchitecturePort(
        id: 'out.$module',
        name: 'Consume',
        ownerRef: source,
        direction: PortDirection.consume)),
    AddArchitecturePort(ArchitecturePort(
        id: 'in.$module',
        name: 'Provide',
        ownerRef: module,
        direction: PortDirection.provide)),
    SaveArchitecturePortLink('link.$module',
        name: 'Borrow cache',
        sourcePortRef: 'out.$module',
        targetPortRef: 'in.$module',
        interaction: PortInteraction.resourceAccess),
  ]) {
    document = _ports.apply(document, command, base: document);
  }
  return document;
}

BlueprintDocument _legacy({bool cache = false}) {
  const services = ServiceDesignEditing();
  final source = services.add(
      BlueprintDocument(
        project: const ProjectSpec(id: 'cache-test', name: 'Cache Test'),
        extensions: {
          RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson(),
        },
      ),
      ServiceRuntimeLocation.local);
  if (!cache) return source;
  final json = services
      .configureLocalCache(source, roleId: _owner, enabled: true)
      .toJson();
  json['configuration'] = [
    const ConfigValue(
      path: _capacity,
      type: 'int',
      value: 8,
      unit: '条',
      source: 'v1-author',
      scope: ScopeKind.role,
      scopeRef: _owner,
    ).toJson(),
  ];
  return BlueprintDocument.fromJson(json);
}

void main() {
  test('在线服务可独立装配进程内执行域、配置、日志和指标', () {
    const services = ServiceDesignEditing();
    var draft = services.add(
      BlueprintDocument(
        schemaVersion: ModuleInstanceSpec.schemaVersion,
        project: const ProjectSpec(id: 'online-modules', name: 'Online modules'),
        extensions: {
          RuntimeBoundary.extensionKey: RuntimeBoundary.serverOnly().toJson(),
        },
      ),
      ServiceRuntimeLocation.server,
    );
    draft = services.placeInProcess(draft, roleId: _owner, processId: 'process.main');
    draft = services.configureEndpoint(draft, roleId: _owner,
        transport: 'tcp', enabled: true, security: ServiceEndpointSecurity.plaintext);
    for (final command in const [
      AddLocalActorModule('actor', ownerRef: _owner, name: 'Actor'),
      AddStartupConfigModule('config', ownerRef: _owner, name: 'Config'),
      AddLocalLogModule('log', ownerRef: _owner, name: 'Log'),
      AddLocalMetricsModule('metrics', ownerRef: _owner, name: 'Metrics'),
    ]) {
      draft = _editing.apply(draft, command, base: draft);
    }
    final plan = ServiceAssemblyPlan.resolve(draft);
    expect(plan.diagnostics.where((diagnostic) => diagnostic.blocking)
        .map((diagnostic) => diagnostic.explanation), isEmpty);
    expect(plan.localActorModules.single.spec.ownerRef, _owner);
    expect(plan.startupConfigModules.single.materialKey, 'config.config.propertiesFile');
    expect(plan.localLogModules.single.spec.ownerRef, _owner);
    expect(plan.localMetricsModules.single.spec.ownerRef, _owner);
  });

  test('startup properties config exposes only its material key and local budget', () {
    const key = 'runtime.configuration.properties.maxFileBytes';
    const id = 'cfg.runtime.a';
    const codec = BlueprintCodec();
    final plain = _editing.previewMigration(_legacy()).upgraded!;
    expect(ServiceAssemblyPlan.resolve(plain).startupConfigModules, isEmpty);
    var draft = _editing.apply(plain,
        const AddStartupConfigModule(id, ownerRef: _owner, name: 'Config'), base: plain);
    expect(() => _editing.apply(draft, ConfigureModule(id, {key: 1048577}), base: draft), throwsFormatException);
    draft = _editing.apply(draft, ConfigureModule(id, {key: 1024}), base: draft);
    final plan = ServiceAssemblyPlan.resolve(codec.decode(codec.encode(draft)));
    expect(plan.diagnostics, isEmpty);
    expect(plan.startupConfigModules.single.materialKey, 'cfg.runtime.a.config.propertiesFile');
    expect(plan.startupConfigModules.single.configuration[key]!.value, 1024);
  });

  test('CSV startup tables require an explicit schema and retain the module budget', () {
    const key = 'runtime.configuration.csv.maxFileBytes';
    const id = 'csv-a';
    const codec = BlueprintCodec();
    final plain = _editing.previewMigration(_legacy()).upgraded!;
    expect(ServiceAssemblyPlan.resolve(plain).csvConfigModules, isEmpty);
    var draft = _editing.apply(plain,
        const AddCsvConfigModule(id, ownerRef: _owner, name: 'CSV tables'), base: plain);
    expect(ServiceAssemblyPlan.resolve(draft).valid, isFalse);
    final schema = ConfigCsvSchema.parse(
      '{"tables":[{"name":"entry","file":"entry.csv","primary":"key","fields":[{"name":"key","type":"int32"}]}]}');
    const schemaEditing = ServiceCsvSchemaEditing();
    expect(() => schemaEditing.apply(draft, schema, base: plain), throwsFormatException);
    draft = schemaEditing.apply(draft, schema, base: draft);
    expect(() => _editing.apply(draft, ConfigureModule(id, {key: 0}), base: draft), throwsFormatException);
    draft = _editing.apply(draft, ConfigureModule(id, {key: 17}), base: draft);
    final plan = ServiceAssemblyPlan.resolve(codec.decode(codec.encode(draft)));
    expect(plan.diagnostics, isEmpty, reason: plan.diagnostics.map((issue) => issue.explanation).join('; '));
    expect(plan.csvConfigModules.single.spec.ownerRef, _owner);
    expect(plan.csvConfigSchema!.tables.single.id, 'config.entry');
    expect(plan.csvConfigModules.single.configuration[key]!.value, 17);
    expect(plan.requiredModules, contains('zero-hot-update'));
    final removed = _editing.apply(draft, const RemoveModule(id), base: draft);
    expect(ServiceAssemblyPlan.resolve(removed).requiredModules, isNot(contains('zero-hot-update')));
    expect(ServiceAssemblyPlan.resolve(removed).valid, isFalse);
    expect(() => schemaEditing.apply(draft, null, base: draft), throwsFormatException);
    final cleared = schemaEditing.apply(removed, null, base: removed);
    expect(ServiceAssemblyPlan.resolve(cleared).valid, isTrue);
  });

  test('local logging is optional and preserves its independent history budget', () {
    const key = 'runtime.observability.log.recordCapacity';
    const id = 'logs-a';
    const codec = BlueprintCodec();
    final plain = _editing.previewMigration(_legacy()).upgraded!;
    expect(ServiceAssemblyPlan.resolve(plain).localLogModules, isEmpty);
    var draft = _editing.apply(plain,
        const AddLocalLogModule(id, ownerRef: _owner, name: 'Logs'), base: plain);
    expect(() => _editing.apply(draft, ConfigureModule(id, {key: 0}), base: draft), throwsFormatException);
    draft = _editing.apply(draft, ConfigureModule(id, {key: 17}), base: draft);
    final plan = ServiceAssemblyPlan.resolve(codec.decode(codec.encode(draft)));
    expect(plan.diagnostics, isEmpty);
    expect(plan.localLogModules.single.spec.ownerRef, _owner);
    expect(plan.localLogModules.single.recordCapacity.value, 17);
    expect(plan.requiredModules, contains('zero-log'));
    final removed = _editing.apply(draft, const RemoveModule(id), base: draft);
    expect(ServiceAssemblyPlan.resolve(removed).requiredModules, isNot(contains('zero-log')));
  });

  test('local metrics is optional and preserves its independent history budget', () {
    const key = 'runtime.observability.metrics.sampleCapacity';
    const id = 'metrics-a';
    const codec = BlueprintCodec();
    final plain = _editing.previewMigration(_legacy()).upgraded!;
    expect(ServiceAssemblyPlan.resolve(plain).localMetricsModules, isEmpty);
    var draft = _editing.apply(plain,
        const AddLocalMetricsModule(id, ownerRef: _owner, name: 'Metrics'), base: plain);
    expect(() => _editing.apply(draft, ConfigureModule(id, {key: 0}), base: draft), throwsFormatException);
    draft = _editing.apply(draft, ConfigureModule(id, {key: 17}), base: draft);
    final plan = ServiceAssemblyPlan.resolve(codec.decode(codec.encode(draft)));
    expect(plan.diagnostics, isEmpty);
    expect(plan.localMetricsModules.single.spec.ownerRef, _owner);
    expect(plan.localMetricsModules.single.sampleCapacity.value, 17);
    expect(plan.requiredModules, contains('zero-monitor'));
    final removed = _editing.apply(draft, const RemoveModule(id), base: draft);
    expect(ServiceAssemblyPlan.resolve(removed).requiredModules, isNot(contains('zero-monitor')));
  });

  test('periodic maintenance preserves local ownership and module interval', () {
    const prefix = 'runtime.maintenance.periodic.';
    const id = 'periodic-local';
    const codec = BlueprintCodec();
    final plain = _editing.previewMigration(_legacy()).upgraded!;
    expect(ServiceAssemblyPlan.resolve(plain).localPeriodicTaskModules, isEmpty);
    var draft = _editing.apply(plain,
        const AddLocalPeriodicTaskModule(id, ownerRef: _owner, name: 'Maintenance'), base: plain);
    expect(() => _editing.apply(draft, ConfigureModule(id, {'${prefix}intervalMillis': 9}), base: draft), throwsFormatException);
    draft = _editing.apply(draft, ConfigureModule(id, {'${prefix}intervalMillis': 20}), base: draft);
    final plan = ServiceAssemblyPlan.resolve(codec.decode(codec.encode(draft)));
    expect(plan.diagnostics, isEmpty);
    expect(plan.requiredModules, contains('zero-runtime-bootstrap'));
    expect(plan.requiredModules, isNot(contains('zero-actor')));
    expect(plan.localPeriodicTaskModules.single.spec.ownerRef, _owner);
    expect(plan.localPeriodicTaskModules.single.configuration['${prefix}intervalMillis']!.value, 20);
  });

  test('local Actor is opt-in and reports module budget with inheritance', () {
    const prefix = 'runtime.execution.actor.';
    const id = 'actor-local';
    const codec = BlueprintCodec();
    final plain = _editing.previewMigration(_legacy()).upgraded!;
    expect(ServiceAssemblyPlan.resolve(plain).localActorModules, isEmpty);
    expect(ServiceAssemblyPlan.resolve(plain).requiredModules, isNot(contains('zero-actor')));
    var draft = _editing.apply(plain,
        const AddLocalActorModule(id, ownerRef: _owner, name: 'Actor'), base: plain);
    expect(() => _editing.apply(draft, ConfigureModule(id, {'${prefix}threads': 0}), base: draft), throwsFormatException);
    final inconsistent = _editing.apply(draft, ConfigureModule(id, {
      '${prefix}maxPendingPerLane': 4, '${prefix}maxPendingTotal': 2,
    }), base: draft);
    expect(ServiceAssemblyPlan.resolve(inconsistent).diagnostics.any((issue) =>
        issue.blocking && issue.code == LocalActorModulePlan.diagnosticCode), isTrue);
    draft = _editing.apply(draft, ConfigureModule(id, {
      '${prefix}threads': 1, '${prefix}maxPendingPerLane': 2, '${prefix}maxPendingTotal': 4,
    }), base: draft);
    final plan = ServiceAssemblyPlan.resolve(codec.decode(codec.encode(draft)));
    expect(plan.diagnostics, isEmpty);
    expect(plan.requiredModules, contains('zero-actor'));
    expect(plan.localActorModules.single.configuration['${prefix}threads']!.value, 1);
    expect(plan.localActorModules.single.configuration['${prefix}threads']!.sourceChain.last, 'module:actor-local');
  });

  test('Redis drafts keep two module configurations and explicit backend ports', () {
    const dependencies = ArchitectureDependencyEditing();
    const ttl = 'runtime.cache.redis.ttlMillis';
    var draft = _editing.previewMigration(_legacy()).upgraded!;
    draft = dependencies.add(draft, ArchitectureDependency.redis);
    final backend = draft.architecture.components.single.id;
    expect(() => dependencies.configureRedisEndpoint(draft, backend, '127.0.0.1:65536'),
        throwsFormatException);
    expect(() => dependencies.configureRedisEndpoint(draft, backend, 'redis://127.0.0.1:6379'),
        throwsFormatException);
    draft = dependencies.configureRedisEndpoint(draft, backend, '127.0.0.1:6379');
    draft = _ports.apply(draft, AddArchitecturePort(ArchitecturePort(
        id: 'port.redis', name: 'Redis', ownerRef: backend, direction: PortDirection.provide)), base: draft);
    for (final (id, duration) in [('redis-a', 200), ('redis-b', 800)]) {
      draft = _editing.apply(draft, AddRedisCacheModule(id, ownerRef: _owner, name: id), base: draft);
      expect(() => _editing.apply(draft, ConfigureModule(id, {ttl: 0}), base: draft), throwsFormatException);
      draft = _editing.apply(draft, ConfigureModule(id, {ttl: duration}), base: draft);
      for (final command in <PortEdit>[
        AddArchitecturePort(ArchitecturePort(id: 'port.$id', name: 'Backend',
            ownerRef: id, direction: PortDirection.consume)),
        SaveArchitecturePortLink('link.$id', name: 'Redis backend', sourcePortRef: 'port.$id',
            targetPortRef: 'port.redis', interaction: PortInteraction.resourceAccess),
        ConfigurePortResource('link.$id', PortResourceBinding.redisCacheBackend),
      ]) {
        draft = _ports.apply(draft, command, base: draft);
      }
    }
    const codec = BlueprintCodec();
    final restored = codec.decode(codec.encode(draft));
    expect(restored.architecture.moduleInstances.map((spec) => spec.configuration[ttl]), [200, 800]);
    expect(restored.architecture.links.every((object) =>
        ArchitecturePortLink.read(object)?.resourceBinding == PortResourceBinding.redisCacheBackend), isTrue);
    expect(restored.architecture.components.single.attributes[ArchitectureDependency.redisEndpointField], '127.0.0.1:6379');
    final plan = ServiceAssemblyPlan.resolve(restored);
    expect(plan.diagnostics.map((issue) => issue.toJson()), isEmpty);
    expect(plan.redisCacheModules.map((module) => module.configuration[ttl]!.value), [200, 800]);
    expect(plan.redisCacheModules.map((module) => module.backend.id).toSet(), {backend});
    expect(plan.requiredModules, contains('zero-data-redis'));
    final detached = _ports.apply(restored,
        const ConfigurePortResource('link.redis-a', null), base: restored);
    expect(ServiceAssemblyPlan.resolve(detached).diagnostics
        .where((issue) => issue.code == 'MODULE-REDIS-CACHE-01'), hasLength(1));
  });

  test('PostgreSQL draft resolves each explicit target and rejects duplicate table ownership', () {
    const dependencies = ArchitectureDependencyEditing();
    const timeout = 'runtime.repository.postgresql.operationTimeoutMillis';
    const codec = BlueprintCodec();
    var draft = _editing.previewMigration(_legacy()).upgraded!;
    final backends = <String>[];
    for (final (id, database, deadline) in [('db-a', 'repo_a', 1200), ('db-b', 'repo_b', 2300)]) {
      draft = dependencies.add(draft, ArchitectureDependency.postgresql);
      final backend = draft.architecture.components.last.id;
      backends.add(backend);
      final target = {'endpoint': '127.0.0.1:29543', 'database': database, 'table': 'records'};
      expect(PostgresqlRepositoryTarget.read({...target, 'password': 'unexpected'}), isNull);
      expect(PostgresqlRepositoryTarget.read({...target, 'table': 'schema.records'}), isNull);
      expect(PostgresqlRepositoryTarget.read({...target, 'endpoint': '127.0.0.1:65536'}), isNull);
      draft = dependencies.configurePostgresqlRepositoryTarget(draft, backend, PostgresqlRepositoryTarget.read(target)!);
      draft = _editing.apply(draft, AddPostgresqlRepositoryModule(id, ownerRef: _owner, name: id), base: draft);
      expect(() => _editing.apply(draft, ConfigureModule(id, {timeout: 999}), base: draft), throwsFormatException);
      draft = _editing.apply(draft, ConfigureModule(id, {timeout: deadline}), base: draft);
      for (final command in <PortEdit>[
        AddArchitecturePort(ArchitecturePort(id: 'consume.$id', name: 'Consume', ownerRef: id, direction: PortDirection.consume)),
        AddArchitecturePort(ArchitecturePort(id: 'provide.$id', name: 'Provide', ownerRef: backend, direction: PortDirection.provide)),
        SaveArchitecturePortLink('link.$id', name: 'PostgreSQL backend', sourcePortRef: 'consume.$id',
            targetPortRef: 'provide.$id', interaction: PortInteraction.resourceAccess),
        ConfigurePortResource('link.$id', PortResourceBinding.postgresqlRepositoryBackend),
      ]) {
        draft = _ports.apply(draft, command, base: draft);
      }
    }
    final restored = codec.decode(codec.encode(draft));
    final plan = ServiceAssemblyPlan.resolve(restored);
    expect(plan.postgresqlRepositoryModules.map((module) => module.target.database), ['repo_a', 'repo_b']);
    expect(plan.postgresqlRepositoryModules.map((module) => module.configuration[timeout]!.value), [1200, 2300]);
    expect(plan.diagnostics, isEmpty);
    expect(plan.requiredModules, contains('zero-data-postgresql'));
    expect(plan.valid, isTrue);

    final duplicate = dependencies.configurePostgresqlRepositoryTarget(restored, backends.last,
        plan.postgresqlRepositoryModules.first.target);
    expect(ServiceAssemblyPlan.resolve(duplicate).diagnostics.any((issue) =>
        issue.path.endsWith('db-b.portRefs') && issue.relatedIds.contains('db-a')), isTrue);

    var samePort = _ports.apply(restored, const SaveArchitecturePortLink(
      'link.db-b', name: 'PostgreSQL backend', sourcePortRef: 'consume.db-b',
      targetPortRef: 'provide.db-a', interaction: PortInteraction.resourceAccess,
      replace: true,
    ), base: restored);
    samePort = _ports.apply(samePort, const RemoveArchitecturePort('provide.db-b'),
      base: samePort);
    samePort = dependencies.remove(samePort, backends.last);
    expect(ServiceAssemblyPlan.resolve(samePort).valid, isFalse);
    final separateTable = _ports.apply(samePort, const ConfigurePortResource(
      'link.db-b', PortResourceBinding.postgresqlRepositoryBackend,
      postgresqlTable: 'records_b',
    ), base: samePort);
    final separated = ServiceAssemblyPlan.resolve(codec.decode(codec.encode(separateTable)));
    expect(separated.diagnostics, isEmpty,
      reason: '${separated.diagnostics.map((issue) => issue.toJson()).toList()}');
    expect(separated.postgresqlRepositoryModules.map((module) =>
      (module.backend.id, module.target.database, module.target.table)), [
      (backends.first, 'repo_a', 'records'),
      (backends.first, 'repo_a', 'records_b'),
    ]);
    expect(separated.postgresqlRepositoryModules.last.toJson()['tableSource'],
      'architecture.links.link.db-b.attributes.resourceBinding.table');
    for (final bad in ['public.records_b', 'records_b\n', '', 'B']) {
      expect(() => PortResourceBinding.readSelection({
        'kind': 'postgresqlRepositoryBackend', 'table': bad,
      }), throwsFormatException);
    }
    expect(() => PortResourceBinding.readSelection({
      'kind': 'redisCacheBackend', 'table': 'records_b',
    }), throwsFormatException);
    final detached = _ports.apply(restored, const ConfigurePortResource('link.db-a', null), base: restored);
    expect(ServiceAssemblyPlan.resolve(detached).postgresqlRepositoryModules.map((module) => module.spec.id), ['db-b']);
  });

  test('MongoDB Repository resolves a selected database and rejects a detached backend', () {
    const dependencies = ArchitectureDependencyEditing();
    const limit = 'runtime.repository.mongo.maxConnections';
    var draft = _editing.previewMigration(_legacy()).upgraded!;
    draft = dependencies.add(draft, ArchitectureDependency.mongo);
    final backend = draft.architecture.components.single.id;
    const id = 'repository';
    final target = {'endpoint': '127.0.0.1:29617', 'database': 'repo_mongo'};
    expect(MongoRepositoryTarget.read({...target, 'database': 'admin'}), isNull);
    expect(MongoRepositoryTarget.read({...target, 'table': 'unused'}), isNull);
    expect(MongoRepositoryTarget.read({...target, 'endpoint': 'localhost:29617'}), isNull);
    draft = dependencies.configureMongoRepositoryTarget(draft, backend, MongoRepositoryTarget.read(target)!);
    draft = _editing.apply(draft, const AddMongoRepositoryModule(id, ownerRef: _owner, name: 'Repository'), base: draft);
    draft = _editing.apply(draft, ConfigureModule(id, {limit: 2}), base: draft);
    for (final command in <PortEdit>[
      AddArchitecturePort(ArchitecturePort(id: 'mongo.consume', name: 'Consume', ownerRef: id, direction: PortDirection.consume)),
      AddArchitecturePort(ArchitecturePort(id: 'mongo.provide', name: 'Provide', ownerRef: backend, direction: PortDirection.provide)),
      const SaveArchitecturePortLink('link.mongo', name: 'Repository backend', sourcePortRef: 'mongo.consume',
          targetPortRef: 'mongo.provide', interaction: PortInteraction.resourceAccess),
      const ConfigurePortResource('link.mongo', PortResourceBinding.mongoRepositoryBackend),
    ]) {
      draft = _ports.apply(draft, command, base: draft);
    }
    const codec = BlueprintCodec();
    final reopened = codec.decode(codec.encode(draft));
    final plan = ServiceAssemblyPlan.resolve(reopened);
    expect(plan.diagnostics, isEmpty);
    expect(plan.requiredModules, contains('zero-data-mongo'));
    expect(plan.requiredModules, isNot(contains('zero-data-postgresql')));
    expect(plan.mongoRepositoryModules.single.configuration[limit]!.value, 2);
    expect(plan.mongoRepositoryModules.single.target.database, 'repo_mongo');

    final detached = dependencies.configureMongoRepositoryTarget(reopened, backend, null);
    expect(ServiceAssemblyPlan.resolve(detached).diagnostics.any((issue) =>
        issue.blocking && issue.code == 'MODULE-MONGO-REPOSITORY-01'), isTrue);
  });

  test(
      'resource links select two existing cache instances and retain their keys',
      () {
    const codec = BlueprintCodec();
    var draft = _editing.previewMigration(_legacy()).upgraded!;
    for (final (id, capacity) in [('cache-a', 2), ('cache-b', 5)]) {
      draft = _editing.apply(
          draft, AddCacheModule(id, ownerRef: _owner, name: 'Cache'),
          base: draft);
      draft = _editing.apply(draft, ConfigureModule(id, {_capacity: capacity}),
          base: draft);
      draft = _resourceLink(draft, module: id);
      expect(ServiceAssemblyPlan.resolve(draft).valid, isFalse);
      draft = _ports.apply(draft,
          ConfigurePortResource('link.$id', PortResourceBinding.localCache),
          base: draft);
    }
    final reopened = codec.decode(codec.encode(draft));
    final plan = ServiceAssemblyPlan.resolve(reopened);
    expect(plan.diagnostics, isEmpty);
    expect(plan.calls, isEmpty);
    expect(plan.requiredModules, isNot(contains('zero-runtime-bootstrap')));
    expect(
        plan.localCacheAccesses.map((access) => (
              access.id,
              access.owner,
              access.module.spec.id,
              access.module.configuration[_capacity]!.value
            )),
        [
          ('link.cache-a', _owner, 'cache-a', 2),
          ('link.cache-b', _owner, 'cache-b', 5)
        ]);
    expect(plan.localCacheAccesses.first.toJson()['properties'],
        contains('cache-a.$_capacity'));
    expect(
        () => _editing.apply(reopened, const RemoveModule('cache-a'),
            base: reopened),
        throwsFormatException);
    final detached = _ports.apply(
        reopened, const ConfigurePortResource('link.cache-a', null),
        base: reopened);
    final after = ServiceAssemblyPlan.resolve(detached);
    expect(after.valid, isFalse);
    expect(after.localCacheAccesses.single.id, 'link.cache-b');
    expect(after.localCacheModules, hasLength(2));
  });

  test('cross-owner and unassembled cache bindings can be saved but do not run',
      () {
    const codec = BlueprintCodec();
    var base = _editing.previewMigration(_legacy()).upgraded!;
    base = const ServiceDesignEditing().add(base, ServiceRuntimeLocation.local);
    base = _editing.apply(
        base, const AddCacheModule('cache-a', ownerRef: _owner, name: 'Local'),
        base: base);
    base = _editing.apply(
        base,
        const AddPlanningModule('cache-plan',
            ownerRef: _owner, name: 'Planned'),
        base: base);
    for (final (module, consumer) in [
      ('cache-a', 'role.service2'),
      ('cache-plan', _owner)
    ]) {
      final draft = _resourceLink(base, module: module, source: consumer);
      final selected = _ports.apply(draft,
          ConfigurePortResource('link.$module', PortResourceBinding.localCache),
          base: draft);
      final saved = codec.decode(codec.encode(selected));
      final plan = ServiceAssemblyPlan.resolve(saved);
      expect(plan.localCacheAccesses, isEmpty);
      expect(plan.valid, isFalse);
      expect(
          plan.diagnostics
              .singleWhere(
                  (issue) => issue.code == LocalCacheAccessPlan.diagnosticCode)
              .relatedIds,
          containsAll(
              ['link.$module', 'out.$module', 'in.$module', consumer, module]));
    }
    expect(() => PortResourceBinding.fromJson({'kind': 'external'}),
        throwsFormatException);
    expect(
        () => PortResourceBinding.fromJson(
            {'kind': 'localCache', 'override': 'other'}),
        throwsFormatException);
  });

  test('planning module owns ports, keeps its identity and blocks assembly',
      () {
    const codec = BlueprintCodec();
    const ports = ArchitecturePortEditing();
    final empty = _editing.previewMigration(_legacy()).upgraded!;
    const add = AddPlanningModule('web.edge', ownerRef: _owner, name: 'Web');
    final added = _editing.apply(empty, add, base: empty);
    final diagnostic = ServiceAssemblyPlan.resolve(added)
        .diagnostics
        .singleWhere((item) =>
            item.code == ServiceAssemblyPlan.planningModuleDiagnosticCode);
    expect(diagnostic.blocking, isTrue);
    expect(
        diagnostic.path, 'architecture.moduleInstances.web.edge.providerRef');
    expect(diagnostic.relatedIds, ['web.edge', _owner]);
    expect(ServiceAssemblyPlan.resolve(added).requiredModules,
        isNot(contains('zero-cache')));
    expect(
        () => _editing.apply(added, add, base: added), throwsFormatException);
    expect(
        () =>
            _editing.apply(added, ConfigureModule('web.edge', {}), base: added),
        throwsFormatException);
    expect(
        () => _editing.apply(empty,
            const AddPlanningModule('other', ownerRef: 'missing', name: '模块'),
            base: empty),
        throwsFormatException);
    expect(
        () => _editing.apply(empty,
            const AddPlanningModule(_owner, ownerRef: _owner, name: '冲突'),
            base: empty),
        throwsFormatException);

    final attached = ports.apply(
        added,
        AddArchitecturePort(const ArchitecturePort(
          id: 'port.web',
          name: '接入',
          ownerRef: 'web.edge',
          direction: PortDirection.provide,
        )),
        base: added);
    final renamed = _editing.apply(
        attached, const RenamePlanningModule('web.edge', name: ' Web 接入 '),
        base: attached);
    final reopened = codec.decode(codec.encode(renamed));
    expect(reopened.architecture.moduleInstances.single.toJson(), {
      'id': 'web.edge',
      'name': 'Web 接入',
      'definitionRef': 'design.module',
      'providerRef': 'unbound',
      'ownerRef': _owner,
      'portRefs': ['port.web'],
      'configuration': {},
    });
    expect(
        () => _editing.apply(reopened, const RemoveModule('web.edge'),
            base: reopened),
        throwsFormatException);
    final detached = ports.apply(
        reopened, const RemoveArchitecturePort('port.web'),
        base: reopened);
    final removed = _editing.apply(detached, const RemoveModule('web.edge'),
        base: detached);
    expect(codec.encode(removed), codec.encode(empty));
  });

  test('migration keeps stable owner and original cache value provenance', () {
    const codec = BlueprintCodec();
    final source = _legacy(cache: true);
    final original = codec.encode(source);
    final preview = _editing.previewMigration(source);
    final migrated = preview.upgraded!;
    expect(preview.cacheIds, {_owner: 'role.service1.local-cache'});
    expect(codec.encode(source), original);
    expect(migrated.architecture.roles.single.id, _owner);
    expect(migrated.architecture.roles.single.attributes,
        isNot(contains('localCache')));
    final module =
        ServiceAssemblyPlan.resolve(migrated).localCacheModules.single;
    expect(module.configuration[_capacity]!.value, 8);
    expect(module.configuration[_capacity]!.sourceChain,
        ['catalog.default', 'role:role.service1:v1-author']);
    expect(_editing.previewMigration(migrated).upgraded, same(migrated));
    expect(
        () => _editing.apply(
            migrated, ConfigureModule(module.spec.id, {_capacity: 5}),
            base: migrated),
        throwsFormatException);
  });

  test('legacy read-only call adds a Kafka reference only after explicit opt-in', () {
    const codec = BlueprintCodec();
    const services = ServiceDesignEditing();
    var source = BlueprintDocument(
      project: const ProjectSpec(id: 'legacy-call', name: 'Legacy Call'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.serverOnly()
            .copyWith(deployment: ServerDeployment.singleMachine)
            .toJson(),
      },
    );
    for (final (id, process) in [(_owner, 'process.a'), ('role.service2', 'process.b')]) {
      source = services.add(source, ServiceRuntimeLocation.server);
      source = services.placeInProcess(source, roleId: id, processId: process);
      source = services.configureEndpoint(source, roleId: id, transport: 'tcp', enabled: true);
      source = services.configureNacosDiscovery(source, roleId: id, enabled: true);
    }
    final bound = const ServiceCallEditing().add(source,
        source: _owner, target: 'role.service2', operations: ['lookup'],
        transport: ServiceCallTransport.kafka,
        semantics: ServiceOperationSemantics.readOnly,
        retryReadOnly: true, discoverTarget: true, returnDirectly: true);
    final json = bound.toJson();
    final graph = json['architecture'] as Map;
    final known = bound.architecture.links.single;
    final attributes = {...known.attributes}..remove('brokerRef');
    final legacy = known.copyWith(refs: known.refs.take(2).toList(), attributes: attributes);
    graph['links'] = [legacy.toJson()];
    graph['components'] = [];
    final original = BlueprintDocument.fromJson(json);
    final bytes = codec.encode(original);
    final preview = _editing.previewMigration(original);
    expect(preview.needsKafkaNode, isTrue);
    expect(preview.upgraded, isNull);
    final accepted = _editing.previewMigration(original, addKafkaNode: true);
    expect(accepted.diagnostics.where((diagnostic) => diagnostic.blocking), isEmpty);
    final migrated = accepted.upgraded!;
    final link = migrated.architecture.links.single;
    final broker = migrated.architecture.components.single.id;
    expect(accepted.addedKafkaNode, broker);
    expect(link.id, known.id);
    expect(link.refs, [...legacy.refs, broker]);
    expect(link.attributes, {...legacy.attributes, 'brokerRef': broker});
    expect(ServiceAssemblyPlan.resolve(migrated).discoveredCallTargets, {'role.service2'});
    expect(codec.encode(original), bytes);
    expect(_editing.previewMigration(migrated).upgraded, same(migrated));

    graph['links'] = [
      legacy.copyWith(attributes: {...attributes, 'semantics': 'unknown'}).toJson(),
    ];
    final invalid = _editing.previewMigration(BlueprintDocument.fromJson(json), addKafkaNode: true);
    expect(invalid.upgraded, isNull);
    expect(invalid.needsKafkaNode, isFalse);
    expect(invalid.diagnostics, isNotEmpty);
  });

  test('invalid or stale edits leave both snapshots unchanged', () {
    final empty = _editing.previewMigration(_legacy()).upgraded!;
    final first = _editing.apply(
        empty, const AddCacheModule('cache-a', ownerRef: _owner, name: 'A'),
        base: empty);
    expect(
        () => _editing.apply(first, const RemoveModule('cache-a'), base: empty),
        throwsFormatException);
    expect(
        () => _editing.apply(first, ConfigureModule('cache-a', {_capacity: 0}),
            base: first),
        throwsFormatException);
    expect(
        () => _editing.apply(
            first, const AddCacheModule('cache-a', ownerRef: _owner, name: 'B'),
            base: first),
        throwsFormatException);
    expect(first.architecture.moduleInstances.single.configuration, isEmpty);
    expect(empty.architecture.moduleInstances, isEmpty);
    final removed =
        _editing.apply(first, const RemoveModule('cache-a'), base: first);
    expect(ServiceAssemblyPlan.resolve(removed).requiredModules,
        isNot(contains('zero-cache')));
  });

  test('loaded unknown provider and missing owner block shared assembly', () {
    final empty = _editing.previewMigration(_legacy()).upgraded!;
    final json = empty.toJson();
    (json['architecture'] as Map)['moduleInstances'] = [
      ModuleInstanceSpec(
              id: 'cache-unknown',
              name: '未知模块',
              definitionRef: 'cache.local',
              providerRef: 'unwired',
              ownerRef: 'role.missing')
          .toJson(),
    ];
    final plan = ServiceAssemblyPlan.resolve(BlueprintDocument.fromJson(json));
    expect(plan.valid, isFalse);
    expect(
        plan.diagnostics.map((issue) => issue.path),
        containsAll([
          'architecture.moduleInstances.cache-unknown.ownerRef',
          'architecture.moduleInstances.cache-unknown.providerRef',
        ]));
  });
}
