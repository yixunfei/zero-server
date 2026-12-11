import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

/// 状态 owner 双向声明核对：OWNER-02 管“角色声明 → 数据域”，
/// OWNER-04 管“数据域 ownerRef → 角色声明”。
void main() {
  BlueprintDocument document({
    required List<BlueprintObject> roles,
    required List<BlueprintObject> dataDomains,
    List<BlueprintObject> placements = const [],
  }) =>
      BlueprintDocument(
        project: const ProjectSpec(id: 'owner', name: 'Owner'),
        architecture: ArchitectureBlueprint(
          roles: roles,
          dataDomains: dataDomains,
          placements: placements,
        ),
      );

  BlueprintObject role(String id, {Object? owned}) => BlueprintObject(
        id: id,
        kind: 'role',
        name: id,
        scope: ScopeKind.role,
        attributes: {
          if (owned != null) 'stateOwnerFor': owned,
        },
      );

  BlueprintObject domain(String id, String ownerRef) => BlueprintObject(
        id: id,
        kind: 'dataDomain',
        name: id,
        scope: ScopeKind.dataDomain,
        attributes: {'ownerRef': ownerRef},
      );

  BlueprintObject placement(
    String id, {
    required String roleRef,
    List<String> writeDataRefs = const [],
  }) =>
      BlueprintObject(
        id: id,
        kind: 'rolePlacement',
        name: id,
        scope: ScopeKind.placement,
        attributes: {
          'roleRef': roleRef,
          'writeDataRefs': writeDataRefs,
        },
      );

  List<Diagnostic> diagnosticsOf(
    BlueprintDocument blueprint,
    String code,
  ) =>
      [
        for (final diagnostic in const BlueprintValidator().validate(blueprint))
          if (diagnostic.code == code) diagnostic,
      ];

  test('数据域 ownerRef 指向的角色没有声明该域时阻断', () {
    final blueprint = document(
      roles: [
        role('role.auth', owned: ['data.session']),
      ],
      dataDomains: [
        domain('data.session', 'role.auth'),
        domain('data.account', 'role.auth'),
      ],
    );

    final found = diagnosticsOf(blueprint, 'OWNER-04');
    expect(found, hasLength(1));
    expect(found.single.blocking, isTrue);
    expect(
      found.single.path,
      'architecture.dataDomains.data.account.ownerRef',
    );
    expect(found.single.relatedIds, containsAll(['data.account', 'role.auth']));
    expect(found.single.explanation, contains('data.account'));
    // 已经声明的数据域不重复报。
    expect(
      found.where((item) => item.path.contains('data.session')),
      isEmpty,
    );
  });

  test('角色声明全部自有数据域时不报 OWNER-04', () {
    final blueprint = document(
      roles: [
        role('role.auth', owned: ['data.session', 'data.account']),
      ],
      dataDomains: [
        domain('data.session', 'role.auth'),
        domain('data.account', 'role.auth'),
      ],
    );

    expect(diagnosticsOf(blueprint, 'OWNER-04'), isEmpty);
  });

  test('单值 stateOwnerFor 的历史写法仍被识别', () {
    final blueprint = document(
      roles: [
        role('role.auth', owned: 'data.account'),
      ],
      dataDomains: [
        domain('data.account', 'role.auth'),
      ],
    );

    expect(diagnosticsOf(blueprint, 'OWNER-04'), isEmpty);
  });

  test('别的角色声明该域时由 OWNER-02 报冲突，不重复报 OWNER-04', () {
    final blueprint = document(
      roles: [
        role('role.auth'),
        role('role.other', owned: ['data.account']),
      ],
      dataDomains: [
        domain('data.account', 'role.auth'),
      ],
    );

    expect(diagnosticsOf(blueprint, 'OWNER-02'), hasLength(1));
    expect(diagnosticsOf(blueprint, 'OWNER-04'), isEmpty);
  });

  test('悬空 ownerRef 不在这里重复报', () {
    // 生成器把 ownerRef 写入数据域 refs，悬空引用由 RULE-01 负责；
    // OWNER-04 只核对 owner 角色存在但未声明该域的情况。
    final blueprint = document(
      roles: [
        role('role.auth', owned: ['data.session'])
      ],
      dataDomains: [
        domain('data.account', 'role.ghost'),
      ],
    );

    expect(diagnosticsOf(blueprint, 'OWNER-04'), isEmpty);
  });

  test('放置级写范围可以补充 owner 角色的声明', () {
    final blueprint = document(
      roles: [role('role.auth')],
      dataDomains: [domain('data.account', 'role.auth')],
      placements: [
        placement(
          'placement.auth',
          roleRef: 'role.auth',
          writeDataRefs: const ['data.account'],
        ),
      ],
    );

    expect(diagnosticsOf(blueprint, 'OWNER-04'), isEmpty);
  });

  test('放置级写范围不能越过数据域 owner', () {
    final blueprint = document(
      roles: [role('role.auth'), role('role.other')],
      dataDomains: [domain('data.account', 'role.auth')],
      placements: [
        placement(
          'placement.other',
          roleRef: 'role.other',
          writeDataRefs: const ['data.account'],
        ),
      ],
    );

    final found = diagnosticsOf(blueprint, 'OWNER-07');
    expect(found, hasLength(1));
    expect(found.single.blocking, isTrue);
    expect(found.single.path, contains('writeDataRefs'));
  });
}
