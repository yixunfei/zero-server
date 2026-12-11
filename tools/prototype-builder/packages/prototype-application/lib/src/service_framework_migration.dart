import 'dart:convert';

import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'project_generation.dart';
import 'service_assembly_plan.dart';
import 'service_configuration.dart';
import 'service_material_reference.dart';
import 'service_source_review.dart';

enum LegacyServiceModule {
  otlp(
    ServiceDesign.otlpTraceAttribute,
    ModuleInstanceSpec.otlpTraceDefinitionRef,
    ModuleInstanceSpec.otlpTraceProviderRef,
    'otlp-trace',
    '本机 OTLP 出口',
    serviceTraceParameterPrefix,
    'contract.serviceTraceOtlp',
  ),
  nacos(
    ServiceDesign.discoveryAttribute,
    ModuleInstanceSpec.nacosDiscoveryDefinitionRef,
    ModuleInstanceSpec.nacosDiscoveryProviderRef,
    'nacos-discovery',
    'Nacos 发现',
    serviceDiscoveryParameterPrefix,
    'contract.serviceDiscovery',
  );

  const LegacyServiceModule(
      this.attribute,
      this.definitionRef,
      this.providerRef,
      this.idSuffix,
      this.label,
      this.parameterPrefix,
      this.contractPrefix);

  final String attribute;
  final String definitionRef;
  final String providerRef;
  final String idSuffix;
  final String label;
  final String parameterPrefix;
  final String contractPrefix;
}

/// 显式替换一个职责的旧开关，沿用该职责的配置、进程和来源重审流程。
class ServiceFrameworkMigration {
  const ServiceFrameworkMigration();

  ServiceFrameworkMigrationPreview preview(
      BlueprintDocument base, String roleId, LegacyServiceModule kind) {
    if (base.schemaVersion != ModuleInstanceSpec.schemaVersion) {
      throw const FormatException('请先预览并接受蓝图的 schema 2.0.0 升级。');
    }
    final architecture = base.architecture;
    final role =
        architecture.roles.where((role) => role.id == roleId).singleOrNull;
    if (role?.attributes[kind.attribute] != true) {
      throw FormatException('所选职责没有启用的旧${kind.label}声明。');
    }
    final module = ModuleInstanceSpec(
      id: '$roleId.${kind.idSuffix}',
      name: kind.label,
      definitionRef: kind.definitionRef,
      providerRef: kind.providerRef,
      ownerRef: roleId,
    );
    final occupied = {
      base.project.id,
      ...architecture.allObjects.map((item) => item.id),
      ...architecture.ports.map((item) => item.id),
      ...architecture.moduleInstances.map((item) => item.id),
      ...base.requirements.nodes.map((item) => item.id),
      ...base.requirements.acceptanceCases.map((item) => item.id),
    };
    if (!ModuleInstanceSpec.isValidId(module.id) ||
        occupied.contains(module.id)) {
      throw FormatException('派生模块 ID ${module.id} 无效或已被使用。');
    }
    final before = _resolve(base);
    final json = base.toJson();
    final graph = json['architecture'] as Map<String, dynamic>;
    graph['roles'] = [
      for (final item in architecture.roles)
        (item.id == roleId
                ? item.copyWith(
                    attributes: {...item.attributes}..remove(kind.attribute))
                : item)
            .toJson(),
    ];
    graph['moduleInstances'] = [...architecture.moduleInstances, module]
        .map((item) => item.toJson())
        .toList();
    final revised = BlueprintDocument.fromJson(json);
    final after = _resolve(revised);
    final parameters = before.configurations[roleId]!.values.values.where(
        (value) => value.parameter.path.startsWith(kind.parameterPrefix));
    final process = after.processFor(roleId);
    final consumers = kind == LegacyServiceModule.otlp
        ? after.otlpServices
        : after.discoveryServices;
    final beforeDiscovery =
        kind == LegacyServiceModule.nacos ? _nacosImpact(before, roleId) : null;
    if (!consumers.contains(roleId) ||
        process != before.processFor(roleId) ||
        (beforeDiscovery != null &&
            jsonEncode(beforeDiscovery) !=
                jsonEncode(_nacosImpact(after, roleId))) ||
        parameters.any((value) {
          final updated =
              after.configurations[roleId]?.values[value.parameter.path];
          return updated == null ||
              updated.allowsOverride != value.allowsOverride ||
              jsonEncode(updated.toJson()) != jsonEncode(value.toJson());
        })) {
      throw FormatException('迁移改变了${kind.label}的运行归属、引用或有效配置。');
    }
    return ServiceFrameworkMigrationPreview._(
        base, revised, module, kind, process, parameters, beforeDiscovery);
  }

  NacosMigrationImpact _nacosImpact(ServiceAssemblyPlan plan, String role) {
    final material = plan
        .materialReferences['$role.${ServiceMaterialReference.discoveryField}'];
    if (material == null) throw const FormatException('Nacos 装配缺少材料引用。');
    return NacosMigrationImpact._(material.externalKey, [
      for (final endpoint in plan.endpoints[role]!)
        if (const {'tcp', 'websocket'}
            .contains(endpoint.attributes['transport']))
          endpoint.id,
    ], [
      for (final call in plan.calls)
        if (call.discoverTarget && (call.source == role || call.target == role))
          call.id,
    ]);
  }

  ServiceAssemblyPlan _resolve(BlueprintDocument document) {
    // 重审前保留原来源锁。校验副本只移除可识别的既有来源和绑定。
    final BlueprintDocument unbound;
    try {
      unbound = const ServiceSourceReviewPreparation().unbound(document);
    } on ProjectGenerationException catch (error) {
      throw FormatException(error.message);
    }
    final plan = ServiceAssemblyPlan.resolve(unbound);
    if (!plan.valid) {
      final issue = plan.diagnostics.firstWhere((item) => item.blocking);
      throw FormatException('${issue.path} · ${issue.explanation}');
    }
    return plan;
  }
}

/// UI 和 CLI 展示同一映射及有效配置，并确认同一个不可变编辑基线。
class ServiceFrameworkMigrationPreview {
  final BlueprintDocument _base;
  final BlueprintDocument _revised;
  final ModuleInstanceSpec module;
  final LegacyServiceModule kind;
  final String? process;
  final List<EffectiveServiceParameter> parameters;
  final NacosMigrationImpact? discovery;

  ServiceFrameworkMigrationPreview._(
      this._base,
      this._revised,
      this.module,
      this.kind,
      this.process,
      Iterable<EffectiveServiceParameter> parameters,
      this.discovery)
      : parameters = List.unmodifiable(parameters);

  BlueprintDocument accept(BlueprintDocument current) {
    if (!identical(_base, current)) {
      throw FormatException('蓝图已变化，请重新预览${kind.label}迁移。');
    }
    return _revised;
  }

  Map<String, Object?> toJson() => {
        'legacyRef': 'architecture.roles.${module.ownerRef}.${kind.attribute}',
        'module': module.toJson(),
        'process': process,
        'contractRef': '${kind.contractPrefix}.${module.ownerRef}',
        if (discovery case final impact?) 'discovery': impact.toJson(),
        'parameters': {
          for (final value in parameters)
            '${module.ownerRef}.${value.parameter.path}': {
              ...value.toJson(),
              'allowsOverride': value.allowsOverride,
            },
        },
      };
}

class NacosMigrationImpact {
  final String materialKey;
  final List<String> endpoints;
  final List<String> kafkaCalls;

  NacosMigrationImpact._(
      this.materialKey, Iterable<String> endpoints, Iterable<String> kafkaCalls)
      : endpoints = List.unmodifiable(endpoints),
        kafkaCalls = List.unmodifiable(kafkaCalls);

  Map<String, Object> toJson() => {
        'materialKey': materialKey,
        'endpoints': endpoints,
        'kafkaCalls': kafkaCalls,
      };
}
