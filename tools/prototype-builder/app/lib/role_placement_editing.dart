import 'package:prototype_domain/prototype_domain.dart';

import 'blueprint_editing.dart';

/// 更新角色放置及其在角色、部署和实例组中的引用视图。
///
/// 只同步放置关系，不迁移数据、不改监听或显式链路；这些对象有各自的
/// 编辑规则。返回新的蓝图，输入对象不变，集合顺序保留。
class RolePlacementEditing {
  const RolePlacementEditing._();

  static ArchitectureBlueprint replace(
    ArchitectureBlueprint source,
    List<BlueprintObject> placements,
    Set<String> affectedRoles,
  ) {
    final knownRoleIds = {for (final role in source.roles) role.id};
    final roleDeployments = <String, Set<String>>{};
    for (final placement in placements) {
      if (placement.kind != 'rolePlacement') continue;
      final role = placement.attributes['roleRef'];
      final deployment = placement.attributes['deploymentRef'];
      if (role is String && deployment is String) {
        roleDeployments.putIfAbsent(role, () => {}).add(deployment);
      }
    }
    return BlueprintEditing.replaceMany(source, {
      ArchitectureCollection.placements: placements,
      ArchitectureCollection.roles: [
        for (final role in source.roles)
          if (affectedRoles.contains(role.id))
            _role(role, source.placements, placements)
          else
            role,
      ],
      ArchitectureCollection.deployments: [
        for (final deployment in source.deployments)
          _host(
            deployment,
            deployment.id,
            affectedRoles,
            roleDeployments,
            knownRoleIds,
          ),
      ],
      ArchitectureCollection.instanceGroups: [
        for (final group in source.instanceGroups)
          _host(
            group,
            group.attributes['deploymentRef']?.toString() ?? group.scopeRef,
            affectedRoles,
            roleDeployments,
            knownRoleIds,
          ),
      ],
    });
  }

  static BlueprintObject _role(
    BlueprintObject role,
    List<BlueprintObject> previous,
    List<BlueprintObject> placements,
  ) {
    final owned = placements
        .where(
          (item) =>
              item.kind == 'rolePlacement' &&
              item.attributes['roleRef'] == role.id,
        )
        .toList(growable: false);
    final ordered = _orderedPlacements(role, owned);
    final oldRefs = <String>{
      ..._strings(role.attributes['placements']),
      if (role.attributes['deploymentRef'] is String)
        role.attributes['deploymentRef'] as String,
      for (final item in previous)
        if (item.attributes['roleRef'] == role.id) item.id,
      for (final item in previous)
        if (item.attributes['roleRef'] == role.id &&
            item.attributes['deploymentRef'] is String)
          item.attributes['deploymentRef'] as String,
    };
    final attributes = <String, dynamic>{
      ...role.attributes,
      'placements': [for (final item in ordered) item.id],
    };
    if (owned.isEmpty) {
      attributes.remove('deploymentRef');
    } else {
      attributes['deploymentRef'] = ordered.first.attributes['deploymentRef'];
    }
    return role.copyWith(
      attributes: attributes,
      refs: <String>{
        for (final ref in role.refs)
          if (!oldRefs.contains(ref)) ref,
        for (final item in ordered)
          if (item.attributes['deploymentRef'] is String)
            item.attributes['deploymentRef'] as String,
        for (final item in ordered) item.id,
      }.toList(growable: false),
    );
  }

  /// 顶层对象可被序列化器排序；角色的首选放置由角色已保存的顺序决定。
  static List<BlueprintObject> _orderedPlacements(
    BlueprintObject role,
    List<BlueprintObject> owned,
  ) {
    final byId = {for (final placement in owned) placement.id: placement};
    final preferred = _strings(
      role.attributes['placements'],
    ).where(byId.containsKey).toSet();
    if (preferred.isEmpty) {
      final legacy = role.attributes['deploymentRef'];
      for (final placement in owned) {
        if (placement.attributes['deploymentRef'] == legacy) {
          preferred.add(placement.id);
          break;
        }
      }
    }
    return [
      for (final id in preferred) byId[id]!,
      for (final placement in owned)
        if (!preferred.contains(placement.id)) placement,
    ];
  }

  static BlueprintObject _host(
    BlueprintObject host,
    String? deployment,
    Set<String> affectedRoles,
    Map<String, Set<String>> roleDeployments,
    Set<String> knownRoleIds,
  ) {
    final assigned = {
      for (final role in affectedRoles)
        if (roleDeployments[role]?.contains(deployment) == true) role,
    };
    final original = {
      ..._strings(host.attributes['roleRefs']),
      for (final ref in host.refs)
        if (knownRoleIds.contains(ref)) ref,
    };
    if (assigned.isEmpty &&
        !original.any(affectedRoles.contains) &&
        !host.refs.any(affectedRoles.contains)) {
      return host;
    }
    final roleRefs = <String>{
      for (final role in original)
        if (!affectedRoles.contains(role)) role,
      ...assigned,
    };
    return host.copyWith(
      attributes: {
        ...host.attributes,
        'roleRefs': roleRefs.toList(growable: false),
        if (host.kind == 'deployment') 'emptyDeployment': roleRefs.isEmpty,
      },
      refs: <String>{
        for (final ref in host.refs)
          if (!affectedRoles.contains(ref)) ref,
        ...assigned,
      }.toList(growable: false),
    );
  }

  static List<String> _strings(Object? value) =>
      value is List ? value.whereType<String>().toList() : const [];
}
