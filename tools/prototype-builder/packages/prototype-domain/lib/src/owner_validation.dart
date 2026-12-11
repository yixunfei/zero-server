import 'models.dart';
import 'placement_owners.dart';

/// 解析角色声明的状态作用域。
///
/// 兼容单值（历史能力契约 ID）和列表（数据域 ID）两种写法；返回值与声明
/// 顺序一致、不可变，且不按数据域过滤——调用方自行判断哪些 ID 是数据域。
List<String> _declaredStateDomains(BlueprintObject role) {
  final raw = role.attributes['stateOwnerFor'];
  if (raw is List) {
    return List.unmodifiable(raw.map((value) => value.toString()));
  }
  if (raw is String) return List.unmodifiable([raw]);
  return const [];
}

/// 校验状态 owner 的唯一性与双向声明一致性。
///
/// 每个状态 scope 只能有一个写 owner；读模型、缓存和审计副本不得成为隐式
/// 写 owner。两个方向都必须核对：
///
/// 1. 角色声明拥有某数据域时，该数据域的 `ownerRef` 必须是它（`OWNER-02`）。
/// 2. 数据域的 `ownerRef` 指向某个角色时，必须至少有一个角色声明拥有该域
///    （`OWNER-04`）；否则写事实没有可核对的状态所有者。
///
/// 返回按角色声明顺序和蓝图数据域顺序生成的诊断列表，可变、不排序。
/// 若已有别的角色声明了该域，方向 1 已经报出冲突，这里不再重复报方向 2。
List<Diagnostic> validateStateOwners(ArchitectureBlueprint architecture) {
  final out = <Diagnostic>[];
  final rolesById = {for (final role in architecture.roles) role.id: role};
  final dataOwners = {
    for (final domain in architecture.dataDomains)
      domain.id: domain.attributes['ownerRef']?.toString(),
  };
  final claimed = <String, String>{};
  final declaredBy = <String, Set<String>>{};
  for (final role in architecture.roles) {
    for (final domainRef in _declaredStateDomains(role)) {
      final dataOwner = dataOwners[domainRef];
      if (dataOwner != null && dataOwner != role.id) {
        out.add(
          Diagnostic(
            code: 'OWNER-02',
            severity: DiagnosticSeverity.error,
            path: 'architecture.roles.${role.id}.stateOwnerFor',
            relatedIds: [role.id, domainRef, dataOwner],
            explanation: '角色 ${role.id} 声明负责写入 $domainRef，'
                '但数据域将写入职责分配给了 $dataOwner。',
            suggestions: const ['统一角色和数据域的写入归属，或移除重复声明。'],
            blocking: true,
          ),
        );
      }
      final previous = claimed[domainRef];
      if (previous != null && previous != role.id) {
        out.add(
          Diagnostic(
            code: 'OWNER-02',
            severity: DiagnosticSeverity.error,
            path: 'architecture.roles.${role.id}.stateOwnerFor',
            relatedIds: [previous, role.id, domainRef],
            explanation: '$previous 与 ${role.id} 都声明负责写入 $domainRef。',
            suggestions: const ['只保留一个负责写入的角色，其他角色通过只读视图或消息获取数据。'],
            blocking: true,
          ),
        );
      } else {
        claimed[domainRef] = role.id;
      }
      if (dataOwner != null) {
        declaredBy.putIfAbsent(domainRef, () => <String>{}).add(role.id);
      }
    }
  }

  // 新版蓝图把读写范围下沉到放置，允许同一角色在不同区域承担不同数据职责。
  // 放置声明只补充“谁可以写”事实，不替代历史 stateOwnerFor 的双向核对。
  for (final placement in architecture.placements) {
    if (placement.kind != 'rolePlacement') continue;
    final roleRef = placement.attributes['roleRef']?.toString().trim();
    if (roleRef == null || roleRef.isEmpty) continue;
    final writeRefs = placementWriteDataRefs(placement);
    if (writeRefs == null) continue;
    for (final domainRef in writeRefs) {
      final dataOwner = dataOwners[domainRef];
      if (dataOwner == null) continue;
      declaredBy.putIfAbsent(domainRef, () => <String>{}).add(roleRef);
      if (dataOwner == roleRef) continue;
      out.add(
        Diagnostic(
          code: 'OWNER-07',
          severity: DiagnosticSeverity.error,
          path: 'architecture.placements.${placement.id}.writeDataRefs',
          relatedIds: [placement.id, roleRef, domainRef, dataOwner],
          explanation: '放置 ${placement.id} 声明写入 $domainRef，'
              '但数据域的写入职责属于 $dataOwner。',
          suggestions: const ['把该数据域移到 owner 角色的放置，或修正 ownerRef。'],
          blocking: true,
        ),
      );
    }
  }
  for (final entry in dataOwners.entries) {
    final ownerRef = entry.value;
    if (ownerRef == null || ownerRef.isEmpty) continue;
    // 生成器把 ownerRef 同时写入数据域 refs；悬空引用由 RULE-01 报。
    // OWNER-04 只核对 owner 角色存在、但没有声明该域的情况。
    if (!rolesById.containsKey(ownerRef)) continue;
    final declarers = declaredBy[entry.key];
    if (declarers != null && declarers.isNotEmpty) continue;
    out.add(
      Diagnostic(
        code: 'OWNER-04',
        severity: DiagnosticSeverity.error,
        path: 'architecture.dataDomains.${entry.key}.ownerRef',
        relatedIds: [entry.key, ownerRef],
        explanation: '数据域 ${entry.key} 将写入职责分配给了 $ownerRef，'
            '但该角色没有声明负责维护这份数据。',
        suggestions: [
          '在 $ownerRef 的 stateOwnerFor 中声明该数据域。',
          '或将 ownerRef 指向实际负责写入的角色；只读视图和副本不能承担写入职责。',
        ],
        blocking: true,
      ),
    );
  }
  return out;
}
