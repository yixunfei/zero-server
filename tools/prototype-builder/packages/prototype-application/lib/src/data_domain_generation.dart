import 'package:prototype_domain/prototype_domain.dart';
import 'document_http_runtime_configuration.dart';
import 'service_state_plan.dart';

const genericJsonDataProfileId = 'data-domain.json-crud';
const genericPostgresqlDataProfileId = 'data-domain.postgresql-json-crud';
const genericMongoDataProfileId = 'data-domain.mongo-json-crud';
const genericRedisDataProfileId = 'data-domain.redis-json-crud';

class DataDomainBinding {
  final String dataDomainRef;
  final String providerId;
  final String moduleId;
  final String? componentRef;
  final String? implementationRef;
  final bool runtime;

  const DataDomainBinding({
    required this.dataDomainRef,
    required this.providerId,
    required this.moduleId,
    this.componentRef,
    this.implementationRef,
    required this.runtime,
  });
}

class DataDomainGenerationPlan {
  final List<DataDomainBinding> bindings;
  final List<String> gaps;
  final List<String> blockers;

  /// 是否显式选择所有运行数据域共用的服务身份 HTTP 边界。
  final bool httpEnabled;
  final DocumentHttpRuntimeConfiguration? httpConfiguration;

  const DataDomainGenerationPlan({
    this.bindings = const [],
    this.gaps = const [],
    this.blockers = const [],
    this.httpEnabled = false,
    this.httpConfiguration,
  });

  bool get hasRuntimeData => bindings.any((binding) => binding.runtime);
  bool get supportsJsonCrud =>
      bindings.isNotEmpty &&
      bindings
          .every((item) => item.runtime && item.moduleId == 'zero-data-json');
  bool get supportsPostgresqlJsonCrud =>
      bindings.isNotEmpty &&
      bindings.every(
          (item) => item.runtime && item.moduleId == 'zero-data-postgresql');
  bool get supportsMongoJsonCrud =>
      bindings.isNotEmpty &&
      bindings
          .every((item) => item.runtime && item.moduleId == 'zero-data-mongo');
  bool get supportsRedisJsonCrud =>
      bindings.isNotEmpty &&
      bindings
          .every((item) => item.runtime && item.moduleId == 'zero-data-redis');
}

/// Resolves data-domain choices without treating catalog presence as implementation.
class DataDomainGenerationResolver {
  const DataDomainGenerationResolver();

  DataDomainGenerationPlan resolve(BlueprintDocument blueprint) {
    final bindings = <DataDomainBinding>[];
    final gaps = <String>[];
    final blockers = <String>[];
    if (blueprint.architecture.dataDomains
        .any((d) => d.attributes['purpose'] == ServiceStateDomain.purpose)) {
      if (!blueprint.extensions.containsKey(RuntimeBoundary.extensionKey)) {
        blockers.add('持久服务状态需要明确运行边界和服务职责装配，不能作为独立CRUD配方生成。');
      }
      try {
        final services = [
          for (final role in blueprint.architecture.roles)
            if (ServiceDesign.read(role) case final service?) service,
        ];
        blockers.addAll(
            ServiceStatePlan.resolve(blueprint.architecture, services)
                .diagnostics
                .map((d) => '${d.path}: ${d.explanation}'));
      } on FormatException catch (failure) {
        blockers.add(failure.message);
      }
    }
    for (final domain in blueprint.architecture.dataDomains) {
      _resolveDomain(domain, blueprint, bindings, gaps, blockers);
    }
    final runtimeProviders = bindings
        .where((item) => item.runtime)
        .map((item) => item.moduleId)
        .toSet();
    if (runtimeProviders.length > 1) {
      blockers.add('runtime 数据域选择了多个存储 provider，当前 renderer 要求单一 provider。');
    }
    _validateRuntimeDomains(blueprint, bindings, blockers);
    final httpEnabled = _resolveHttp(blueprint, blockers);
    return DataDomainGenerationPlan(
      bindings: List.unmodifiable(bindings),
      gaps: List.unmodifiable(gaps),
      blockers: List.unmodifiable(blockers),
      httpEnabled: httpEnabled,
      httpConfiguration: httpEnabled
          ? DocumentHttpRuntimeConfiguration.resolve(blueprint)
          : null,
    );
  }

  /// 运行配方不得落实纯设计域，也不能把不同外部端点合并为一套连接配置。
  /// 仅追加诊断，不修改蓝图；全 plan 蓝图仍可组合和导出设计资料包。
  void _validateRuntimeDomains(BlueprintDocument blueprint,
      List<DataDomainBinding> bindings, List<String> blockers) {
    if (!bindings.any((item) => item.runtime)) return;
    for (final domain in blueprint.architecture.dataDomains) {
      if (domain.attributes['generationMode'] != 'runtime') {
        blockers.add('${domain.id}: runtime 工程不能混入 plan 数据域；请保留设计并导出计划资料包。');
      }
    }
    for (final module in const {
      'zero-data-postgresql',
      'zero-data-mongo',
      'zero-data-redis',
    }) {
      final components = bindings
          .where((item) => item.runtime && item.moduleId == module)
          .map((item) => item.componentRef)
          .toSet();
      if (components.length > 1) {
        blockers.add('$module runtime 数据域必须绑定同一个组件；多个存储端点不能合并为一个连接配置。');
      }
    }
  }

  /// HTTP 是显式可选边界；拒绝混合启用、秘密字段及未经实现的鉴权类型。
  bool _resolveHttp(BlueprintDocument blueprint, List<String> blockers) {
    final domains = blueprint.architecture.dataDomains;
    final selected = domains
        .where((domain) =>
            domain.attributes.keys.any((key) => key.startsWith('http')))
        .toList();
    if (selected.isEmpty) return false;
    if (domains
            .map((domain) => domain.attributes['componentRef'])
            .toSet()
            .length >
        1) {
      blockers.add('HTTP 通用数据域必须绑定同一存储组件；不能将多个端点合并到一个连接配置。');
    }
    for (final domain in domains) {
      final attrs = domain.attributes;
      if (attrs['generationMode'] != 'runtime' ||
          attrs['httpApiRef'] != 'zero-data-json-http' ||
          attrs['httpAuthentication'] != 'service-bearer' ||
          attrs.keys.any((key) =>
              key.startsWith('http') &&
              !{'httpApiRef', 'httpAuthentication'}.contains(key))) {
        blockers.add('${domain.id}: HTTP 需要全部 runtime 数据域显式绑定 '
            'httpApiRef=zero-data-json-http、httpAuthentication=service-bearer；'
            '不接受其他 HTTP 配置或凭据。');
      }
      if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$').hasMatch(domain.id)) {
        blockers.add(
            '${domain.id}: HTTP 授权要求数据域 ID 为 1..128 位 ASCII 字母、数字、点、下划线或连字符。');
      }
    }
    return true;
  }

  /// 审查单域实现与组件引用；不创建连接或改变蓝图。
  void _resolveDomain(
      BlueprintObject domain,
      BlueprintDocument blueprint,
      List<DataDomainBinding> bindings,
      List<String> gaps,
      List<String> blockers) {
    final attributes = domain.attributes;
    // 同一数据域容器中独立的服务状态契约，由ServiceStatePlan审查、服务组合根装配。
    // 不误转成JSON CRUD绑定，也不因此创建第二个provider或忽略错误声明。
    if (attributes['purpose'] == ServiceStateDomain.purpose) return;
    final runtime = attributes['generationMode'] == 'runtime';
    final implementationRef = _text(attributes['implementationRef']);
    final store = _text(attributes['store']);
    if (implementationRef == null && !runtime) {
      gaps.add('${domain.id}: 未绑定 implementationRef，保留为待实现项。');
      return;
    }
    final moduleId = switch (store) {
      '内存' || 'memory' || 'json' => 'zero-data-json',
      'PostgreSQL' || 'postgresql' || 'postgres' => 'zero-data-postgresql',
      'MongoDB' || 'mongo' || 'mongodb' => 'zero-data-mongo',
      'Redis' || 'redis' => 'zero-data-redis',
      _ => null,
    };
    if (moduleId == null) {
      final message = '${domain.id}: 存储 provider "$store" 尚未注册。';
      (runtime ? blockers : gaps).add(message);
      return;
    }
    final requiredImplementation = switch (moduleId) {
      'zero-data-json' => 'zero-data-json',
      'zero-data-postgresql' => 'zero-data-postgresql',
      'zero-data-mongo' => 'zero-data-mongo',
      'zero-data-redis' => 'zero-data-redis',
      _ => null,
    };
    if (requiredImplementation != null &&
        implementationRef != requiredImplementation) {
      final message =
          '${domain.id}: $moduleId provider 必须绑定 $requiredImplementation 实现。';
      (runtime ? blockers : gaps).add(message);
      return;
    }
    if (moduleId == 'zero-data-redis' &&
        !RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$').hasMatch(domain.id)) {
      (runtime ? blockers : gaps).add(
        '${domain.id}: Redis JSON 数据域 ID 必须为 1..128 个 ASCII 字母、数字、点、下划线或连字符，首字符为字母或数字。',
      );
      return;
    }
    final componentRef = _text(attributes['componentRef']);
    if (runtime && componentRef == null) {
      blockers.add('${domain.id}: runtime 数据域缺少 componentRef。');
      return;
    }
    if (componentRef != null &&
        !blueprint.architecture.components
            .any((item) => item.id == componentRef)) {
      blockers.add('${domain.id}: componentRef "$componentRef" 不存在。');
      return;
    }
    if (runtime && implementationRef == null) {
      blockers.add('${domain.id}: runtime 数据域缺少 implementationRef。');
      return;
    }
    final provider = _text(attributes['provider']) ?? store ?? moduleId;
    bindings.add(DataDomainBinding(
      dataDomainRef: domain.id,
      providerId: provider,
      moduleId: moduleId,
      componentRef: componentRef,
      implementationRef: implementationRef,
      runtime: runtime,
    ));
    if (!{
      'zero-data-json',
      'zero-data-postgresql',
      'zero-data-mongo',
      'zero-data-redis',
    }.contains(moduleId)) {
      (runtime ? blockers : gaps).add(
        '${domain.id}: $moduleId 尚无通用数据域 renderer。',
      );
    }
  }

  String? _text(Object? value) {
    if (value is! String || value.trim().isEmpty) return null;
    return value.trim();
  }
}
