import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  final blueprint = BlueprintDocument(
    project: const ProjectSpec(id: 'demo', name: 'Demo'),
    artifacts: const [
      ArtifactSource(
        kind: SourceKind.local,
        id: 'template',
        version: '0.1.0',
        digest: 'sha256:abc',
        license: 'MIT',
        relativeRoot: 'sources/template',
      ),
    ],
  );

  test('normalizes map order and round trips a blueprint', () {
    final codec = BlueprintCodec();
    final first = codec.encode(blueprint);
    final second = codec.encode(codec.decode(first));
    expect(second, first);
    expect(codec.decode(first).project.id, 'demo');
  });

  test('rejects unknown schema major', () {
    expect(
      () => BlueprintCodec().decode(
        '{"schema":"zero.prototype.blueprint","schemaVersion":"3.0.0","project":{"id":"demo","name":"Demo"}}',
      ),
      throwsA(isA<BlueprintSchemaException>()),
    );
  });

  test('rejects real secret values', () {
    expect(
      () => BlueprintCodec().decode(
        '{"schema":"zero.prototype.blueprint","schemaVersion":"1.0.0","project":{"id":"demo","name":"Demo","token":"plain"}}',
      ),
      throwsA(isA<BlueprintSchemaException>()),
    );
  });

  test('reports local absolute paths', () {
    final invalid = BlueprintDocument(
      project: const ProjectSpec(id: 'demo', name: 'Demo'),
      artifacts: const [
        ArtifactSource(
          kind: SourceKind.local,
          id: 'template',
          version: '0.1.0',
          digest: 'sha256:abc',
          license: 'MIT',
          relativeRoot: r'C:\\work\\template',
        ),
      ],
    );
    expect(BlueprintValidator().validate(invalid).map((item) => item.code),
        contains('RULE-13'));
  });

  test('accepts one message with many consumers and many links', () {
    final document = BlueprintDocument(
      project: const ProjectSpec(id: 'demo', name: 'Demo'),
      architecture: const ArchitectureBlueprint(
        roles: [
          BlueprintObject(
            id: 'role.producer',
            kind: 'role',
            name: '生产者',
            scope: ScopeKind.role,
          ),
          BlueprintObject(
            id: 'role.consumerA',
            kind: 'role',
            name: '消费者 A',
            scope: ScopeKind.role,
          ),
          BlueprintObject(
            id: 'role.consumerB',
            kind: 'role',
            name: '消费者 B',
            scope: ScopeKind.role,
          ),
        ],
        links: [
          BlueprintObject(
            id: 'link.a',
            kind: 'link',
            name: '链路 A',
            scope: ScopeKind.link,
          ),
          BlueprintObject(
            id: 'link.b',
            kind: 'link',
            name: '链路 B',
            scope: ScopeKind.link,
          ),
        ],
        messageContracts: [
          BlueprintObject(
            id: 'message.ScoreChanged',
            kind: 'messageContract',
            name: '积分变更',
            scope: ScopeKind.message,
            scopeRef: 'role.producer',
            refs: [
              'role.producer',
              'role.consumerA',
              'role.consumerB',
              'link.a',
              'link.b',
            ],
            attributes: {
              'ownerRef': 'role.producer',
              'producers': ['role.producer'],
              'consumers': ['role.consumerA', 'role.consumerB'],
              'semantic': 'event',
              'delivery': 'at-least-once',
              'retryOwner': 'role.consumerA',
              'dlq': true,
              'schemaRef': 'protocol.internal@1',
              'linkRefs': ['link.a', 'link.b'],
            },
          ),
        ],
      ),
    );
    expect(BlueprintValidator().validate(document).where((d) => d.blocking),
        isEmpty);
  });

  test('reads a 1.0.0 blueprint with empty placement and message lists', () {
    final decoded = BlueprintCodec().decode(
      '{"schema":"zero.prototype.blueprint","schemaVersion":"1.0.0",'
      '"project":{"id":"demo","name":"Demo"},'
      '"architecture":{"roles":[],"deployments":[],"links":[]}}',
    );
    expect(decoded.schemaVersion, '1.0.0');
    expect(decoded.architecture.placements, isEmpty);
    expect(decoded.architecture.messageContracts, isEmpty);
    expect(decoded.architecture.components, isEmpty);
  });

  test('round trips components at schema 1.2.0', () {
    final codec = BlueprintCodec();
    final document = BlueprintDocument(
      project: const ProjectSpec(id: 'demo', name: 'Demo'),
      architecture: const ArchitectureBlueprint(
        components: [
          BlueprintObject(
            id: 'component.postgres',
            kind: 'component',
            name: 'PostgreSQL',
            scope: ScopeKind.component,
            refs: ['deployment.game'],
            attributes: {
              'category': 'data',
              'runtime': 'selfHosted',
              'deploymentRef': 'deployment.game',
              'port': 5432,
              'health': 'pg_isready',
              'dependencies': [],
            },
          ),
        ],
      ),
    );
    final encoded = codec.encode(document);
    final decoded = codec.decode(encoded);
    expect(decoded.schemaVersion, '1.2.0');
    expect(decoded.architecture.components, hasLength(1));
    expect(decoded.architecture.components.single.scope, ScopeKind.component);
    expect(
      decoded.architecture.components.single.attributes['runtime'],
      'selfHosted',
    );
  });

  test('round trips placements and message contracts at schema 1.2.0', () {
    final codec = BlueprintCodec();
    final document = BlueprintDocument(
      project: const ProjectSpec(id: 'demo', name: 'Demo'),
      architecture: const ArchitectureBlueprint(
        regions: [
          BlueprintObject(
            id: 'realm.primary',
            kind: 'realm',
            name: '主区服',
            scope: ScopeKind.realm,
          ),
        ],
        roles: [
          BlueprintObject(
            id: 'role.globalActor',
            kind: 'role',
            name: '全局 Actor',
            scope: ScopeKind.role,
            scopeRef: 'realm.primary',
            refs: ['deployment.center'],
            attributes: {'deploymentRef': 'deployment.center'},
          ),
        ],
        deployments: [
          BlueprintObject(
            id: 'deployment.center',
            kind: 'deployment',
            name: '中心部署',
            scope: ScopeKind.deployment,
            refs: ['role.globalActor'],
          ),
        ],
        links: [
          BlueprintObject(
            id: 'link.actor',
            kind: 'link',
            name: 'Actor 命令',
            scope: ScopeKind.link,
            refs: ['role.globalActor'],
          ),
        ],
        placements: [
          BlueprintObject(
            id: 'placement.role.globalActor.deployment.center.realm.primary',
            kind: 'rolePlacement',
            name: '全局 Actor 放置',
            scope: ScopeKind.placement,
            scopeRef: 'role.globalActor',
            refs: ['role.globalActor', 'deployment.center', 'realm.primary'],
            attributes: {
              'roleRef': 'role.globalActor',
              'deploymentRef': 'deployment.center',
              'scopeRef': 'realm.primary',
              'replicas': 2,
              'stateOwnerMode': 'active',
              'epoch': 3,
              'active': true,
            },
          ),
        ],
        messageContracts: [
          BlueprintObject(
            id: 'message.UserCommand',
            kind: 'messageContract',
            name: '用户命令',
            scope: ScopeKind.message,
            scopeRef: 'role.globalActor',
            refs: [
              'role.globalActor',
              'role.globalActor',
              'link.actor',
            ],
            attributes: {
              'ownerRef': 'role.globalActor',
              'producers': ['role.globalActor'],
              'consumers': ['role.globalActor'],
              'semantic': 'command',
              'delivery': 'at-least-once',
              'orderingKey': 'userId',
              'idempotencyKey': 'commandId',
              'deadlineMs': 3000,
              'retryOwner': 'producer',
              'dlq': true,
              'schemaRef': 'protocol.internal@1',
              'linkRefs': ['link.actor'],
            },
          ),
        ],
      ),
    );
    final encoded = codec.encode(document);
    final decoded = codec.decode(encoded);
    expect(decoded.schemaVersion, '1.2.0');
    expect(decoded.architecture.placements, hasLength(1));
    expect(decoded.architecture.messageContracts, hasLength(1));
    expect(
      decoded.architecture.messageContracts.single.attributes['orderingKey'],
      'userId',
    );
    expect(
        BlueprintValidator().validate(decoded).where((item) => item.blocking),
        isEmpty);
  });

  test('round trips placement data scopes without changing the schema version',
      () {
    final document = BlueprintDocument(
      project: const ProjectSpec(id: 'demo', name: 'Demo'),
      architecture: const ArchitectureBlueprint(
        regions: [
          BlueprintObject(
            id: 'realm.primary',
            kind: 'realm',
            name: '主区',
            scope: ScopeKind.realm,
          ),
        ],
        dataDomains: [
          BlueprintObject(
            id: 'data.account',
            kind: 'dataDomain',
            name: '账号',
            scope: ScopeKind.dataDomain,
            attributes: {
              'ownerRef': 'role.auth',
              'regionScope': 'global',
              'regions': ['realm.primary'],
              'writeRegion': 'realm.primary',
            },
          ),
        ],
        placements: [
          BlueprintObject(
            id: 'placement.auth',
            kind: 'rolePlacement',
            name: '认证放置',
            scope: ScopeKind.placement,
            attributes: {
              'roleRef': 'role.auth',
              'deploymentRef': 'deployment.primary',
              'scopeRef': 'realm.primary',
              'writeDataRefs': ['data.account'],
              'readDataRefs': ['data.account'],
            },
          ),
        ],
      ),
    );
    final codec = BlueprintCodec();
    final decoded = codec.decode(codec.encode(document));
    final placement = decoded.architecture.placements.single;
    expect(decoded.schemaVersion, '1.2.0');
    expect(placement.attributes['writeDataRefs'], ['data.account']);
    expect(placement.attributes['readDataRefs'], ['data.account']);
  });

  test('blocks a second active owner for the same role and state scope', () {
    final document = BlueprintDocument(
      project: const ProjectSpec(id: 'demo', name: 'Demo'),
      architecture: const ArchitectureBlueprint(
        roles: [
          BlueprintObject(
            id: 'role.globalActor',
            kind: 'role',
            name: '全局 Actor',
            scope: ScopeKind.role,
            refs: ['deployment.center'],
          ),
        ],
        deployments: [
          BlueprintObject(
            id: 'deployment.center',
            kind: 'deployment',
            name: '中心部署',
            scope: ScopeKind.deployment,
          ),
        ],
        placements: [
          BlueprintObject(
            id: 'placement.a',
            kind: 'rolePlacement',
            name: '放置 A',
            scope: ScopeKind.placement,
            scopeRef: 'role.globalActor',
            attributes: {
              'roleRef': 'role.globalActor',
              'deploymentRef': 'deployment.center',
              'scopeRef': 'realm.primary',
              'stateOwnerMode': 'active',
              'active': true,
            },
          ),
          BlueprintObject(
            id: 'placement.b',
            kind: 'rolePlacement',
            name: '放置 B',
            scope: ScopeKind.placement,
            scopeRef: 'role.globalActor',
            attributes: {
              'roleRef': 'role.globalActor',
              'deploymentRef': 'deployment.center',
              'scopeRef': 'realm.primary',
              'stateOwnerMode': 'active',
              'active': true,
            },
          ),
        ],
      ),
    );
    final codes =
        BlueprintValidator().validate(document).map((item) => item.code);
    expect(codes, contains('OWNER-03'));
  });

  test('blocks a message contract without consumers or retry owner', () {
    final document = BlueprintDocument(
      project: const ProjectSpec(id: 'demo', name: 'Demo'),
      architecture: const ArchitectureBlueprint(
        roles: [
          BlueprintObject(
            id: 'role.globalActor',
            kind: 'role',
            name: '全局 Actor',
            scope: ScopeKind.role,
          ),
        ],
        links: [
          BlueprintObject(
            id: 'link.actor',
            kind: 'link',
            name: 'Actor 链路',
            scope: ScopeKind.link,
          ),
        ],
        messageContracts: [
          BlueprintObject(
            id: 'message.UserEvent',
            kind: 'messageContract',
            name: '用户事件',
            scope: ScopeKind.message,
            scopeRef: 'role.globalActor',
            attributes: {
              'ownerRef': 'role.globalActor',
              'producers': ['role.globalActor'],
              'consumers': const <String>[],
              'semantic': 'event',
              'delivery': 'at-least-once',
              'retryOwner': '',
              'linkRefs': ['link.actor'],
              'schemaRef': 'protocol.internal@1',
            },
          ),
        ],
      ),
    );
    final codes = BlueprintValidator()
        .validate(document)
        .map((item) => item.code)
        .toSet();
    expect(codes, containsAll(['MESSAGE-02', 'MESSAGE-03']));
  });

  test('config values keep their scope reference', () {
    const scoped = ConfigValue(
      path: 'auth.sessions[].ttl',
      type: 'duration',
      value: '15m',
      source: 'test',
      scope: ScopeKind.dataDomain,
      scopeRef: 'data.session',
    );
    expect(ConfigValue.fromJson(scoped.toJson()).scopeRef, 'data.session');

    const global = ConfigValue(
      path: 'server.commandTimeoutMs',
      type: 'int',
      value: 3000,
      source: 'test',
      scope: ScopeKind.project,
    );
    expect(global.toJson().containsKey('scopeRef'), isFalse);
    expect(ConfigValue.fromJson(global.toJson()).scopeRef, isNull);
  });
}
