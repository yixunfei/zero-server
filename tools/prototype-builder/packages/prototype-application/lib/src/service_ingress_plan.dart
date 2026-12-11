import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_dependency.dart';

/// 已选外部客户端至实际网络监听的操作。认证仍由目标职责的入口处理。
class ServiceIngressPlan {
  final ArchitecturePortLink link;
  final String client;
  final String service;
  final String? targetModuleRef;
  final BlueprintObject endpoint;
  final OperationContract contract;

  const ServiceIngressPlan._(
      this.link, this.client, this.service, this.endpoint, this.contract,
      this.targetModuleRef);

  String get transport => endpoint.attributes['transport'] as String;

  static Iterable<ServiceIngressPlan> resolve(
    BlueprintDocument blueprint,
    Map<String, List<BlueprintObject>> endpoints,
    List<Diagnostic> diagnostics,
  ) sync* {
    final graph = blueprint.architecture;
    final candidates = graph.links.where((object) =>
        ArchitecturePortLink.isDeclared(object) &&
        object.attributes.containsKey(PortIngressBinding.field));
    if (candidates.isEmpty) return;
    final invalid = {
      for (final issue in validateArchitecturePorts(blueprint))
        if (issue.blocking) ...issue.relatedIds,
    };
    final ports = {for (final port in graph.ports) port.id: port};
    final modules = {for (final module in graph.moduleInstances) module.id: module};
    final protocols = {for (final item in graph.protocols) item.id: item};
    final clients = {
      for (final object in graph.components)
        if (object.attributes['runtime'] == 'external' &&
            ArchitectureDependency.read(object) ==
                ArchitectureDependency.externalClient)
          object.id,
    };
    final routes = <(String, String, String)>{};
    final httpRoutes = <(String, String, String)>{};
    for (final object in candidates) {
      void reject(String message) => diagnostics.add(Diagnostic(
            code: 'ARCH-INGRESS-01',
            path: 'architecture.links.${object.id}.ingressBinding',
            relatedIds: [object.id, ...object.refs],
            severity: DiagnosticSeverity.error,
            explanation: message,
            blocking: true,
          ));
      final link = ArchitecturePortLink.read(object);
      if (link == null ||
          invalid.contains(object.id) ||
          object.refs.any(invalid.contains) ||
          blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion) {
        reject('请核对入口关系、端口与操作契约。');
        continue;
      }
      final source = ports[link.sourcePortRef]!;
      final target = ports[link.targetPortRef]!;
      final protocol = protocols[target.contractRef];
      final module = modules[target.ownerRef];
      if (module != null && !module.isRequestPortModule) {
        reject('客户端入口的提供端口需要绑定类型化请求端口模块。');
        continue;
      }
      final service = module?.ownerRef ?? target.ownerRef;
      final endpoint = endpoints[service]
          ?.where((entry) => entry.id == target.transportBindingRef)
          .firstOrNull;
      final transport = endpoint?.attributes['transport'];
      if (!clients.contains(source.ownerRef) ||
          endpoint == null ||
          !const {'tcp', 'websocket', 'kcp', 'http'}.contains(transport)) {
        reject('入口关系需要外部客户端以及目标职责已选的 TCP、WebSocket、KCP 或 HTTP 监听。');
        continue;
      }
      if (protocol == null || invalid.contains(protocol.id)) {
        reject('入口关系需要唯一的有效操作契约。');
        continue;
      }
      final contract = OperationContract.read(protocol);
      if (contract.semantics != ServiceOperationSemantics.readOnly) {
        reject('当前客户端入口支持只读操作。写入需装配对应的状态及结果协议。');
        continue;
      }
      final http = link.ingressHttp;
      if ((transport == 'http') != (http != null)) {
        reject('HTTP 监听需要显式方法及路径，其他监听不能使用 HTTP 路由。');
        continue;
      }
      if (http != null &&
          (http.method == 'GET' && contract.request.isNotEmpty ||
              !httpRoutes.add((service, http.method, http.path)))) {
        reject('HTTP 入口需要唯一的方法和路径。GET 的操作契约不能声明入参。');
        continue;
      }
      if (!routes.add(
          (service, transport as String, contract.wireOperation))) {
        reject('同一职责的监听与操作版本只允许一条入口关系。');
        continue;
      }
      yield ServiceIngressPlan._(
          link, source.ownerRef, service, endpoint, contract, module?.id);
    }
  }
}
