import 'package:prototype_domain/prototype_domain.dart';

import 'service_call_plan.dart';

/// 单向投递和订阅分别使用目标职责的实际预算。
class ServiceMessagePlan {
  final ArchitecturePortLink link;
  final ServiceDesign source;
  final ServiceDesign target;
  final MessagePayloadContract contract;
  final String? process;
  final ServiceKafkaBroker? broker;
  final String? sourceModuleRef;
  final String? targetModuleRef;

  const ServiceMessagePlan._(
      this.link, this.source, this.target, this.contract, this.process, this.broker,
      this.sourceModuleRef, this.targetModuleRef);

  String get id => link.object.id;
  bool get subscription => link.interaction == PortInteraction.publishSubscribe;
  int get deadlineMillis => link.messageBinding!.deadlineMillis;

  static Iterable<ServiceMessagePlan> resolve(
    BlueprintDocument blueprint,
    List<ServiceDesign> services,
    Map<String, String?> processByService,
    List<Diagnostic> diagnostics,
  ) sync* {
    final graph = blueprint.architecture;
    final candidates = graph.links.where((object) =>
        ArchitecturePortLink.isDeclared(object) &&
        object.attributes.containsKey(PortMessageBinding.field));
    if (candidates.isEmpty) return;
    final invalid = {
      for (final issue in validateArchitecturePorts(blueprint))
        if (issue.blocking) ...issue.relatedIds,
    };
    final ports = {for (final port in graph.ports) port.id: port};
    final owners = ServiceCallPlan.messagePortServiceOwners(graph);
    final protocols = {for (final item in graph.protocols) item.id: item};
    final byId = {for (final service in services) service.id: service};
    final subscriptions = <(String, String)>{};
    final publications = <String, (String?, int?)>{};
    for (final object in candidates) {
      void reject(String explanation) => diagnostics.add(Diagnostic(
            code: 'ARCH-MESSAGE-01',
            path: 'architecture.links.${object.id}.messageBinding',
            relatedIds: [object.id, ...object.refs],
            severity: DiagnosticSeverity.error,
            explanation: explanation,
            blocking: true,
          ));
      final link = ArchitecturePortLink.read(object);
      if (link == null ||
          invalid.contains(object.id) ||
          object.refs.any(invalid.contains) ||
          blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion) {
        reject('请核对消息关系、端口与版本化载荷。');
        continue;
      }
      final from = ports[link.sourcePortRef]!;
      final to = ports[link.targetPortRef]!;
      final source = byId[owners[from.id]];
      final target = byId[owners[to.id]];
      if (source == null || target == null) {
        reject('消息投递两端需要归属明确的服务职责。');
        continue;
      }
      final sourceModule = source.id == from.ownerRef ? null : from.ownerRef;
      final targetModule = target.id == to.ownerRef ? null : to.ownerRef;
      final process = processByService[source.id];
      final targetProcess = processByService[target.id];
      ServiceKafkaBroker? broker;
      if (link.messageBinding!.viaKafka) {
        if (!source.remote || !target.remote || process == null ||
            targetProcess == null || process == targetProcess) {
          reject('Kafka 消息需要两个不同且明确的在线服务进程。');
          continue;
        }
        final candidates = graph.allObjects.where((item) => item.id == link.viaRef);
        if (candidates.length == 1) {
          try {
            broker = ServiceKafkaBroker.read(candidates.single);
          } on FormatException catch (failure) {
            reject(failure.message);
            continue;
          }
        }
        if (broker == null) {
          reject('Kafka 消息需要绑定唯一、有效的外部 Kafka 节点。');
          continue;
        }
        final ownership = target.role.attributes['stateOwnerFor'];
        if (target.features.isNotEmpty ||
            (ownership is String && ownership.isNotEmpty) ||
            (ownership is List && ownership.isNotEmpty) ||
            graph.dataDomains.any((domain) =>
                domain.attributes['purpose'] == ServiceStateDomain.purpose &&
                domain.attributes['ownerRef'] == target.id)) {
          reject('Kafka 消息的目标持有已声明状态，需要持久幂等和权威 owner 装配。');
          continue;
        }
      } else if (source.remote != target.remote ||
          (source.remote && (process == null || process != targetProcess))) {
        reject('消息投递两端需要归属同一运行进程中的服务职责。');
        continue;
      }
      if (link.interaction == PortInteraction.publishSubscribe) {
        if (!subscriptions.add((from.id, to.id))) {
          reject('同一发布端口至同一订阅端口只能启用一条订阅关系。');
          continue;
        }
        final selected = (broker?.id, broker == null ? null : link.messageBinding!.deadlineMillis);
        if (publications.putIfAbsent(from.id, () => selected) != selected) {
          reject('同一发布端口的订阅需要统一传输。Kafka 订阅使用同一个外部节点和发布期限。');
          continue;
        }
      }
      yield ServiceMessagePlan._(link, source, target,
          MessagePayloadContract.read(protocols[to.contractRef]!),
          broker == null ? process : null, broker, sourceModule, targetModule);
    }
  }
}
