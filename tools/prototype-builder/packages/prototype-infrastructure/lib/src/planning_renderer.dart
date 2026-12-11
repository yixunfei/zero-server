import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 将组合结果渲染为设计资料包，不下载来源、不执行命令、不产生运行源码。
class PlanOnlyProjectRenderer implements ProjectRendererPort {
  const PlanOnlyProjectRenderer();

  /// [blueprint]、[plan]、[catalog] 为同次组合输入；同步无 I/O，不修改输入。
  /// 返回文件按路径排序且不可变。敏感配置、绝对来源路径或清单不一致时抛出
  /// [ProjectGenerationException]；非法 schema 抛出 [BlueprintSchemaException]。
  @override
  GeneratedProject render(
    BlueprintDocument blueprint,
    CompositionPlan plan,
    CatalogSnapshot catalog,
  ) {
    _validateExport(blueprint, plan);
    final document = const BlueprintCodec().normalize(
      blueprint,
      composition: plan,
    );
    _redactSensitiveConfigurations(document);
    // 普通蓝图持久化拒绝敏感 value；资料包先脱敏，再复用同一安全边界。
    const BlueprintCodec().decode(jsonEncode(document));
    final composition = document['composition'] as Map<String, dynamic>;
    final sources = _sources(document, composition, plan, catalog);
    final files = <GeneratedProjectFile>[];
    for (final file in plan.generation.files) {
      final source = sources[file.sourceRef];
      if (source == null) {
        throw ProjectGenerationException('计划清单没有对应资料：${file.sourceRef}');
      }
      files.add(GeneratedProjectFile(
        path: file.path,
        contents: source is String ? source : _json(source),
        owner: file.owner,
        sourceRef: file.sourceRef!,
        requirementRefs: List.unmodifiable(file.requirementRefs),
      ));
    }
    return GeneratedProject(
      projectId: blueprint.project.id,
      profileId: planOnlyProfileId,
      files: List.unmodifiable(files),
    );
  }

  Map<String, Object> _sources(
    Map<String, dynamic> document,
    Map<String, dynamic> composition,
    CompositionPlan plan,
    CatalogSnapshot catalog,
  ) {
    final metadata = <String, Object>{
      'schema': 'zero.prototype.planning-bundle',
      'schemaVersion': '1.0.0',
      'profileId': planOnlyProfileId,
      'mode': 'plan-only',
      'runtimeGenerationAllowed': false,
      'verification': 'not-run',
      'blocking': plan.blocking,
      'gapCount': plan.gaps.length,
      'catalogVersion': catalog.version,
    };
    final input = Map<String, dynamic>.from(document)..remove('composition');
    return {
      'plan.bundle.readme': _readme(plan),
      'plan.bundle.metadata': metadata,
      'catalog.snapshot': const CatalogCodec().encode(catalog),
      'blueprint.input': input,
      'blueprint.requirements': document['requirements'] as Object,
      'blueprint.architecture': document['architecture'] as Object,
      'composition.assembly': composition['assembly'] as Object,
      'composition.plan': composition,
      'composition.contracts': composition['contracts'] as Object,
      'composition.diagnostics': {
        'blocking': plan.blocking,
        'items': composition['diagnostics'],
      },
      'composition.dependencies': composition['dependencies'] as Object,
      'composition.lifecycle': composition['lifecycle'] as Object,
      'composition.resources': composition['resources'] as Object,
      'composition.sources': {
        'artifacts': document['artifacts'],
        'repositories': document['repositories'],
        'bindings': composition['bindings'],
        'resolution': 'not-performed',
      },
      'composition.gaps': composition['gaps'] as Object,
      'composition.generation': composition['generation'] as Object,
      'composition.file-ownership': {
        'profileId': planOnlyProfileId,
        'files': plan.generation.files.map((file) => file.toJson()).toList(),
        'digestManifest': '.prototype-builder/ownership.json',
      },
      'generated.protocol-client-plan': {
        'status': 'plan-only',
        'implementation': 'not-generated',
        'commands': <String>[],
        'endpoints': (document['architecture'] as Map)['endpoints'],
        'acceptanceCases': (document['requirements'] as Map)['acceptanceCases'],
        'reason': '按端点和验收案例补充真实协议客户端；本资料包未执行验证。',
      },
    };
  }

  void _validateExport(BlueprintDocument blueprint, CompositionPlan plan) {
    for (final artifact in blueprint.artifacts) {
      final root = artifact.relativeRoot;
      if (root != null && RegExp(r'^(?:[A-Za-z]:|[\\/])').hasMatch(root)) {
        throw const ProjectGenerationException('计划包不能包含本机绝对来源路径。');
      }
      if (artifact.url != null && _hasEmbeddedCredential(artifact.url!)) {
        throw const ProjectGenerationException('计划包不能包含内嵌凭据或敏感参数的来源 URL。');
      }
    }
    for (final repository in blueprint.repositories) {
      if (_hasEmbeddedCredential(repository.url)) {
        throw const ProjectGenerationException('计划包不能包含内嵌凭据或敏感参数的仓库 URL。');
      }
    }
    final expected = const PlanningFilePlanner().files(plan.contracts);
    if (plan.generation.generationAllowed ||
        _json(expected.map((file) => file.toJson()).toList()) !=
            _json(
                plan.generation.files.map((file) => file.toJson()).toList())) {
      throw const ProjectGenerationException('计划包清单不一致，请重新组合蓝图。');
    }
  }

  bool _hasEmbeddedCredential(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null || uri.userInfo.isNotEmpty) return true;
    const sensitiveKey = r'(?:token|password|secret|api[_-]?key|credential)';
    return uri.queryParameters.keys.any(
      (key) => RegExp(sensitiveKey, caseSensitive: false).hasMatch(key),
    );
  }

  void _redactSensitiveConfigurations(Map<String, dynamic> document) {
    _redactValues(document['configuration']);
    final composition = document['composition'];
    if (composition is Map) {
      _redactValues(composition['resolvedConfiguration']);
    }
  }

  void _redactValues(Object? values) {
    if (values is! List) return;
    for (final value in values.whereType<Map>()) {
      if (value['sensitive'] == true) {
        value.remove('value');
        value['redacted'] = true;
      }
    }
  }

  String _readme(CompositionPlan plan) => '# 原型设计资料包（plan-only）\n\n'
      '本目录保存需求、契约、来源、依赖、生命周期、诊断和缺口，供继续设计与审阅。\n'
      '它不包含可运行服务端，不表示构建、场景或需求验收通过。\n\n'
      '阻塞诊断：${plan.diagnostics.where((item) => item.blocking).length}；'
      '实现缺口：${plan.gaps.length}。错误草稿也会保留完整需求与诊断。\n\n'
      '通过工具导入 plans/blueprint.json 继续编辑；来源元数据未下载或验证。\n'
      'reports/file-ownership.json 列出全部资料文件，'
      '.prototype-builder/ownership.json 由安全写入器记录实际 SHA-256。\n'
      '请使用独立目录；修改过的资料文件会阻止重生成覆盖。\n';

  String _json(Object value) =>
      const JsonEncoder.withIndent('  ').convert(_normalize(value));

  Object? _normalize(Object? value) {
    if (value is Map) {
      final entries = value.entries
          .map((entry) =>
              MapEntry(entry.key.toString(), _normalize(entry.value)))
          .toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      return <String, dynamic>{
        for (final entry in entries) entry.key: entry.value
      };
    }
    if (value is List) return value.map(_normalize).toList();
    return value;
  }
}
