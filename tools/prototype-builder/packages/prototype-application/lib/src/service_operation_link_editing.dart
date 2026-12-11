import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_port_editing.dart';
import 'service_assembly_plan.dart';
import 'service_call_plan.dart';
import 'service_editing_ids.dart';
import 'service_kafka_editing.dart';
import 'service_process_network_budget.dart';

typedef ServiceOperationChoice = ({
  ArchitecturePort port,
  OperationContract contract
});

/// 声明接收操作，并从接收端已有提供端口逐项建立类型化请求。
final class ServiceOperationLinkEditing {
  const ServiceOperationLinkEditing();

  static const _ports = ArchitecturePortEditing();
  static const _brokers = ServiceKafkaEditing();

  List<ServiceOperationChoice> choices(BlueprintDocument blueprint,
      {required String? source,
      required String? target,
      required ServiceCallTransport transport,
      String? stateDomainRef}) {
    if (!_supportsEnds(blueprint, source, target, transport)) return const [];
    if (transport == ServiceCallTransport.https && stateDomainRef != null)
      return const [];
    final graph = blueprint.architecture;
    final owners = ServiceCallPlan.requestPortServiceOwners(graph);
    final counts = <String, int>{};
    for (final id in [
      ...graph.allObjects.map((object) => object.id),
      ...graph.ports.map((port) => port.id)
    ]) {
      counts.update(id, (count) => count + 1, ifAbsent: () => 1);
    }
    final definitions = <String, OperationContract>{};
    for (final protocol
        in graph.protocols.where(OperationContract.isDeclared)) {
      if (counts[protocol.id] != 1) continue;
      try {
        definitions[protocol.id] = OperationContract.read(protocol);
      } on FormatException {
        // 诊断仍由蓝图校验提供，失效契约不能成为可选端口。
      }
    }
    return [
      for (final port in graph.ports)
        if (port.direction == PortDirection.provide &&
            owners[port.id] == target &&
            port.transportBindingRef == null &&
            counts[port.id] == 1)
          if (definitions[port.contractRef] case final contract?
              when _supportsOperation(contract, stateDomainRef))
            (port: port, contract: contract),
    ];
  }

  ({BlueprintDocument blueprint, String providePortId}) declare(
      BlueprintDocument base, String target, SaveOperationContract contract) {
    if (!base.architecture.roles.any((role) => role.id == target)) {
      throw FormatException('处理服务 $target 不存在，请重新选择。');
    }
    final declared = _edit(base, contract);
    final id =
        ServiceEditingIds.rolePort(declared, target, PortDirection.provide);
    return (
      blueprint: _edit(
          declared,
          AddArchitecturePort(ArchitecturePort(
            id: id,
            name: contract.protocol.name,
            ownerRef: target,
            direction: PortDirection.provide,
            contractRef: contract.id,
          ))),
      providePortId: id
    );
  }

  BlueprintDocument connect(
    BlueprintDocument base, {
    required String source,
    required String target,
    required ServiceCallTransport transport,
    required Set<String> providePortIds,
    String name = '',
    PortRequestBinding? httpsBinding,
    String? brokerRef,
    String? stateDomainRef,
    bool discoverTarget = false,
    bool retryReadOnly = false,
  }) {
    if (transport == ServiceCallTransport.https) {
      if (httpsBinding?.transport != transport ||
          httpsBinding?.execution != PortRequestExecution.asynchronous ||
          providePortIds.length != 1 ||
          stateDomainRef != null ||
          brokerRef != null ||
          discoverTarget ||
          retryReadOnly) {
        throw const FormatException('HTTPS POST 需要一个只读提供端口和异步直连配置。');
      }
    } else if (httpsBinding != null) {
      throw const FormatException('HTTPS 路由与所选传输不符。');
    }
    final options = choices(base,
        source: source,
        target: target,
        transport: transport,
        stateDomainRef: stateDomainRef);
    final selected = options
        .where((option) => providePortIds.contains(option.port.id))
        .toList();
    if (selected.isEmpty || selected.length != providePortIds.length) {
      if (transport == ServiceCallTransport.https) {
        if (!_supportsEnds(base, source, target, transport)) {
          throw const FormatException('HTTPS POST 需要 schema 2.0.0 中两个分属不同运行进程的服务器职责。');
        }
        final port = providePortIds.single;
        throw FormatException(ModuleInstanceSpec.isValidId(port)
            ? '接收方没有可用的只读提供端口 $port，请核对端口归属和操作契约。'
            : '请选择有效的只读提供端口 ID。');
      }
      throw const FormatException('请处理失效或与传输方式不兼容的操作，并至少选择一个提供端口。');
    }
    var next = base;
    if (transport == ServiceCallTransport.kafka) {
      if (brokerRef == null || brokerRef.isEmpty) {
        final existing = next.architecture.components
            .where(ServiceKafkaBroker.isBroker)
            .toList();
        if (existing.length > 1)
          throw const FormatException('有多个 Kafka 集群，请选择此关系的集群。');
        if (existing.isEmpty) next = _brokers.add(next, automatic: true);
        brokerRef = next.architecture.components
            .where(ServiceKafkaBroker.isBroker)
            .single
            .id;
      }
      _brokers.find(next, brokerRef);
    } else {
      brokerRef = null;
    }
    final allocation = ServiceEditingIds.allocateBatch(
        next, {'call': selected.length},
        persist: true);
    next = BlueprintDocument.fromJson(
        {...next.toJson(), 'extensions': allocation.extensions});
    final created = allocation.ids['call']!;
    for (final (index, option) in selected.indexed) {
      next = _connectOne(next, created[index], source, option, transport,
          name: name.trim().isEmpty || selected.length > 1
              ? option.contract.object.name
              : name.trim(),
          httpsBinding: httpsBinding,
          brokerRef: brokerRef,
          stateDomainRef: stateDomainRef,
          discoverTarget: discoverTarget,
          retryReadOnly: retryReadOnly);
    }
    final plan = ServiceAssemblyPlan.resolve(next);
    final ids = created.toSet();
    final issue = plan.diagnostics
        .where((entry) =>
            entry.blocking &&
            (entry.relatedIds.any(ids.contains) ||
                ids.any(
                    (id) => entry.path.startsWith('architecture.links.$id.'))))
        .firstOrNull;
    if (issue != null) throw FormatException(issue.explanation);
    return next;
  }

  BlueprintDocument _connectOne(
      BlueprintDocument blueprint,
      String id,
      String source,
      ServiceOperationChoice choice,
      ServiceCallTransport transport,
      {required String name,
      PortRequestBinding? httpsBinding,
      String? brokerRef,
      String? stateDomainRef,
      required bool discoverTarget,
      required bool retryReadOnly}) {
    final graph = blueprint.architecture;
    final matching = graph.ports
        .where((port) =>
            port.ownerRef == source &&
            port.direction == PortDirection.consume &&
            port.contractRef == choice.contract.id &&
            port.transportBindingRef == null)
        .singleOrNull;
    final from = matching ??
        ArchitecturePort(
          id: ServiceEditingIds.rolePort(
              blueprint, source, PortDirection.consume),
          name: choice.contract.object.name,
          ownerRef: source,
          direction: PortDirection.consume,
          contractRef: choice.contract.id,
        );
    var next = matching == null
        ? _edit(blueprint, AddArchitecturePort(from))
        : blueprint;
    next = _edit(
        next,
        SaveArchitecturePortLink(id,
            name: name,
            sourcePortRef: from.id,
            targetPortRef: choice.port.id,
            interaction: PortInteraction.requestResponse,
            viaRef: brokerRef));
    final state = stateDomainRef == null
        ? null
        : PortStateOwnerBinding.fromJson({
            'domainRef': stateDomainRef,
            'operation': choice.contract.semantics ==
                    ServiceOperationSemantics.idempotentWrite
                ? 'commit'
                : 'receipt',
          });
    final binding = httpsBinding ??
        (transport == ServiceCallTransport.kafka
            ? PortRequestBinding.kafka(1500,
                discoverTarget: discoverTarget,
                retryReadOnly: retryReadOnly,
                stateOwner: state)
            : PortRequestBinding(1500, stateOwner: state));
    return _edit(next, ConfigurePortRequest(id, binding));
  }

  bool _supportsEnds(BlueprintDocument blueprint, String? source,
      String? target, ServiceCallTransport transport) {
    if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion ||
        source == null ||
        target == null ||
        source == target ||
        (transport.direct && transport != ServiceCallTransport.https))
      return false;
    final graph = blueprint.architecture;
    try {
      final a = graph.roles.where((role) => role.id == source).singleOrNull;
      final b = graph.roles.where((role) => role.id == target).singleOrNull;
      final from = a == null ? null : ServiceDesign.read(a);
      final to = b == null ? null : ServiceDesign.read(b);
      if (from == null || to == null || from.remote != to.remote) return false;
      if (!from.remote) return transport == ServiceCallTransport.inProcess;
      final processFrom =
          ServiceProcessNetworkBudget.processOfRole(graph, source);
      final processTo =
          ServiceProcessNetworkBudget.processOfRole(graph, target);
      return processFrom != null &&
          processTo != null &&
          ((processFrom.id == processTo.id) ==
              (transport == ServiceCallTransport.inProcess));
    } on FormatException {
      return false;
    }
  }

  bool _supportsOperation(OperationContract contract, String? stateDomainRef) {
    final behavior = contract.semantics;
    if (stateDomainRef == null)
      return behavior == ServiceOperationSemantics.readOnly;
    bool same(List<OperationField> fields,
            Map<String, OperationFieldType> shape) =>
        fields.length == shape.length &&
        fields.every((field) => shape[field.name] == field.type);
    return (behavior == ServiceOperationSemantics.readOnly ||
            behavior == ServiceOperationSemantics.idempotentWrite) &&
        contract.errors.isEmpty &&
        same(contract.request, ServiceCallPlan.stateRequestFields) &&
        same(contract.response, ServiceCallPlan.stateResponseFields);
  }

  BlueprintDocument _edit(BlueprintDocument blueprint, PortEdit edit) =>
      _ports.apply(blueprint, edit, base: blueprint);
}
