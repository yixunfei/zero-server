import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

/// 构建两台部署承载同一角色的测试蓝图，保留调用方声明的放置顺序。
BlueprintDocument _document(
    {List<String>? order,
    List<String>? firstWrites,
    List<String>? secondWrites}) {
  BlueprintObject placement(
          String id, String deployment, List<String>? writes) =>
      BlueprintObject(
        id: id,
        kind: 'rolePlacement',
        name: id,
        scope: ScopeKind.placement,
        scopeRef: 'realm.primary',
        attributes: {
          'roleRef': 'role.actor',
          'deploymentRef': deployment,
          'scopeRef': 'realm.primary',
          'stateOwnerMode': 'active',
          if (writes != null) 'writeDataRefs': writes,
        },
      );
  return BlueprintDocument(
      project: const ProjectSpec(id: 'scope', name: 'Scope'),
      architecture: ArchitectureBlueprint(
        regions: const [
          BlueprintObject(
              id: 'realm.primary',
              kind: 'realm',
              name: 'Primary',
              scope: ScopeKind.realm)
        ],
        roles: [
          BlueprintObject(
              id: 'role.actor',
              kind: 'role',
              name: 'Actor',
              scope: ScopeKind.role,
              attributes: {
                'deploymentRef': 'deployment.game',
                if (order != null) 'placements': order,
              })
        ],
        deployments: const [
          BlueprintObject(
              id: 'deployment.game',
              kind: 'deployment',
              name: 'Game',
              scope: ScopeKind.deployment),
          BlueprintObject(
              id: 'deployment.center',
              kind: 'deployment',
              name: 'Center',
              scope: ScopeKind.deployment),
        ],
        placements: [
          placement('placement.z-game', 'deployment.game', firstWrites),
          placement('placement.a-center', 'deployment.center', secondWrites)
        ],
      ));
}

void main() {
  List<Diagnostic> issues(BlueprintDocument document, String code) =>
      const BlueprintValidator()
          .validate(document)
          .where((item) => item.code == code)
          .toList();

  test('serialization order cannot change the preferred placement deployment',
      () {
    final document =
        _document(order: ['placement.z-game', 'placement.a-center']);
    const codec = BlueprintCodec();
    expect(issues(document, 'PLACEMENT-04'), isEmpty);
    expect(
        issues(codec.decode(codec.encode(document)), 'PLACEMENT-04'), isEmpty);
  });

  test('unordered legacy placements accept any actual deployment', () {
    const codec = BlueprintCodec();
    expect(issues(codec.decode(codec.encode(_document())), 'PLACEMENT-04'),
        isEmpty);
  });

  test(
      'an explicit preferred placement still rejects a different legacy deployment',
      () {
    expect(
        issues(_document(order: ['placement.a-center', 'placement.z-game']),
            'PLACEMENT-04'),
        hasLength(1));
  });

  test('explicit read-only and disjoint write ranges do not compete', () {
    for (final document in [
      _document(firstWrites: ['data.a'], secondWrites: []),
      _document(firstWrites: ['data.a'], secondWrites: ['data.b']),
    ]) {
      expect(issues(document, 'OWNER-03'), isEmpty);
    }
  });

  test('overlapping scopes and unknown legacy scopes still compete', () {
    expect(
        issues(_document(firstWrites: ['data.a'], secondWrites: ['data.a']),
            'OWNER-03'),
        hasLength(1));
    expect(
        issues(_document(firstWrites: ['data.a']), 'OWNER-03'), hasLength(1));
    expect(issues(_document(), 'OWNER-03'), hasLength(1));
  });

  test('editor conflict helper shares the explicit write range rules', () {
    final existing =
        _document(firstWrites: ['data.a']).architecture.placements.first;
    final key = placementObjectOwnerKey(existing);
    expect(
        placementOwnerConflicts([existing], ownerKey: key, writeDataRefs: []),
        isEmpty);
    expect(
        placementOwnerConflicts([existing],
            ownerKey: key, writeDataRefs: ['data.b']),
        isEmpty);
    expect(
        placementOwnerConflicts([existing],
            ownerKey: key, writeDataRefs: ['data.a']),
        [existing]);
    expect(placementOwnerConflicts([existing], ownerKey: key), [existing]);
  });

  test('explicit read-only placement does not require a writer partition key',
      () {
    final document = _document(firstWrites: []);
    final encoded = const BlueprintCodec().normalize(document);
    final placements = (encoded['architecture'] as Map)['placements'] as List;
    final placement =
        placements.firstWhere((item) => item['id'] == 'placement.z-game');
    (placement['attributes'] as Map)['stateOwnerMode'] = 'shard';
    final updated = BlueprintDocument.fromJson(encoded);
    expect(issues(updated, 'OWNER-05'), isEmpty);
  });
}
