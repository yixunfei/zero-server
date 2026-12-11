import 'models.dart';
import 'placement_owners.dart';

/// 角色放置的结构、数据范围与写入所有权校验。
///
/// 只读取输入蓝图并返回有序、可变诊断列表，不修改蓝图，也不依赖共享状态。
class PlacementValidator {
  const PlacementValidator();

  List<String> _stringList(Object? raw) => raw is List
      ? [for (final value in raw) value.toString()]
      : const <String>[];

  /// 核对角色放置及兼容视图；缺省字段保留旧蓝图的解释规则。
  List<Diagnostic> validate(ArchitectureBlueprint architecture) {
    final out = <Diagnostic>[];
    final roles = {for (final role in architecture.roles) role.id: role};
    final deployments = {for (final item in architecture.deployments) item.id};
    final scopeIds = architecture.regions.map((item) => item.id).toSet();
    final seen = <String, String>{};
    final deploymentsByRole = <String, Set<String>>{};
    final checkedOwners = <BlueprintObject>[];
    for (final placement in architecture.placements) {
      if (placement.kind != 'rolePlacement') continue;
      _validateReferences(
          placement, roles, deployments, scopeIds, deploymentsByRole, out);
      _validateIdentity(placement, seen, out);
      _validateOwner(placement, checkedOwners, out);
    }
    _validateCompatibility(architecture, deploymentsByRole, out);
    _validateDataRefs(architecture, out);
    return out;
  }

  /// 区域、角色与部署必须真实存在，并记录合法部署集合供兼容视图核对。
  void _validateReferences(
      BlueprintObject placement,
      Map<String, BlueprintObject> roles,
      Set<String> deployments,
      Set<String> scopeIds,
      Map<String, Set<String>> deploymentsByRole,
      List<Diagnostic> out) {
    final roleRef = placement.attributes['roleRef']?.toString();
    final deploymentRef = placement.attributes['deploymentRef']?.toString();
    final scopeRef = placement.attributes['scopeRef']?.toString();
    final invalid = <String>[
      if (roleRef == null || !roles.containsKey(roleRef)) 'roleRef=$roleRef',
      if (deploymentRef == null || !deployments.contains(deploymentRef))
        'deploymentRef=$deploymentRef',
      if (scopeRef == null || !scopeIds.contains(scopeRef))
        'scopeRef=$scopeRef',
    ];
    if (invalid.isNotEmpty) {
      out.add(
        Diagnostic(
          code: 'PLACEMENT-02',
          severity: DiagnosticSeverity.error,
          path: 'architecture.placements.${placement.id}',
          relatedIds: [
            placement.id,
            if (roleRef != null) roleRef,
            if (deploymentRef != null) deploymentRef,
            if (scopeRef != null) scopeRef,
          ],
          explanation: '角色放置引用了不存在的角色、部署或作用域：'
              '${invalid.join('，')}。',
          suggestions: const [
            '创建被引用的角色/部署/区域，或删除该放置。',
            '不要用部署定位代替职责，也不要让放置悬空。',
          ],
          blocking: true,
        ),
      );
    }
    if (roleRef != null &&
        roles.containsKey(roleRef) &&
        deploymentRef != null &&
        deployments.contains(deploymentRef)) {
      deploymentsByRole
          .putIfAbsent(roleRef, () => <String>{})
          .add(deploymentRef);
    }
    if (placement.scope != ScopeKind.placement) {
      out.add(
        Diagnostic(
          code: 'PLACEMENT-05',
          severity: DiagnosticSeverity.error,
          path: 'architecture.placements.${placement.id}.scope',
          relatedIds: [placement.id],
          explanation: '角色放置对象的 scope 必须是 placement。',
          suggestions: const ['把该项移入 roles/deployments 或修正 scope。'],
          blocking: true,
        ),
      );
    }
  }

  /// 同一角色、部署与区域的放置标识不可重复。
  void _validateIdentity(BlueprintObject placement, Map<String, String> seen,
      List<Diagnostic> out) {
    final placementKey = placementObjectIdentityKey(placement);
    final previous = placementKey == null ? null : seen[placementKey];
    if (previous != null) {
      out.add(
        Diagnostic(
          code: 'PLACEMENT-03',
          severity: DiagnosticSeverity.error,
          path: 'architecture.placements.${placement.id}',
          relatedIds: [previous, placement.id],
          explanation: '同一角色在同一部署和作用域上有重复放置。',
          suggestions: const ['合并重复放置，或改用不同作用域表达分片。'],
          blocking: true,
        ),
      );
    } else if (placementKey != null) {
      seen[placementKey] = placement.id;
    }
  }

  /// 写放置须能定位其分片或租约，并按实际数据写范围核对冲突。
  void _validateOwner(BlueprintObject placement,
      List<BlueprintObject> checkedOwners, List<Diagnostic> out) {
    final roleRef = placement.attributes['roleRef']?.toString();
    final active = placement.attributes['active'] != false;
    final ownerMode = placement.attributes['stateOwnerMode']?.toString();
    if (active &&
        placementWriteDataRefs(placement)?.isEmpty != true &&
        (ownerMode == 'shard' || ownerMode == 'lease')) {
      final keyName = ownerMode == 'shard' ? 'shardKey' : 'leaseKey';
      final keyValue = placement.attributes[keyName];
      if (keyValue == null || keyValue.toString().trim().isEmpty) {
        out.add(
          Diagnostic(
            code: 'OWNER-05',
            severity: DiagnosticSeverity.gap,
            path: 'architecture.placements.${placement.id}.$keyName',
            relatedIds: [placement.id, if (roleRef != null) roleRef],
            explanation: '$ownerMode 写 owner 没有声明 $keyName；'
                '无法区分同一作用域内的多个分片或租约，也无法确认每份状态只有一个活跃写入者。',
            suggestions: [
              '为放置补 $keyName（例如 userId、roomId、worldId、leaseKey）。',
              '或把模式改为 active 并确认该作用域只有一个写 owner。',
            ],
            blocking: false,
          ),
        );
      }
    }
    final ownerKey = placementObjectOwnerKey(placement);
    if (ownerKey != null) {
      final previousActive = placementOwnerConflicts(
        checkedOwners,
        ownerKey: ownerKey,
        writeDataRefs: placementWriteDataRefs(placement),
      ).firstOrNull?.id;
      if (previousActive != null) {
        out.add(
          Diagnostic(
            code: 'OWNER-03',
            severity: DiagnosticSeverity.error,
            path: 'architecture.placements.${placement.id}',
            relatedIds: [previousActive, placement.id],
            explanation: '同一角色在同一作用域上有两个活跃写 owner；'
                '旧 epoch 或备副本必须标记为 passive。',
            suggestions: const [
              '把非活跃放置的 stateOwnerMode 改为 passive。',
              '或为分片使用不同的 scopeRef。',
            ],
            blocking: true,
          ),
        );
      }
      checkedOwners.add(placement);
    }
  }

  /// 兼容部署由角色放置引用顺序决定，顶层对象物理排序不携带业务顺序。
  void _validateCompatibility(ArchitectureBlueprint architecture,
      Map<String, Set<String>> deploymentsByRole, List<Diagnostic> out) {
    for (final role in architecture.roles) {
      final legacyRef = role.attributes['deploymentRef']?.toString();
      final actualDeployments = deploymentsByRole[role.id];
      final placementsById = {
        for (final placement in architecture.placements)
          placement.id: placement,
      };
      final orderedPlacements = _stringList(role.attributes['placements']);
      final firstPlacement = orderedPlacements
          .map((ref) => placementsById[ref])
          .whereType<BlueprintObject>()
          .where((placement) => placement.attributes['roleRef'] == role.id)
          .firstOrNull;
      final firstDeployment =
          firstPlacement?.attributes['deploymentRef']?.toString();
      if (legacyRef == null ||
          actualDeployments == null ||
          (firstDeployment == null
              ? actualDeployments.contains(legacyRef)
              : legacyRef == firstDeployment)) {
        continue;
      }
      out.add(
        Diagnostic(
          code: 'PLACEMENT-04',
          severity: DiagnosticSeverity.error,
          path: 'architecture.roles.${role.id}.deploymentRef',
          relatedIds: [role.id],
          explanation: firstDeployment == null
              ? '角色的兼容字段 deploymentRef 不属于实际放置：$legacyRef。'
              : '角色的兼容字段 deploymentRef 与首个放置引用不一致：'
                  '$legacyRef ≠ $firstDeployment。',
          suggestions: const [
            '按角色 placements 引用顺序设置首个部署；未声明顺序时使用任一实际放置。',
          ],
          blocking: true,
        ),
      );
    }
  }

  /// 校验放置级数据读写范围。
  ///
  /// 读写范围是可选字段，以兼容 1.2.0 及更早蓝图。字段存在时必须引用真实
  /// 数据域；读写列表可以重叠，表示该放置既修改又读取同一数据。未提供字段
  /// 的旧放置仍由角色级状态声明和全局写区域规则解释。
  void _validateDataRefs(
    ArchitectureBlueprint architecture,
    List<Diagnostic> out,
  ) {
    final dataIds = architecture.dataDomains.map((domain) => domain.id).toSet();
    for (final placement in architecture.placements) {
      if (placement.kind != 'rolePlacement') continue;
      final writeRefs = placementWriteDataRefs(placement);
      final readRefs = placementReadDataRefs(placement);
      if (writeRefs == null && readRefs == null) continue;
      final invalid = <String>{
        for (final ref in [...?writeRefs, ...?readRefs])
          if (!dataIds.contains(ref)) ref,
      };
      final active = placement.attributes['active'] != false;
      final problems = <String>[
        if (invalid.isNotEmpty) '未知数据域：${invalid.join('、')}',
        if (!active && writeRefs != null && writeRefs.isNotEmpty)
          '非活跃放置仍声明写入范围：${writeRefs.join('、')}',
      ];
      if (problems.isEmpty) continue;
      out.add(
        Diagnostic(
          code: 'PLACEMENT-08',
          severity: DiagnosticSeverity.error,
          path: 'architecture.placements.${placement.id}',
          relatedIds: [placement.id, ...invalid],
          explanation: '放置级数据读写范围不完整：${problems.join('；')}。',
          suggestions: const [
            '读写字段只填写已定义的数据域 ID。',
            '备放置不应声明写入范围；只读副本保留 readDataRefs 即可。',
          ],
          blocking: true,
        ),
      );
    }
  }
}
