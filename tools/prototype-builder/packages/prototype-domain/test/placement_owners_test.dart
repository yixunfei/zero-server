import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

BlueprintObject _placement(
  String id, {
  String? roleRef = 'role.actor',
  String? deploymentRef = 'deployment.center',
  String? scopeRef = 'realm.primary',
  String? ownerMode = 'active',
  bool? active = true,
}) =>
    BlueprintObject(
      id: id,
      kind: 'rolePlacement',
      name: id,
      scope: ScopeKind.placement,
      scopeRef: scopeRef,
      attributes: {
        if (roleRef != null) 'roleRef': roleRef,
        if (deploymentRef != null) 'deploymentRef': deploymentRef,
        if (scopeRef != null) 'scopeRef': scopeRef,
        if (ownerMode != null) 'stateOwnerMode': ownerMode,
        if (active != null) 'active': active,
      },
    );

void main() {
  group('placement identity key', () {
    test('joins role, deployment and scope', () {
      expect(
        placementObjectIdentityKey(_placement('placement.a')),
        'role.actor|deployment.center|realm.primary',
      );
    });

    test('is null when any reference is missing or blank', () {
      expect(
        placementObjectIdentityKey(_placement('placement.a', roleRef: null)),
        isNull,
      );
      expect(
        placementObjectIdentityKey(_placement('placement.a', scopeRef: '   ')),
        isNull,
      );
    });

    test('trims surrounding whitespace instead of forking the key', () {
      expect(
        placementObjectIdentityKey(
            _placement('placement.a', roleRef: ' role.actor ')),
        'role.actor|deployment.center|realm.primary',
      );
    });
  });

  group('active owner key', () {
    test('covers an active placement with active owner mode', () {
      expect(
        placementObjectOwnerKey(_placement('placement.a')),
        'role.actor|realm.primary',
      );
    });

    test('treats a missing active flag as active', () {
      expect(
        placementObjectOwnerKey(_placement('placement.a', active: null)),
        'role.actor|realm.primary',
      );
    });

    test('never claims ownership for inactive placements', () {
      expect(
        placementObjectOwnerKey(_placement('placement.a', active: false)),
        isNull,
      );
    });

    test('never claims ownership for read-only or passive modes', () {
      for (final mode in ['passive', 'readModel', 'stateless']) {
        expect(
          placementObjectOwnerKey(_placement('placement.a', ownerMode: mode)),
          isNull,
          reason: mode,
        );
      }
      expect(
        placementObjectOwnerKey(_placement('placement.a', ownerMode: null)),
        isNull,
      );
    });

    test('separates shard and lease owners by their partition key', () {
      final shard = _placement(
        'placement.shard',
        ownerMode: 'shard',
      ).copyWith(attributes: {
        'roleRef': 'role.actor',
        'scopeRef': 'realm.primary',
        'stateOwnerMode': 'shard',
        'shardKey': 'userId',
      });
      expect(placementObjectOwnerKey(shard),
          'role.actor|realm.primary|shard:userId');
      final lease = _placement(
        'placement.lease',
        ownerMode: 'lease',
      ).copyWith(attributes: {
        'roleRef': 'role.allocator',
        'scopeRef': 'realm.primary',
        'stateOwnerMode': 'lease',
        'leaseKey': 'roomId',
      });
      expect(
        placementObjectOwnerKey(lease),
        'role.allocator|realm.primary|lease:roomId',
      );
    });

    test('falls back to the mode key when the partition key is absent', () {
      expect(
        placementObjectOwnerKey(_placement('placement.a', ownerMode: 'shard')),
        'role.actor|realm.primary|shard',
      );
      expect(
        placementObjectOwnerKey(_placement('placement.a', ownerMode: 'lease')),
        'role.actor|realm.primary|lease',
      );
    });
  });

  group('conflicts', () {
    test('finds a placement with the same identity', () {
      final existing = _placement('placement.a');
      final conflicts = placementIdentityConflicts(
        [existing],
        identityKey: placementIdentityKey(
          roleRef: 'role.actor',
          deploymentRef: 'deployment.center',
          scopeRef: 'realm.primary',
        ),
      );
      expect(conflicts.map((item) => item.id), ['placement.a']);
    });

    test('ignores the placement being edited', () {
      final existing = _placement('placement.a');
      expect(
        placementIdentityConflicts(
          [existing],
          identityKey: placementObjectIdentityKey(existing),
          ignorePlacementId: 'placement.a',
        ),
        isEmpty,
      );
    });

    test('does not treat another deployment as a duplicate', () {
      expect(
        placementIdentityConflicts(
          [_placement('placement.a')],
          identityKey: placementIdentityKey(
            roleRef: 'role.actor',
            deploymentRef: 'deployment.edge',
            scopeRef: 'realm.primary',
          ),
        ),
        isEmpty,
      );
    });

    test('finds a competing active owner in the same scope', () {
      final conflicts = placementOwnerConflicts(
        [_placement('placement.a')],
        ownerKey: placementOwnerKey(
          roleRef: 'role.actor',
          scopeRef: 'realm.primary',
          active: true,
          ownerMode: 'active',
        ),
      );
      expect(conflicts.map((item) => item.id), ['placement.a']);
    });

    test('reports no competing owner when either side is passive', () {
      expect(
        placementOwnerConflicts(
          [_placement('placement.a', ownerMode: 'passive')],
          ownerKey: placementOwnerKey(
            roleRef: 'role.actor',
            scopeRef: 'realm.primary',
            active: true,
            ownerMode: 'active',
          ),
        ),
        isEmpty,
      );
      expect(
        placementOwnerConflicts(
          [_placement('placement.a')],
          ownerKey: placementOwnerKey(
            roleRef: 'role.actor',
            scopeRef: 'realm.primary',
            active: true,
            ownerMode: 'passive',
          ),
        ),
        isEmpty,
      );
    });

    test('keeps different scopes independent', () {
      expect(
        placementOwnerConflicts(
          [_placement('placement.a')],
          ownerKey: placementOwnerKey(
            roleRef: 'role.actor',
            scopeRef: 'realm.secondary',
            active: true,
            ownerMode: 'active',
          ),
        ),
        isEmpty,
      );
    });
  });

  test('validator uses the same ownership definition', () {
    final document = BlueprintDocument(
      project: const ProjectSpec(id: 'owner-definition', name: '写 owner 定义'),
      architecture: ArchitectureBlueprint(
        roles: [
          const BlueprintObject(
            id: 'role.actor',
            kind: 'role',
            name: '角色',
            scope: ScopeKind.role,
          ),
        ],
        deployments: [
          const BlueprintObject(
            id: 'deployment.center',
            kind: 'deployment',
            name: '中心',
            scope: ScopeKind.deployment,
          ),
          const BlueprintObject(
            id: 'deployment.edge',
            kind: 'deployment',
            name: '边缘',
            scope: ScopeKind.deployment,
          ),
        ],
        placements: [
          _placement('placement.center'),
          _placement('placement.edge', deploymentRef: 'deployment.edge'),
        ],
      ),
    );
    final codes = BlueprintValidator()
        .validate(document)
        .map((diagnostic) => diagnostic.code)
        .toList();

    expect(codes, contains('OWNER-03'));
    expect(codes, isNot(contains('PLACEMENT-03')));
  });
}
