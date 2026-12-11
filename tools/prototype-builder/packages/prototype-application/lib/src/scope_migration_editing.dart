import 'package:prototype_domain/prototype_domain.dart';

/// 维护蓝图中的迁移意图，不取得运行资源。
class ScopeMigrationEditing {
  const ScopeMigrationEditing();

  BlueprintDocument save(BlueprintDocument blueprint, ScopeMigrationSpec spec) {
    _requireV2(blueprint);
    final current = ScopeMigrationSpec.readAll(blueprint);
    return _replace(blueprint, [
      for (final existing in current)
        if (existing.id != spec.id) existing,
      spec,
    ]);
  }

  BlueprintDocument remove(BlueprintDocument blueprint, String id) {
    _requireV2(blueprint);
    final current = ScopeMigrationSpec.readAll(blueprint);
    if (!current.any((spec) => spec.id == id)) {
      throw const FormatException('迁移意图已移除或标识失效。');
    }
    return _replace(blueprint, current.where((spec) => spec.id != id));
  }

  void _requireV2(BlueprintDocument blueprint) {
    if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion) {
      throw const FormatException('迁移意图需要 schema 2.0.0。');
    }
  }

  BlueprintDocument _replace(
    BlueprintDocument blueprint,
    Iterable<ScopeMigrationSpec> specs,
  ) {
    final migrations = specs.map((spec) => spec.toJson()).toList();
    final json = blueprint.toJson();
    final extensions = {...blueprint.extensions};
    if (migrations.isEmpty) {
      extensions.remove(ScopeMigrationSpec.extensionKey);
    } else {
      extensions[ScopeMigrationSpec.extensionKey] = migrations;
    }
    final next = BlueprintDocument.fromJson({
      ...json,
      'extensions': extensions,
    });
    ScopeMigrationSpec.readAll(next);
    return next;
  }
}
