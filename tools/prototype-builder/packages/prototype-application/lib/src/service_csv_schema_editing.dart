import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'config_csv_schema.dart';
import 'project_generation.dart';
import 'service_assembly_plan.dart';

/// Replaces the explicit startup-table schema as one reversible blueprint edit.
class ServiceCsvSchemaEditing {
  const ServiceCsvSchemaEditing();

  BlueprintDocument apply(BlueprintDocument current, ConfigCsvSchema? schema,
      {required BlueprintDocument base}) {
    if (!identical(current, base)) {
      throw const FormatException('设计已变化，请重新打开 CSV 表结构编辑。');
    }
    if (current.schemaVersion != ModuleInstanceSpec.schemaVersion ||
        !ServiceAssemblyPlan.applies(current)) {
      throw const FormatException('CSV 模块表结构需要 schema 2.0.0 通用服务蓝图。');
    }
    if (schema == null && current.architecture.moduleInstances.any((module) =>
        CsvConfigModule.matches(module.definitionRef, module.providerRef))) {
      throw const FormatException('请先移除使用表结构的 CSV 启动表模块。');
    }
    final previous = current.architecture.configSets;
    if (previous.isNotEmpty) {
      try {
        ConfigCsvSchema.fromObjects(previous);
      } on ProjectGenerationException {
        throw const FormatException('已有配置对象包含独立策略，请保留并单独处理其归属。');
      }
    }
    final previousIds = previous.map((table) => table.id).toSet();
    final tables = schema?.tables ?? const <ConfigCsvTable>[];
    final nextIds = tables.map((table) => table.id).toSet();
    final removedIds = previousIds.difference(nextIds);
    final occupied = {
      current.project.id,
      ...current.architecture.allObjects
          .where((object) => object.kind != 'configSet' || !previousIds.contains(object.id))
          .map((object) => object.id),
      ...current.architecture.moduleInstances.map((module) => module.id),
      ...current.architecture.ports.map((port) => port.id),
      ...current.requirements.nodes.map((node) => node.id),
      ...current.requirements.acceptanceCases.map((item) => item.id),
    };
    if (nextIds.any(occupied.contains)) {
      throw const FormatException('CSV 表标识与现有设计对象冲突。');
    }
    final json = current.toJson();
    final architecture = json['architecture'] as Map<String, dynamic>;
    architecture['configSets'] = <Object>[];
    bool referencesRemoved(Object? value) => switch (value) {
          List() => value.any(referencesRemoved),
          Map() => value.values.any(referencesRemoved),
          _ => removedIds.contains(value),
        };
    if (removedIds.isNotEmpty && referencesRemoved(json)) {
      throw const FormatException('待移除的 CSV 表仍被其他设计引用，请先解除引用。');
    }
    final names = {for (final table in previous) table.id: table.name};
    architecture['configSets'] = [
      for (final table in tables)
        table.toObject().copyWith(name: names[table.id] ?? table.name).toJson(),
    ];
    return BlueprintDocument.fromJson(json);
  }
}
