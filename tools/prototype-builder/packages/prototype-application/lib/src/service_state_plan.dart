import 'package:prototype_domain/prototype_domain.dart';

/// 解析通用数据归属与实际 provider 声明，不把可保存的设计当成已接通资源。
class ServiceStatePlan {
  final List<ServiceStateDomain> domains;
  final Map<String, DataScope> scopesByDomain;
  final List<Diagnostic> diagnostics;

  ServiceStatePlan._(
      Iterable<ServiceStateDomain> domains,
      Map<String, DataScope> scopesByDomain,
      Iterable<Diagnostic> diagnostics)
      : domains = List.unmodifiable(domains),
        scopesByDomain = Map.unmodifiable(scopesByDomain),
        diagnostics = List.unmodifiable(diagnostics);

  factory ServiceStatePlan.resolve(
      ArchitectureBlueprint architecture, List<ServiceDesign> services) {
    final domains = <ServiceStateDomain>[];
    final scopesByDomain = <String, DataScope>{};
    final diagnostics = validateDataScopes(architecture);
    void issue(String id, String explanation) => diagnostics.add(Diagnostic(
          code: ServiceStateDomain.diagnosticCode,
          path: 'architecture.dataDomains.$id',
          relatedIds: [id],
          severity: DiagnosticSeverity.error,
          blocking: true,
          explanation: explanation,
        ));

    for (final object in architecture.dataDomains) {
      try {
        final domain = ServiceStateDomain.read(object);
        if (domain == null) continue;
        domains.add(domain);
        final owners = services.where((service) => service.id == domain.owner);
        if (owners.length != 1 || !owners.single.remote) {
          issue(domain.id, '服务状态需要唯一的数据域、明确的服务器职责和存储来源；不能猜测失效或重复引用。');
          continue;
        }
        if (domain.requireBinding(architecture) case final scope?) {
          scopesByDomain[domain.id] = scope;
        }
      } on FormatException catch (failure) {
        issue(object.id, failure.message);
      }
    }
    final usedScopes = scopesByDomain.values.map((scope) => scope.id).toSet();
    for (final scope in architecture.dataScopes) {
      if (usedScopes.contains(scope.id)) continue;
      diagnostics.add(Diagnostic(
        code: DataScope.diagnosticCode,
        path: 'architecture.dataScopes.${scope.id}',
        relatedIds: [scope.id],
        severity: DiagnosticSeverity.error,
        explanation: '为数据作用域选择一个新增的持久状态域后才能生成。',
        blocking: true,
      ));
    }
    return ServiceStatePlan._(domains, scopesByDomain, diagnostics);
  }
}
