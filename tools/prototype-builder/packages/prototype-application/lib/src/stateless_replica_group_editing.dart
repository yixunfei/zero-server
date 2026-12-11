import 'package:prototype_domain/prototype_domain.dart';

import 'service_assembly_plan.dart';
import 'stateless_replica_group.dart';

/// Applies the same reversible instance-group edit for CLI and board.
class StatelessReplicaGroupEditing {
  const StatelessReplicaGroupEditing();

  BlueprintDocument apply(
      BlueprintDocument current, String id, StatelessReplicaGroup? replacement,
      {required BlueprintDocument base}) {
    if (!identical(current, base)) {
      throw const FormatException('设计已变化，请重新打开副本组配置。');
    }
    if (current.schemaVersion != ModuleInstanceSpec.schemaVersion ||
        !ServiceAssemblyPlan.applies(current)) {
      throw const FormatException('无状态副本组需要 v2 通用服务蓝图。');
    }
    final architecture = current.architecture;
    final candidates =
        architecture.instanceGroups.where((item) => item.id == id).toList();
    if (candidates.length > 1 ||
        candidates.any((item) => !StatelessReplicaGroup.isDeclared(item))) {
      throw const FormatException('已有组声明不唯一或属于另一类规划。');
    }
    final previous = candidates.singleOrNull;
    final previousBudgets =
        previous?.attributes.containsKey(StatelessReplicaGroup.memberNetworkBudgetField) == true
            ? StatelessReplicaGroup.read(previous!).memberNetworkBudgets
            : const <String, Map<String, int>>{};
    if (previousBudgets.keys.any(
        (member) => replacement?.members.contains(member) != true)) {
      throw const FormatException('请先清除待移除成员的网络预算。');
    }
    if (replacement == null && previous == null) {
      throw const FormatException('待移除的无状态副本组不存在。');
    }
    if (replacement != null) {
      final process = replacement.deploymentRef;
      final occupied = {
        current.project.id,
        ...architecture.allObjects
            .where((item) => !identical(item, previous))
            .map((item) => item.id),
        ...architecture.ports.map((item) => item.id),
        ...architecture.moduleInstances.map((item) => item.id),
        ...current.requirements.nodes.map((item) => item.id),
        ...current.requirements.acceptanceCases.map((item) => item.id),
      };
      if (replacement.id != id ||
          occupied.contains(id) ||
          architecture.deployments
                  .where((item) =>
                      item.id == process && isSimpleServiceProcess(item))
                  .length !=
              1 ||
          (previous != null &&
              StatelessReplicaGroup.read(previous).deploymentRef != process)) {
        throw const FormatException('副本组标识需唯一，归属须为一个明确的服务进程。');
      }
      if (architecture.instanceGroups.any((item) =>
          !identical(item, previous) &&
          StatelessReplicaGroup.isDeclared(item) &&
          item.attributes['deploymentRef'] == process)) {
        throw const FormatException('每个进程只允许一个无状态副本组。');
      }
    }
    final json = current.toJson();
    final raw = json['architecture'] as Map<String, dynamic>;
    raw['instanceGroups'] = [
      for (final group in architecture.instanceGroups)
        if (group.id != id) group.toJson(),
    ];
    if (replacement == null) {
      bool refersToGroup(Object? value) => switch (value) {
            List() => value.any(refersToGroup),
            Map() => value.values.any(refersToGroup),
            _ => value == id,
          };
      final design = {...json}..remove('editorView');
      if (refersToGroup(design)) {
        throw const FormatException('副本组仍有设计引用，请先解除引用。');
      }
    } else {
      final declared = replacement.toObject();
      final attributes = {
        ...declared.attributes,
        if (previousBudgets.isNotEmpty)
          StatelessReplicaGroup.memberNetworkBudgetField: previousBudgets,
      };
      raw['instanceGroups'] = [
        for (final group in architecture.instanceGroups)
          if (group.id == id)
            group
                .copyWith(name: declared.name, attributes: attributes)
                .toJson()
          else
            group.toJson(),
        if (previous == null) declared.toJson(),
      ];
    }
    return BlueprintDocument.fromJson(json);
  }

  /// 一次替换一个稳定成员的覆盖，保留其他成员与组的现有配置。
  BlueprintDocument configureMemberNetwork(
    BlueprintDocument current,
    String groupId,
    String member,
    Map<String, int> values, {
    required BlueprintDocument base,
  }) {
    if (!identical(current, base)) {
      throw const FormatException('设计已变化，请重新打开成员网络预算。');
    }
    if (current.schemaVersion != ModuleInstanceSpec.schemaVersion ||
        !ServiceAssemblyPlan.applies(current)) {
      throw const FormatException('成员网络预算需要 v2 通用服务蓝图。');
    }
    final architecture = current.architecture;
    final previous = architecture.instanceGroups
        .where((item) => item.id == groupId)
        .singleOrNull;
    if (previous == null ||
        architecture.allObjects.where((item) => item.id == groupId).length != 1) {
      throw const FormatException('请选择唯一的无状态副本组。');
    }
    final group = StatelessReplicaGroup.read(previous);
    if (!group.members.contains(member)) {
      throw const FormatException('请选择已声明的副本成员。');
    }
    StatelessReplicaGroup.validateMemberNetworkBudget(values);
    final stored = group.memberNetworkBudgets[member] ?? const {};
    if (stored.length == values.length &&
        values.entries.every((entry) => stored[entry.key] == entry.value)) {
      return current;
    }
    final budgets = {...group.memberNetworkBudgets};
    if (values.isEmpty) {
      budgets.remove(member);
    } else {
      budgets[member] = Map.unmodifiable(values);
    }
    final field = StatelessReplicaGroup.memberNetworkBudgetField;
    final attributes = {...previous.attributes}..remove(field);
    if (budgets.isNotEmpty) attributes[field] = budgets;
    final json = current.toJson();
    (json['architecture'] as Map)['instanceGroups'] = [
      for (final item in architecture.instanceGroups)
        (identical(item, previous) ? item.copyWith(attributes: attributes) : item)
            .toJson(),
    ];
    return BlueprintDocument.fromJson(json);
  }
}
