import 'package:prototype_catalog/prototype_catalog.dart'
    show serviceRuntimeParameters;
import 'package:prototype_domain/prototype_domain.dart';

import 'service_assembly_plan.dart';
import 'service_call_plan.dart';
import 'service_design_editing.dart';
import 'service_editing_ids.dart';

/// 桌面与非交互入口共用的设计端口事务。
class ArchitecturePortEditing {
  const ArchitecturePortEditing();

  /// 在一个设计编辑中添加目标职责、提供端口和待绑定关系。
  ({BlueprintDocument blueprint, String roleId, String linkId}) createTarget(
    BlueprintDocument current, {
    required BlueprintDocument base,
    required String sourcePortRef,
    required String targetName,
    required ServiceRuntimeLocation location,
    required PortInteraction interaction,
  }) {
    _requireCurrent(current, base);
    final sources = current.architecture.ports
        .where((port) => port.id == sourcePortRef)
        .toList();
    if (sources.length != 1 ||
        sources.single.direction != PortDirection.consume) {
      throw const FormatException('请选择唯一的消费端口作为起点。');
    }
    final name = targetName.trim();
    if (name.isEmpty) throw const FormatException('请填写目标名称。');
    final added =
        const ServiceDesignEditing().add(current, location, name: name);
    final roleId = added.architecture.roles.last.id;
    final port = ArchitecturePort(
      id: ServiceEditingIds.rolePort(current, roleId, PortDirection.provide),
      name: '提供端口',
      ownerRef: roleId,
      direction: PortDirection.provide,
      contractRef: sources.single.contractRef,
    );
    final allocation = ServiceEditingIds.allocate(added, 'call');
    final allocated = BlueprintDocument.fromJson({
      ...added.toJson(),
      'extensions': allocation.extensions,
    });
    final edit = _PortGraphEdit(allocated)..add(port);
    edit.saveLink(
      SaveArchitecturePortLink(
        allocation.id,
        name: name,
        sourcePortRef: sourcePortRef,
        targetPortRef: port.id,
        interaction: interaction,
      ),
    );
    final linked = edit.document();
    _validate(current, linked, {sourcePortRef, port.id, allocation.id});
    return (blueprint: linked, roleId: roleId, linkId: allocation.id);
  }

  BlueprintDocument apply(
    BlueprintDocument current,
    PortEdit command, {
    required BlueprintDocument base,
  }) {
    _requireCurrent(current, base);
    final edit = _PortGraphEdit(current);
    switch (command) {
      case AddArchitecturePort(:final port):
        edit.add(port);
      case ConfigureArchitecturePort(:final port):
        edit.configure(port);
      case RemoveArchitecturePort(:final id):
        edit.remove(id);
      case SaveArchitecturePortLink():
        edit.saveLink(command);
      case ConfigurePortRequest(:final id, :final binding):
        edit.configureRequest(id, binding);
      case ConfigurePortResource(:final id, :final binding, :final postgresqlTable,
          :final clickHouseView, :final nacosCsvSnapshot):
        if (binding == null && (postgresqlTable != null || clickHouseView != null ||
            nacosCsvSnapshot != null)) {
          throw const FormatException('设置资源参数前需要资源绑定。');
        }
        edit.configureBinding(
          id,
          PortResourceBinding.field,
          binding?.toJson(postgresqlTable: postgresqlTable, view: clickHouseView,
              snapshot: nacosCsvSnapshot),
        );
      case ConfigurePortIngress(:final id, :final binding, :final http):
        if (binding == null && http != null) {
          throw const FormatException('配置 HTTP 路由前需要选择监听入口。');
        }
        edit.configureBinding(id, PortIngressBinding.field, binding?.toJson(http: http));
      case ConfigurePortObservation(:final id, :final binding):
        edit.configureBinding(id, PortObservationBinding.field, binding?.toJson());
      case ConfigurePortLogExport(:final id, :final binding):
        edit.configureBinding(id, PortLogExportBinding.field, binding?.toJson());
      case ConfigurePortLogCollection(:final id, :final binding):
        edit.configureBinding(id, PortLogCollectionBinding.field, binding?.toJson());
      case ConfigurePortLogStorage(:final id, :final binding):
        edit.configureBinding(id, PortLogStorageBinding.field, binding?.toJson());
      case ConfigurePortLogArchive(:final id, :final binding):
        edit.configureBinding(id, PortLogArchiveBinding.field, binding?.toJson());
      case ConfigurePortLogQuery(:final id, :final binding):
        edit.configureBinding(id, PortLogQueryBinding.field, binding?.toJson());
      case ConfigurePortMessage(:final id, :final binding, :final viaRef):
        edit.configureMessage(id, binding, viaRef);
      case RemoveArchitecturePortLink(:final id):
        edit.removeLink(id);
      case SaveOperationContract():
        edit.saveOperation(command);
      case RemoveOperationContract(:final id):
        edit.removeProtocol(id, OperationContract.isDeclared, '操作契约');
      case SaveMessagePayloadContract():
        edit.saveMessage(command);
      case RemoveMessagePayloadContract(:final id):
        edit.removeProtocol(id, MessagePayloadContract.isDeclared, '消息载荷');
    }
    final next = edit.document();
    _validate(current, next, {command.id});
    return next;
  }

  // 既有未受影响的损坏对象继续可见，新增问题或本次编辑的问题原子拒绝。
  void _validate(BlueprintDocument current, BlueprintDocument next,
      Set<String> editedIds) {
    final existing = validateArchitecturePorts(current).map(_identity).toSet();
    final issue = validateArchitecturePorts(next)
        .where((item) =>
            item.relatedIds.any(editedIds.contains) ||
            !existing.contains(_identity(item)))
        .firstOrNull;
    if (issue != null) throw FormatException(issue.explanation);
  }

  void _requireCurrent(BlueprintDocument current, BlueprintDocument base) {
    if (!identical(current, base)) {
      throw const FormatException('设计已变化，请重新打开端口或关系编辑。');
    }
    if (current.schemaVersion != ModuleInstanceSpec.schemaVersion) {
      throw const FormatException('请先预览并接受 schema 2.0.0 升级。');
    }
  }
}

/// 显式用已有操作契约替换缺少传输 schema 的旧调用，保留关系 ID。
final class LegacyReadOnlyCallMigration {
  const LegacyReadOnlyCallMigration();

  bool supports(ServiceCallLink call) {
    if (call.operationContract != null ||
        call.semantics != ServiceOperationSemantics.readOnly ||
        call.operations.length != 1 || call.stateDomainRef != null) {
      return false;
    }
    return switch (call.transport) {
      ServiceCallTransport.inProcess =>
        !call.retryReadOnly && !call.discoverTarget && !call.returnsDirectly,
      ServiceCallTransport.kafka => call.brokerRef != null && !call.returnsDirectly,
      ServiceCallTransport.http || ServiceCallTransport.https =>
        call.direct?.method == 'POST',
      ServiceCallTransport.grpc || ServiceCallTransport.grpcTls =>
        call.direct != null && !call.returnsDirectly,
      _ => false,
    };
  }

  /// 只有用户已经声明的、同操作标识的只读契约可用于迁移。
  List<OperationContract> contractsFor(
      BlueprintDocument blueprint, ServiceCallLink call) {
    if (!supports(call)) return const [];
    final matches = <String, OperationContract?>{};
    for (final protocol in blueprint.architecture.protocols) {
      if (!OperationContract.isDeclared(protocol)) continue;
      try {
        final contract = OperationContract.read(protocol);
        if (contract.semantics == ServiceOperationSemantics.readOnly &&
            contract.operation == call.operations.single) {
          matches[contract.id] =
              matches.containsKey(contract.id) ? null : contract;
        }
      } on FormatException {
        // 损坏契约继续由契约编辑器诊断。
      }
    }
    return List.unmodifiable(matches.values.whereType<OperationContract>());
  }

  LegacyReadOnlyCallMigrationPreview preview(
    BlueprintDocument base, {
    required String linkId,
    required String contractId,
  }) {
    const editing = ArchitecturePortEditing();
    editing._requireCurrent(base, base);
    final links = base.architecture.links.where((link) => link.id == linkId);
    final old = links.length == 1 ? ServiceCallLink.read(links.single) : null;
    if (old?.direct case final route?
        when route.transport.httpFamily && route.method != 'POST') {
      throw const FormatException('类型化 HTTP 或 HTTPS 使用 POST，旧 GET 路由保留原绑定。');
    }
    if (old == null || !supports(old)) {
      throw const FormatException('请选择唯一且已装配的旧同进程、Kafka、HTTP 或 HTTPS POST，或一元 gRPC 单操作只读调用。状态关系需要单独迁移。');
    }
    final contract = contractsFor(base, old)
        .where((contract) => contract.id == contractId)
        .firstOrNull;
    if (contract == null) {
      throw FormatException('请为 ${old.operations.single} 选择唯一、已声明的同名只读操作契约。');
    }
    final before = ServiceAssemblyPlan.resolve(base);
    final related = {old.id, old.source, old.target};
    _requireAssembled(before, old.id, related);
    final sourceProcess = before.processFor(old.source);
    final targetProcess = before.processFor(old.target);
    final kafka = old.transport == ServiceCallTransport.kafka;
    final direct = old.direct;
    final crossProcess = kafka || direct != null;
    if (sourceProcess == null || targetProcess == null ||
        (crossProcess ? sourceProcess == targetProcess : sourceProcess != targetProcess)) {
      throw FormatException(crossProcess
          ? '远程调用迁移需要两个不同且明确的进程。'
          : '两个职责需要在同一个已有运行进程内。');
    }

    final source = _migrationPort(base, old.source, contract, PortDirection.consume);
    final target = _migrationPort(base, old.target, contract, PortDirection.provide);
    // 旧调用沿用入口剩余期限。新关系用入口允许的最大预算作为上限，
    // 让运行时继续取原期限与关系上限的较早值。
    final limit = _legacyEntryDeadlineMillis;
    final binding = switch ((old.transport, direct)) {
      (ServiceCallTransport.kafka, _) => PortRequestBinding.kafka(limit,
          discoverTarget: old.discoverTarget, retryReadOnly: old.retryReadOnly),
      (_, final route?) => _directBinding(old, route),
      _ => PortRequestBinding(limit),
    };
    final edit = _PortGraphEdit(base)
      ..add(source)
      ..add(target);
    edit._links[edit._links.indexOf(old.object)] = ArchitecturePortLink.create(
      id: old.id,
      name: old.name,
      sourcePortRef: source.id,
      targetPortRef: target.id,
      interaction: PortInteraction.requestResponse,
      viaRef: old.brokerRef,
    ).copyWith(status: old.object.status);
    edit.configureRequest(old.id, binding);
    final candidate = edit.document();
    related.addAll([source.id, target.id, contract.id]);
    editing._validate(base, candidate, related);
    final bound = _requireAssembled(
      ServiceAssemblyPlan.resolve(candidate),
      old.id,
      related,
    );
    if (bound.source != old.source ||
        bound.target != old.target ||
        bound.transport != old.transport ||
        bound.brokerRef != old.brokerRef ||
        bound.discoverTarget != old.discoverTarget ||
        bound.retryReadOnly != old.retryReadOnly ||
        bound.returnsDirectly != old.returnsDirectly ||
        !_sameRoute(bound.direct, direct) ||
        bound.operationContract?.id != contract.id) {
      throw const FormatException('新端口的职责、传输或操作契约与显式映射不一致。');
    }
    return LegacyReadOnlyCallMigrationPreview._(
      base,
      candidate,
      bound,
      source,
      target,
    );
  }

  PortRequestBinding _directBinding(ServiceCallLink old, ServiceDirectRoute route) {
    final settings = {
      'port': route.port,
      if (route.transport.encrypted) ...{
        'listenAddress': route.listenAddress,
        'destination': route.destination,
      },
      if (route.outboundAlias case final alias?) 'outboundMaterial': alias,
      if (route.inboundAlias case final alias?) 'inboundMaterial': alias,
    };
    return route.transport.httpFamily
        ? PortRequestBinding(route.timeoutMillis,
            http: PortHttpPostRoute.fromJson({'path': route.path, ...settings},
                encrypted: route.transport.encrypted),
            returnsDirectly: old.returnsDirectly)
        : PortRequestBinding(route.timeoutMillis,
            grpc: PortGrpcUnaryRoute.fromJson({
              'service': old.object.attributes['service'],
              'method': route.method,
              ...settings,
            }, encrypted: route.transport.encrypted));
  }

  bool _sameRoute(ServiceDirectRoute? current, ServiceDirectRoute? old) =>
      current?.listenerSettings == old?.listenerSettings &&
      current?.method == old?.method &&
      current?.path == old?.path &&
      current?.timeoutMillis == old?.timeoutMillis &&
      current?.outboundAlias == old?.outboundAlias &&
      current?.inboundAlias == old?.inboundAlias;

}

int get _legacyEntryDeadlineMillis => serviceRuntimeParameters
    .singleWhere((parameter) =>
        parameter.path == 'runtime.network.totalRequestTimeoutMillis')
    .maximum!;

ArchitecturePort _migrationPort(BlueprintDocument base, String owner,
        OperationContract contract, PortDirection direction) =>
    ArchitecturePort(
      id: ServiceEditingIds.rolePort(base, owner, direction),
      name: '${contract.operation} ${direction == PortDirection.consume ? '调用' : '处理'}',
      ownerRef: owner,
      direction: direction,
      contractRef: contract.id,
    );

ServiceCallLink _requireAssembled(
    ServiceAssemblyPlan plan, String linkId, Set<String> related) {
  final blocker = plan.diagnostics
      .where((issue) => issue.blocking && issue.relatedIds.any(related.contains))
      .firstOrNull;
  if (blocker != null) throw FormatException(blocker.explanation);
  return plan.calls.where((item) => item.id == linkId).singleOrNull ??
      (throw const FormatException('该请求无法通过来源装配。请核对职责和进程配置。'));
}

/// 只允许在预览使用的同一份蓝图上确认。
final class LegacyReadOnlyCallMigrationPreview {
  final BlueprintDocument _base;
  final BlueprintDocument _candidate;
  final ServiceCallLink call;
  final ArchitecturePort sourcePort;
  final ArchitecturePort targetPort;

  const LegacyReadOnlyCallMigrationPreview._(
      this._base, this._candidate, this.call, this.sourcePort, this.targetPort);

  BlueprintDocument accept(BlueprintDocument current) {
    if (!identical(current, _base)) {
      throw const FormatException('蓝图已变化，请重新预览迁移。');
    }
    return _candidate;
  }
}

/// 将同一权威状态域的旧提交／收据关系转换成有明确用途的请求端口。
final class LegacyStateCallMigration {
  const LegacyStateCallMigration();

  bool supports(ServiceCallLink call) =>
      call.portLink == null &&
      call.stateDomainRef != null &&
      (call.transport == ServiceCallTransport.inProcess ||
          (call.transport == ServiceCallTransport.kafka && call.brokerRef != null)) &&
      call.semantics == ServiceOperationSemantics.idempotentWrite &&
      call.operations.length == PortStateOperation.values.length &&
      PortStateOperation.values.every((operation) =>
          call.operations.contains(operation.name)) &&
      !call.discoverTarget && !call.retryReadOnly && !call.returnsDirectly;

  LegacyStateCallMigrationPreview preview(BlueprintDocument base,
      {required String linkId, ServiceCallTransport? transport}) {
    const editing = ArchitecturePortEditing();
    editing._requireCurrent(base, base);
    final link = base.architecture.links.where((link) => link.id == linkId).singleOrNull;
    final old = link == null ? null : ServiceCallLink.read(link);
    if (old == null || !supports(old) || (transport != null && old.transport != transport)) {
      throw const FormatException('请选择相应传输上同时声明提交与原结果查询的旧权威状态关系。');
    }
    final domain = old.stateDomainRef!;
    final before = ServiceAssemblyPlan.resolve(base);
    final related = <String>{domain};
    final proposals = <_StateCallProposal>[];
    var candidate = base;
    for (final object in base.architecture.links.where((object) =>
        object.attributes['kind'] == 'serviceCall' &&
        object.attributes['stateDomainRef'] == domain)) {
      final link = ServiceCallLink.read(object)!;
      if (!supports(link)) {
        throw FormatException('同一权威状态域需要一并迁移。请先核对关系 ${link.id} 的操作和传输声明。');
      }
      related.addAll({link.id, link.source, link.target, if (link.brokerRef case final broker?) broker});
      _requireAssembled(before, link.id, related);
      final sourceProcess = before.processFor(link.source)!;
      final targetProcess = before.processFor(link.target)!;
      final (next, ids) = _replace(candidate, link, domain, related);
      candidate = next;
      proposals.add((original: link, sourceProcess: sourceProcess, targetProcess: targetProcess, ids: ids));
    }
    editing._validate(base, candidate, related);
    final after = ServiceAssemblyPlan.resolve(candidate);
    final changes = [for (final proposal in proposals) _verify(after, proposal, domain, related)];
    return LegacyStateCallMigrationPreview._(base, candidate, domain, List.unmodifiable(changes));
  }

  (BlueprintDocument, Map<PortStateOperation, String>) _replace(BlueprintDocument base,
      ServiceCallLink old, String domain, Set<String> related) {
    final allocation = ServiceEditingIds.allocate(base, 'call');
    final allocated = BlueprintDocument.fromJson({
      ...base.toJson(),
      'extensions': allocation.extensions,
    });
    final edit = _PortGraphEdit(allocated);
    final original = edit._links.indexWhere((object) => object.id == old.id);
    final ids = {PortStateOperation.commit: old.id, PortStateOperation.receipt: allocation.id};
    final reserved = ServiceEditingIds.reservedStrings(base);
    for (final operation in PortStateOperation.values) {
      final graph = edit.document();
      final id = ids[operation]!;
      final contract = _contract(operation, reserved);
      final source = _migrationPort(graph, old.source, contract, PortDirection.consume);
      final target = _migrationPort(graph, old.target, contract, PortDirection.provide);
      edit.saveOperation(SaveOperationContract(contract.object));
      edit.add(source);
      edit.add(target);
      final typed = ArchitecturePortLink.create(
        id: id,
        name: '${old.name} · ${operation.label}',
        sourcePortRef: source.id,
        targetPortRef: target.id,
        interaction: PortInteraction.requestResponse,
        viaRef: old.brokerRef,
      ).copyWith(status: old.object.status);
      if (id == old.id) {
        edit._links[original] = typed;
      } else {
        edit._links.insert(original + 1, typed);
      }
      final state = PortStateOwnerBinding.fromJson({'domainRef': domain, 'operation': operation.name});
      final binding = old.transport == ServiceCallTransport.kafka
          ? PortRequestBinding.kafka(_legacyEntryDeadlineMillis, stateOwner: state)
          : PortRequestBinding(_legacyEntryDeadlineMillis, stateOwner: state);
      edit.configureRequest(id, binding);
      related.addAll([id, contract.id, source.id, target.id]);
    }
    return (edit.document(), ids);
  }

  LegacyStateCallChange _verify(ServiceAssemblyPlan after,
      _StateCallProposal proposal, String domain, Set<String> related) {
    final old = proposal.original;
    final calls = {
      for (final entry in proposal.ids.entries)
        entry.key: _requireAssembled(after, entry.value, related),
    };
    if (after.processFor(old.source) != proposal.sourceProcess ||
        after.processFor(old.target) != proposal.targetProcess ||
        calls.entries.any((entry) =>
          entry.value.source != old.source || entry.value.target != old.target ||
          entry.value.transport != old.transport || entry.value.brokerRef != old.brokerRef ||
          entry.value.typedStateOwner?.domainRef != domain ||
          entry.value.typedStateOwner?.operation != entry.key)) {
      throw const FormatException('新端口的进程、职责、传输或状态域与预览不一致。');
    }
    return LegacyStateCallChange._(old, proposal.sourceProcess, proposal.targetProcess, Map.unmodifiable(calls));
  }

  OperationContract _contract(PortStateOperation operation, Set<String> reserved) {
    final stem = 'protocol.state.${operation.name}';
    var id = stem;
    for (var suffix = 2; reserved.contains(id); suffix++) {
      id = '$stem.$suffix';
    }
    List<Map<String, String>> fields(Map<String, OperationFieldType> schema) => [
      for (final entry in schema.entries) {'name': entry.key, 'type': entry.value.name},
    ];
    return OperationContract.read(BlueprintObject(
      id: id,
      kind: 'protocol',
      name: operation.label,
      scope: ScopeKind.project,
      attributes: {
        'kind': OperationContract.kind,
        'version': 1,
        'operation': operation.name,
        'semantics': ServiceCallPlan.stateSemantics(operation).name,
        'request': fields(ServiceCallPlan.stateRequestFields),
        'response': fields(ServiceCallPlan.stateResponseFields),
        'errors': const [],
      },
    ));
  }
}

typedef _StateCallProposal = ({
  ServiceCallLink original,
  String sourceProcess,
  String targetProcess,
  Map<PortStateOperation, String> ids,
});

final class LegacyStateCallChange {
  final ServiceCallLink original;
  final String sourceProcess;
  final String targetProcess;
  final Map<PortStateOperation, ServiceCallLink> calls;

  const LegacyStateCallChange._(this.original, this.sourceProcess, this.targetProcess, this.calls);
}

final class LegacyStateCallMigrationPreview {
  final BlueprintDocument _base;
  final BlueprintDocument _candidate;
  final String domainRef;
  final List<LegacyStateCallChange> changes;

  const LegacyStateCallMigrationPreview._(
      this._base, this._candidate, this.domainRef, this.changes);

  BlueprintDocument accept(BlueprintDocument current) {
    if (!identical(current, _base)) {
      throw const FormatException('蓝图已变化，请重新预览状态关系迁移。');
    }
    return _candidate;
  }
}

(String, String, String) _identity(Diagnostic issue) =>
    (issue.path, issue.explanation, issue.relatedIds.join('\u0000'));

class _PortGraphEdit {
  final BlueprintDocument current;
  late final _ports = [...current.architecture.ports];
  late final _links = [...current.architecture.links];
  late final _protocols = [...current.architecture.protocols];
  final _moduleRefs = <String, List<String>>{};

  _PortGraphEdit(this.current);

  void add(ArchitecturePort port) {
    _ports.add(port);
    final module = current.architecture.moduleInstances
        .where((item) => item.id == port.ownerRef)
        .firstOrNull;
    if (module != null && !module.portRefs.contains(port.id)) {
      _moduleRefs[module.id] = [...module.portRefs, port.id];
    }
  }

  void configure(ArchitecturePort port) {
    final original = _port(port.id);
    if (original.ownerRef != port.ownerRef) {
      throw const FormatException('修改端口归属需要独立操作。');
    }
    _ports[_ports.indexOf(original)] = port;
  }

  void remove(String id) {
    final port = _port(id);
    if (_referenced(id)) {
      throw const FormatException('端口仍被关系或契约引用，请先解除引用。');
    }
    _ports.remove(port);
    for (final module in current.architecture.moduleInstances) {
      if (module.portRefs.contains(id)) {
        _moduleRefs[module.id] =
            module.portRefs.where((ref) => ref != id).toList();
      }
    }
  }

  void saveLink(SaveArchitecturePortLink command) {
    final name = command.name.trim();
    final next = ArchitecturePortLink.create(
      id: command.id,
      name: name,
      sourcePortRef: command.sourcePortRef,
      targetPortRef: command.targetPortRef,
      interaction: command.interaction,
      viaRef: command.viaRef,
    );
    if (!command.replace) {
      _links.add(next);
      return;
    }
    final original = _link(command.id);
    final discovery = ArchitecturePortLink.read(original)?.requestBinding?.discoveryRef;
    _links[_links.indexOf(original)] = original.copyWith(
      name: name,
      refs: [...next.refs, if (discovery != null) discovery],
      attributes: Map.unmodifiable({
        ...({...original.attributes}..remove('viaRef')),
        ...next.attributes,
      }),
    );
  }

  void removeLink(String id) {
    final link = _link(id);
    if (_referenced(id, except: link)) {
      throw const FormatException('端口关系仍被其他对象引用，请先解除引用。');
    }
    _links.remove(link);
  }

  void configureBinding(String id, String field, Map<String, Object>? binding) {
    final link = _link(id);
    final attributes = {...link.attributes}..remove(field);
    if (binding != null) {
      attributes[field] = binding;
    }
    _links[_links.indexOf(link)] = link.copyWith(attributes: attributes);
  }

  void configureRequest(String id, PortRequestBinding? binding) {
    final link = _link(id);
    final old = ArchitecturePortLink.read(link)?.requestBinding?.discoveryRef;
    final next = binding?.discoveryRef;
    configureBinding(id, PortRequestBinding.field, binding?.toJson());
    if (old == next) return;
    final updated = _link(id);
    _links[_links.indexOf(updated)] = updated.copyWith(refs: [
      ...updated.refs.where((ref) => ref != old),
      if (next != null) next,
    ]);
  }

  void configureMessage(String id, PortMessageBinding? binding, String? viaRef) {
    final original = _link(id);
    final attributes = {...original.attributes}..remove(PortMessageBinding.field);
    final link = ArchitecturePortLink.read(original.copyWith(attributes: attributes));
    if (link == null ||
        (link.interaction != PortInteraction.oneWay &&
            link.interaction != PortInteraction.publishSubscribe) ||
        (viaRef != null && binding?.viaKafka != true)) {
      throw const FormatException('请选择单向消息或发布订阅关系。Kafka 消息可以选择中介。');
    }
    final via = binding == null
        ? link.viaRef
        : binding.viaKafka
            ? viaRef ?? link.viaRef
            : null;
    attributes.remove('viaRef');
    _links[_links.indexOf(original)] = original.copyWith(
      refs: via == link.viaRef
          ? original.refs
          : [link.sourcePortRef, link.targetPortRef, if (via != null) via],
      attributes: {
        ...attributes,
        if (binding != null) PortMessageBinding.field: binding.toJson(),
        if (via != null) 'viaRef': via,
      },
    );
  }

  void saveOperation(SaveOperationContract command) {
    final operation = OperationContract.read(command.protocol);
    if (!command.replace) {
      _protocols.add(operation.object);
      return;
    }
    final original =
        _protocol(command.id, OperationContract.isDeclared, '操作契约');
    final old = OperationContract.read(original);
    if (old.version > operation.version ||
        (old.version == operation.version &&
            (old.operation != operation.operation ||
                old.semantics != operation.semantics ||
                !_same(old.request, operation.request) ||
                !_same(old.response, operation.response) ||
                !_same(old.errors, operation.errors)))) {
      throw const FormatException('修改操作契约时请提高版本。');
    }
    _protocols[_protocols.indexOf(original)] = operation.object;
  }

  void saveMessage(SaveMessagePayloadContract command) {
    final payload = MessagePayloadContract.read(command.protocol);
    if (!command.replace) {
      _protocols.add(payload.object);
      return;
    }
    final original =
        _protocol(command.id, MessagePayloadContract.isDeclared, '消息载荷');
    final old = MessagePayloadContract.read(original);
    if (old.version > payload.version ||
        (old.version == payload.version &&
            (old.message != payload.message ||
                !_same(old.payload, payload.payload)))) {
      throw const FormatException('修改消息载荷时请提高版本。');
    }
    _protocols[_protocols.indexOf(original)] = payload.object;
  }

  void removeProtocol(
      String id, bool Function(BlueprintObject) declared, String label) {
    final protocol = _protocol(id, declared, label);
    if (_ports.any((port) => port.contractRef == id) ||
        _referenced(id, except: protocol)) {
      throw FormatException('$label仍被引用，请先解除引用。');
    }
    _protocols.remove(protocol);
  }

  BlueprintObject _protocol(
      String id, bool Function(BlueprintObject) declared, String label) {
    final matches = _protocols.where((item) => item.id == id);
    if (matches.length != 1 || !declared(matches.single)) {
      throw FormatException('请选择唯一的$label。');
    }
    return matches.single;
  }

  bool _same<T>(List<T> first, List<T> second) =>
      first.length == second.length &&
      first.indexed.every((item) => item.$2 == second[item.$1]);

  ArchitecturePort _port(String id) {
    final matches = _ports.where((item) => item.id == id);
    if (matches.length != 1) throw const FormatException('请选择唯一的设计端口。');
    return matches.single;
  }

  BlueprintObject _link(String id) {
    final matches = _links.where((item) => item.id == id);
    if (matches.length != 1 ||
        !ArchitecturePortLink.isDeclared(matches.single)) {
      throw const FormatException('请选择唯一的设计端口关系。');
    }
    return matches.single;
  }

  bool _referenced(String id, {BlueprintObject? except}) =>
      current.architecture.allObjects.any((object) =>
          !identical(object, except) &&
          (object.refs.contains(id) ||
              object.scopeRef == id ||
              object.attributes['protocolRef'] == id ||
              object.attributes['sourcePortRef'] == id ||
              object.attributes['targetPortRef'] == id)) ||
      current.contracts.any((contract) => contract.portRef == id) ||
      current.configuration.any((value) => value.scopeRef == id);

  BlueprintDocument document() {
    final json = current.toJson();
    final graph = json['architecture'] as Map<String, dynamic>;
    graph['ports'] = _ports.map((item) => item.toJson()).toList();
    graph['links'] = _links.map((item) => item.toJson()).toList();
    graph['protocols'] = _protocols.map((item) => item.toJson()).toList();
    graph['moduleInstances'] = [
      for (final module in current.architecture.moduleInstances)
        {
          ...module.toJson(),
          'portRefs': _moduleRefs[module.id] ?? module.portRefs
        },
    ];
    return BlueprintDocument.fromJson(json);
  }
}

sealed class PortEdit {
  final String id;
  const PortEdit(this.id);
}

class AddArchitecturePort extends PortEdit {
  final ArchitecturePort port;
  AddArchitecturePort(this.port) : super(port.id);
}

class ConfigureArchitecturePort extends PortEdit {
  final ArchitecturePort port;
  ConfigureArchitecturePort(this.port) : super(port.id);
}

class RemoveArchitecturePort extends PortEdit {
  const RemoveArchitecturePort(super.id);
}

class SaveArchitecturePortLink extends PortEdit {
  final String name;
  final String sourcePortRef;
  final String targetPortRef;
  final PortInteraction interaction;
  final String? viaRef;
  final bool replace;

  const SaveArchitecturePortLink(
    super.id, {
    required this.name,
    required this.sourcePortRef,
    required this.targetPortRef,
    required this.interaction,
    this.viaRef,
    this.replace = false,
  });
}

class RemoveArchitecturePortLink extends PortEdit {
  const RemoveArchitecturePortLink(super.id);
}

class ConfigurePortRequest extends PortEdit {
  final PortRequestBinding? binding;

  const ConfigurePortRequest(super.id, this.binding);
}

class ConfigurePortResource extends PortEdit {
  final PortResourceBinding? binding;
  final String? postgresqlTable;
  final ClickHouseViewSelection? clickHouseView;
  final NacosCsvSnapshotSelection? nacosCsvSnapshot;

  const ConfigurePortResource(super.id, this.binding, {
    this.postgresqlTable, this.clickHouseView, this.nacosCsvSnapshot,
  });
}

class ConfigurePortIngress extends PortEdit {
  final PortIngressBinding? binding;
  final PortHttpIngressRoute? http;

  const ConfigurePortIngress(super.id, this.binding, {this.http});
}

class SaveOperationContract extends PortEdit {
  final BlueprintObject protocol;
  final bool replace;

  SaveOperationContract(this.protocol, {this.replace = false})
      : super(protocol.id);
}

class RemoveOperationContract extends PortEdit {
  const RemoveOperationContract(super.id);
}

class ConfigurePortObservation extends PortEdit {
  final PortObservationBinding? binding;

  const ConfigurePortObservation(super.id, this.binding);
}

class ConfigurePortLogExport extends PortEdit {
  final PortLogExportBinding? binding;

  const ConfigurePortLogExport(super.id, this.binding);
}

class ConfigurePortLogCollection extends PortEdit {
  final PortLogCollectionBinding? binding;
  const ConfigurePortLogCollection(super.id, this.binding);
}

class ConfigurePortLogStorage extends PortEdit {
  final PortLogStorageBinding? binding;
  const ConfigurePortLogStorage(super.id, this.binding);
}

class ConfigurePortLogArchive extends PortEdit {
  final PortLogArchiveBinding? binding;
  const ConfigurePortLogArchive(super.id, this.binding);
}

class ConfigurePortLogQuery extends PortEdit {
  final PortLogQueryBinding? binding;
  const ConfigurePortLogQuery(super.id, this.binding);
}

class ConfigurePortMessage extends PortEdit {
  final PortMessageBinding? binding;
  final String? viaRef;

  const ConfigurePortMessage(super.id, this.binding, {this.viaRef});
}

class SaveMessagePayloadContract extends PortEdit {
  final BlueprintObject protocol;
  final bool replace;

  SaveMessagePayloadContract(this.protocol, {this.replace = false})
      : super(protocol.id);
}

class RemoveMessagePayloadContract extends PortEdit {
  const RemoveMessagePayloadContract(super.id);
}
