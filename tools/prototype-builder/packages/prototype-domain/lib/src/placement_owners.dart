import 'models.dart';

/// 读取放置上声明的数据域引用。
///
/// `null` 表示蓝图没有提供该字段，调用方可据此保留旧版角色级回退；空列表
/// 表示明确声明该放置没有对应的读写范围。字符串形式也会被接受，便于读取
/// 早期手工蓝图，返回值始终去除空白、去重且保持原顺序。
List<String>? placementDataRefs(BlueprintObject placement, String attribute) {
  if (!placement.attributes.containsKey(attribute)) return null;
  final raw = placement.attributes[attribute];
  final values = raw is List
      ? raw
      : raw is String
          ? [raw]
          : const <Object?>[];
  final seen = <String>{};
  final result = <String>[];
  for (final value in values) {
    final ref = value.toString().trim();
    if (ref.isEmpty || !seen.add(ref)) continue;
    result.add(ref);
  }
  return List.unmodifiable(result);
}

/// 放置声明的写入数据域；未声明时返回 `null`，明确空列表返回空集合。
List<String>? placementWriteDataRefs(BlueprintObject placement) =>
    placementDataRefs(placement, 'writeDataRefs');

/// 放置声明的读取数据域；未声明时返回 `null`，明确空列表返回空集合。
List<String>? placementReadDataRefs(BlueprintObject placement) =>
    placementDataRefs(placement, 'readDataRefs');

/// 放置标识：角色 + 部署 + 作用域。
///
/// 校验器（PLACEMENT-03）与放置编辑器都使用这一条定义判断“是不是同一条
/// 放置”，避免两处各写一份拼接规则。任一引用缺失时返回 null：这类放置由
/// PLACEMENT-02 阻断，不参与重复判定。
String? placementIdentityKey({
  required Object? roleRef,
  required Object? deploymentRef,
  required Object? scopeRef,
}) {
  final role = _nonEmpty(roleRef);
  final deployment = _nonEmpty(deploymentRef);
  final scope = _nonEmpty(scopeRef);
  if (role == null || deployment == null || scope == null) return null;
  return '$role|$deployment|$scope';
}

/// 从放置对象读取标识。
String? placementObjectIdentityKey(BlueprintObject placement) =>
    placementIdentityKey(
      roleRef: placement.attributes['roleRef'],
      deploymentRef: placement.attributes['deploymentRef'],
      scopeRef: placement.attributes['scopeRef'],
    );

/// 活跃写 owner 的归属键：角色 + 作用域 + 分片/租约键。
///
/// `active`、`shard`、`lease` 都争夺写所有权；备副本、读模型和无状态放置
/// 不参与 OWNER-03 判定。分片/租约模式必须带 `shardKey`/`leaseKey` 才能
/// 区分同一作用域内的不同分片；缺失时退化为角色 + 作用域，由 OWNER-05
/// 报告“无法定位分片”。
String? placementOwnerKey({
  required Object? roleRef,
  required Object? scopeRef,
  required bool active,
  required Object? ownerMode,
  Object? shardKey,
  Object? leaseKey,
}) {
  if (!active) return null;
  final role = _nonEmpty(roleRef);
  final scope = _nonEmpty(scopeRef);
  if (role == null || scope == null) return null;
  return switch (ownerMode?.toString()) {
    'active' => '$role|$scope',
    'shard' => _partitionKey(role, scope, 'shard', shardKey),
    'lease' => _partitionKey(role, scope, 'lease', leaseKey),
    _ => null,
  };
}

String _partitionKey(
  String role,
  String scope,
  String mode,
  Object? partition,
) {
  final key = _nonEmpty(partition);
  return key == null ? '$role|$scope|$mode' : '$role|$scope|$mode:$key';
}

/// 从放置对象读取活跃写 owner 归属键；`active` 缺省视为 true。
String? placementObjectOwnerKey(BlueprintObject placement) =>
    placementWriteDataRefs(placement)?.isEmpty == true
        ? null
        : placementOwnerKey(
            roleRef: placement.attributes['roleRef'],
            scopeRef: placement.attributes['scopeRef'],
            active: placement.attributes['active'] != false,
            ownerMode: placement.attributes['stateOwnerMode'],
            shardKey: placement.attributes['shardKey'],
            leaseKey: placement.attributes['leaseKey'],
          );

/// 返回与给定放置标识重复的既有放置；不修改任何对象。
List<BlueprintObject> placementIdentityConflicts(
  Iterable<BlueprintObject> placements, {
  required String? identityKey,
  String? ignorePlacementId,
}) {
  if (identityKey == null) return const [];
  return [
    for (final placement in placements)
      if (placement.id != ignorePlacementId &&
          placementObjectIdentityKey(placement) == identityKey)
        placement,
  ];
}

/// 返回与给定归属键争夺同一活跃写 owner 的既有放置；不修改任何对象。
///
/// 未提供写范围时保守地视为覆盖全部角色状态；明确空列表不参与争抢，
/// 两侧都明确范围时只在数据域交集非空时冲突。
List<BlueprintObject> placementOwnerConflicts(
  Iterable<BlueprintObject> placements, {
  required String? ownerKey,
  List<String>? writeDataRefs,
  String? ignorePlacementId,
}) {
  if (ownerKey == null || writeDataRefs?.isEmpty == true) return const [];
  return [
    for (final placement in placements)
      if (placement.id != ignorePlacementId &&
          placementObjectOwnerKey(placement) == ownerKey &&
          _writeScopesOverlap(writeDataRefs, placementWriteDataRefs(placement)))
        placement,
  ];
}

bool _writeScopesOverlap(List<String>? left, List<String>? right) {
  if (left?.isEmpty == true || right?.isEmpty == true) return false;
  if (left == null || right == null) return true;
  return left.any(right.contains);
}

String? _nonEmpty(Object? value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}
