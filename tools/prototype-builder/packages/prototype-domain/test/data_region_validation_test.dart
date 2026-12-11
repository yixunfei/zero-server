import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  const primary = BlueprintObject(
    id: 'realm.primary',
    kind: 'realm',
    name: '主区',
    scope: ScopeKind.realm,
  );
  const secondary = BlueprintObject(
    id: 'realm.secondary',
    kind: 'realm',
    name: '备区',
    scope: ScopeKind.realm,
  );

  BlueprintDocument document({
    required List<String> regions,
    required String regionScope,
    String? writeRegion,
    String? replication,
    int regionCount = 2,
  }) =>
      BlueprintDocument(
        project: const ProjectSpec(id: 'demo', name: 'Demo'),
        architecture: ArchitectureBlueprint(
          regions: const [primary, secondary],
          dataDomains: [
            BlueprintObject(
              id: 'data.session',
              kind: 'dataDomain',
              name: '会话',
              scope: ScopeKind.dataDomain,
              attributes: {
                'ownerRef': 'role.auth',
                'regionScope': regionScope,
                'regions': regions,
                if (writeRegion != null) 'writeRegion': writeRegion,
                if (replication != null) 'replication': replication,
              },
            ),
          ],
          environments: [
            BlueprintObject(
              id: 'environment.production',
              kind: 'environment',
              name: '生产环境',
              scope: ScopeKind.environment,
              attributes: {'regionCount': regionCount},
            ),
          ],
        ),
      );

  List<Diagnostic> regionDiagnostics(BlueprintDocument blueprint) => [
        for (final diagnostic in const BlueprintValidator().validate(blueprint))
          if (diagnostic.code.startsWith('REGION-')) diagnostic,
      ];

  test('全局数据的写区域必须是被覆盖区域之一', () {
    // 覆盖区域只有备区，却把写区域声明成主区：读者无法判断主区是否真的有
    // 这份数据，只能靠假设。
    final blueprint = document(
      regions: ['realm.secondary'],
      regionScope: 'global',
      writeRegion: 'realm.primary',
      replication: '主区写入+只读副本',
    );
    final blocked = regionDiagnostics(blueprint);
    expect(blocked, hasLength(1));
    expect(blocked.single.code, 'REGION-01');
    expect(blocked.single.blocking, isTrue);
    expect(blocked.single.explanation, contains('写区域 realm.primary'));
  });

  test('全局数据在覆盖区域内指定写区域通过', () {
    final blueprint = document(
      regions: ['realm.primary', 'realm.secondary'],
      regionScope: 'global',
      writeRegion: 'realm.primary',
      replication: '主区写入+只读副本',
    );
    expect(regionDiagnostics(blueprint), isEmpty);
  });

  test('区域数据不要求单一写区域', () {
    // 区域数据每区自写，writeRegion 不是必须的真实区域；不应把它当作全局
    // 数据的单一写区域来核对。
    final blueprint = document(
      regions: ['realm.primary', 'realm.secondary'],
      regionScope: 'regional',
      writeRegion: 'per-region',
    );
    expect(regionDiagnostics(blueprint), isEmpty);
  });

  test('多区域部署的区域数据未覆盖全部区域只报缺口', () {
    final blueprint = document(
      regions: ['realm.primary'],
      regionScope: 'regional',
      writeRegion: 'per-region',
    );
    final gaps = regionDiagnostics(blueprint);
    expect(gaps.single.code, 'REGION-02');
    expect(gaps.single.blocking, isFalse);
    expect(gaps.single.explanation, contains('realm.secondary'));
  });

  BlueprintObject placement(
    String id, {
    required String deployment,
    required String scope,
    bool active = true,
    List<String>? writeDataRefs,
    List<String>? readDataRefs,
  }) =>
      BlueprintObject(
        id: id,
        kind: 'rolePlacement',
        name: id,
        scope: ScopeKind.placement,
        attributes: {
          'roleRef': 'role.auth',
          'deploymentRef': deployment,
          'scopeRef': scope,
          'stateOwnerMode': 'active',
          'active': active,
          if (writeDataRefs != null) 'writeDataRefs': writeDataRefs,
          if (readDataRefs != null) 'readDataRefs': readDataRefs,
        },
      );

  BlueprintDocument writeDocument(List<BlueprintObject> placements) =>
      BlueprintDocument(
        project: const ProjectSpec(id: 'write', name: 'Write'),
        architecture: ArchitectureBlueprint(
          regions: const [primary, secondary],
          roles: const [
            BlueprintObject(
              id: 'role.auth',
              kind: 'role',
              name: '认证',
              scope: ScopeKind.role,
              attributes: {
                'stateOwnerFor': ['data.account']
              },
            ),
          ],
          deployments: const [
            BlueprintObject(
              id: 'deployment.primary',
              kind: 'deployment',
              name: '主区',
              scope: ScopeKind.deployment,
            ),
            BlueprintObject(
              id: 'deployment.secondary',
              kind: 'deployment',
              name: '备区',
              scope: ScopeKind.deployment,
            ),
          ],
          placements: placements,
          dataDomains: const [
            BlueprintObject(
              id: 'data.account',
              kind: 'dataDomain',
              name: '账号',
              scope: ScopeKind.dataDomain,
              attributes: {
                'ownerRef': 'role.auth',
                'writeOwner': 'role.auth',
                'regionScope': 'global',
                'regions': ['realm.primary', 'realm.secondary'],
                'writeRegion': 'realm.primary',
                'replication': '主区写入+只读副本',
              },
            ),
          ],
          environments: const [
            BlueprintObject(
              id: 'environment.production',
              kind: 'environment',
              name: '生产环境',
              scope: ScopeKind.environment,
              attributes: {'regionCount': 2},
            ),
          ],
        ),
      );

  List<Diagnostic> ownerDiagnostics(BlueprintDocument blueprint) => [
        for (final diagnostic in const BlueprintValidator().validate(blueprint))
          if (diagnostic.code == 'OWNER-06') diagnostic,
      ];

  test('全局数据的非写区域活跃放置被报告为未证明', () {
    final blueprint = writeDocument([
      placement('placement.primary',
          deployment: 'deployment.primary', scope: 'realm.primary'),
      placement('placement.secondary',
          deployment: 'deployment.secondary', scope: 'realm.secondary'),
    ]);
    final gaps = ownerDiagnostics(blueprint);
    expect(gaps, hasLength(1));
    expect(gaps.single.blocking, isFalse);
    expect(gaps.single.explanation, contains('其他区域'));
  });

  test('同一写区域内两个活跃写放置是硬冲突', () {
    final blueprint = writeDocument([
      placement('placement.a',
          deployment: 'deployment.primary', scope: 'realm.primary'),
      placement('placement.b',
          deployment: 'deployment.primary', scope: 'realm.primary'),
    ]);
    final conflicts = ownerDiagnostics(blueprint);
    expect(conflicts, hasLength(1));
    expect(conflicts.single.blocking, isTrue);
    expect(conflicts.single.explanation, contains('只能有一个写 owner'));
  });

  test('只有写区域活跃时通过', () {
    final blueprint = writeDocument([
      placement('placement.primary',
          deployment: 'deployment.primary', scope: 'realm.primary'),
      placement(
        'placement.secondary',
        deployment: 'deployment.secondary',
        scope: 'realm.secondary',
        active: false,
      ),
    ]);
    expect(ownerDiagnostics(blueprint), isEmpty);
  });

  test('放置级写范围允许同一角色在其他区域只读全局数据', () {
    final blueprint = writeDocument([
      placement(
        'placement.primary',
        deployment: 'deployment.primary',
        scope: 'realm.primary',
        writeDataRefs: const ['data.account'],
        readDataRefs: const ['data.account'],
      ),
      placement(
        'placement.secondary',
        deployment: 'deployment.secondary',
        scope: 'realm.secondary',
        writeDataRefs: const [],
        readDataRefs: const ['data.account'],
      ),
    ]);
    expect(ownerDiagnostics(blueprint), isEmpty);
  });

  test('全局数据没有任何活跃写放置时保留缺口', () {
    final blueprint = writeDocument([
      placement(
        'placement.primary',
        deployment: 'deployment.primary',
        scope: 'realm.primary',
        active: false,
      ),
    ]);
    final gaps = ownerDiagnostics(blueprint);
    expect(gaps, hasLength(1));
    expect(gaps.single.blocking, isFalse);
    expect(gaps.single.explanation, contains('没有任何活跃写放置'));
  });
}
