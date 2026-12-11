import 'architecture_port.dart';
import 'operation_contract.dart';
import 'models.dart';
import 'module_instance.dart';
import 'port_log_collection.dart';
import 'port_log_archive.dart';

/// 校验设计拓扑。是否有运行贡献由装配层另行判断。
List<Diagnostic> validateArchitecturePorts(BlueprintDocument blueprint) {
  final graph = blueprint.architecture;
  final links = graph.links.where(ArchitecturePortLink.isDeclared);
  final protocols = graph.protocols.where((object) =>
      OperationContract.isDeclared(object) ||
      MessagePayloadContract.isDeclared(object));
  if (graph.ports.isEmpty &&
      links.isEmpty &&
      protocols.isEmpty &&
      !graph.moduleInstances.any((module) => module.portRefs.isNotEmpty)) {
    return const [];
  }
  final validation = _PortValidation(blueprint);
  for (final protocol in protocols) {
    validation.checkProtocol(protocol);
  }
  if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion) {
    validation.reject('ports', const [], '设计端口及其关系需要 schema 2.0.0。');
  }
  for (final port in graph.ports) {
    validation.checkPort(port);
  }
  for (final module in graph.moduleInstances) {
    validation.checkModule(module);
  }
  for (final link in links) {
    validation.checkLink(link);
  }
  return List.unmodifiable(validation.issues);
}

class _PortValidation {
  final BlueprintDocument blueprint;
  final issues = <Diagnostic>[];
  final _counts = <String, int>{};
  late final _ports = {for (final port in _graph.ports) port.id: port};
  late final _roles = {for (final role in _graph.roles) role.id};
  late final _components = {
    for (final component in _graph.components)
      if (component.attributes['runtime'] == 'external') component.id,
  };
  late final _modules = {
    for (final module in _graph.moduleInstances) module.id: module
  };
  late final _listeners = {
    for (final endpoint in _graph.endpoints) endpoint.id: endpoint
  };
  late final _contractCounts = <String, int>{};
  final _operations = <String>{};
  final _messages = <String>{};

  ArchitectureBlueprint get _graph => blueprint.architecture;

  _PortValidation(this.blueprint) {
    for (final id in [
      blueprint.project.id,
      ..._graph.allObjects.map((object) => object.id),
      ..._graph.moduleInstances.map((module) => module.id),
      ..._graph.ports.map((port) => port.id),
      ...blueprint.requirements.nodes.map((node) => node.id),
      ...blueprint.requirements.acceptanceCases.map((item) => item.id),
    ]) {
      _counts.update(id, (count) => count + 1, ifAbsent: () => 1);
    }
    for (final contract in blueprint.contracts) {
      _contractCounts.update(contract.id, (count) => count + 1,
          ifAbsent: () => 1);
    }
  }

  void checkProtocol(BlueprintObject object) {
    final message = MessagePayloadContract.isDeclared(object);
    try {
      final id = message
          ? MessagePayloadContract.read(object).id
          : OperationContract.read(object).id;
      if (!_unique(id)) {
        throw FormatException('${message ? '消息载荷' : '操作契约'} ID 必须在架构中唯一。');
      }
      (message ? _messages : _operations).add(id);
      _contractCounts.update(id, (count) => count + 1, ifAbsent: () => 1);
    } on FormatException catch (failure) {
      issues.add(Diagnostic(
        code: message
            ? MessagePayloadContract.diagnosticCode
            : OperationContract.diagnosticCode,
        severity: DiagnosticSeverity.error,
        path: 'architecture.protocols.${object.id}',
        relatedIds: [object.id],
        explanation: failure.message,
        blocking: true,
      ));
    }
  }

  void checkPort(ArchitecturePort port) {
    final path = 'ports.${port.id}';
    final ids = [port.id, port.ownerRef];
    if (!ModuleInstanceSpec.isValidId(port.id) ||
        port.name.trim().isEmpty ||
        !_unique(port.id)) {
      reject(path, ids, '设计端口需要非空名称和唯一稳定 ID。');
    }
    final module = _modules[port.ownerRef];
    final role = module?.ownerRef ?? port.ownerRef;
    if (!_unique(port.ownerRef) ||
        (module == null &&
            !_roles.contains(role) &&
            !_components.contains(role)) ||
        (module != null && (!_roles.contains(role) || !_unique(role)))) {
      reject('$path.ownerRef', ids, '设计端口需要归属唯一服务、内部模块或外部组件。');
    } else if (module != null && !module.portRefs.contains(port.id)) {
      reject('$path.ownerRef', ids, '端口归属与模块端口清单不一致。');
    }
    final contract = port.contractRef;
    if (contract != null && _contractCounts[contract] != 1) {
      reject('$path.contractRef', [...ids, contract], '端口需要引用唯一的已声明契约。');
    }
    final binding = port.transportBindingRef;
    if (binding != null) {
      final endpoint = _listeners[binding];
      if (endpoint == null ||
          !_unique(binding) ||
          (endpoint.attributes['ownerRef'] ?? endpoint.scopeRef) != role) {
        reject('$path.transportBindingRef', [...ids, binding],
            '传输绑定需要引用同一归属服务的唯一监听端点。');
      }
    }
  }

  void checkModule(ModuleInstanceSpec module) {
    final seen = <String>{};
    for (final ref in module.portRefs) {
      if (!_unique(ref) ||
          _ports[ref]?.ownerRef != module.id ||
          !seen.add(ref)) {
        reject('moduleInstances.${module.id}.portRefs', [module.id, ref],
            '模块端口清单需要引用归属该模块的唯一设计端口。');
      }
    }
  }

  void checkLink(BlueprintObject object) {
    final path = 'links.${object.id}';
    final link = ArchitecturePortLink.read(object);
    if (link == null || !_unique(object.id)) {
      reject(path, [object.id, ...object.refs],
          '端口关系需要唯一 ID、名称、交互、不同的端口、有效中介及与交互匹配的绑定。');
      return;
    }
    final ids = [object.id, link.sourcePortRef, link.targetPortRef];
    final source = _ports[link.sourcePortRef];
    final target = _ports[link.targetPortRef];
    if (source == null ||
        target == null ||
        !_unique(source.id) ||
        !_unique(target.id)) {
      reject(path, ids, '端口关系两端都需要引用唯一的设计端口。');
      return;
    }
    if (source.direction != PortDirection.consume ||
        target.direction != PortDirection.provide) {
      reject(path, ids, '端口关系需要从发起方的消费端口指向提供端口。');
    }
    if (link.viaRef case final via?) {
      if (!_unique(via) ||
          !_components.contains(via) ||
          source.ownerRef == via ||
          target.ownerRef == via) {
        reject('$path.viaRef', [...ids, via], '中介需要引用与两端归属不同的唯一外部组件。');
      }
    }
    if (link.requestBinding?.discoveryRef case final discovery?) {
      if (!_unique(discovery) || !_components.contains(discovery) ||
          source.ownerRef == discovery || target.ownerRef == discovery) {
        reject('$path.requestBinding.discoveryRef', [...ids, discovery],
            '发现节点需要独立的唯一外部组件。');
      }
    }
    if (source.contractRef != null &&
        target.contractRef != null &&
        source.contractRef != target.contractRef) {
      reject(path, ids, '端口关系两端声明了不同契约。');
    }
    if (link.requestBinding != null &&
        (source.contractRef != target.contractRef ||
            !_operations.contains(source.contractRef) ||
            source.transportBindingRef != null ||
            target.transportBindingRef != null)) {
      reject('$path.requestBinding', ids, '运行请求需要两端引用同一操作契约，传输由关系绑定统一声明。');
    }
    if (link.ingressBinding != null &&
        (source.contractRef != target.contractRef ||
            !_operations.contains(source.contractRef) ||
            source.transportBindingRef != null ||
            target.transportBindingRef == null)) {
      reject('$path.ingressBinding', ids, '入口关系需要两端引用同一操作契约，并由提供端口选择监听。');
    }
    if (link.logQueryBinding != null && (source.contractRef != null ||
        target.contractRef != null || source.transportBindingRef != null ||
        target.transportBindingRef == null)) {
      reject('$path.logQueryBinding', ids,
          '日志读取使用内置只读契约，由采集模块提供端口选择监听。');
    }
    if (link.messageBinding != null &&
        (source.contractRef != target.contractRef ||
            !_messages.contains(source.contractRef) ||
            source.transportBindingRef != null ||
            target.transportBindingRef != null)) {
      reject('$path.messageBinding', ids, '消息投递需要两端引用同一消息载荷契约，传输由关系绑定统一声明。');
    }
    if (link.observationBinding != null &&
        (source.contractRef != null ||
            target.contractRef != null ||
            source.transportBindingRef != null ||
            target.transportBindingRef != null)) {
      reject('$path.observationBinding', ids,
          '状态轮询使用内置只读指标契约，两端需清除自定义契约和监听引用。');
    }
    if (link.logExportBinding != null &&
        (source.contractRef != null ||
            target.contractRef != null ||
            source.transportBindingRef != null ||
            target.transportBindingRef != null)) {
      reject('$path.logExportBinding', ids,
          '日志出口使用内置日志契约，两端需清除自定义契约和监听引用。');
    }
    final logBinding = link.logCollectionBinding != null ? PortLogCollectionBinding.field :
        link.logStorageBinding != null ? PortLogStorageBinding.field :
        link.logArchiveBinding != null ? PortLogArchiveBinding.field : null;
    if (logBinding != null && (source.contractRef != null || target.contractRef != null ||
        source.transportBindingRef != null || target.transportBindingRef != null)) {
      reject('$path.$logBinding', ids, '日志采集与存储使用内置日志格式，两端需清除自定义契约和监听引用。');
    }
    if (link.resourceBinding != null &&
        (source.contractRef != null ||
            target.contractRef != null ||
            source.transportBindingRef != null ||
            target.transportBindingRef != null)) {
      reject('$path.resourceBinding', ids,
          switch (link.resourceBinding) {
            PortResourceBinding.localCache => '本地缓存绑定使用内置缓存接口，两端需清除自定义契约和监听引用。',
            PortResourceBinding.nacosPublication => 'Nacos 发布使用内置发现接口，两端需清除自定义契约和监听引用。',
            PortResourceBinding.clickHouseView => 'ClickHouse 只读视图使用内置查询接口，两端需清除自定义契约和监听引用。',
            PortResourceBinding.nacosCsvSnapshot => 'Nacos CSV 配置来源使用内置快照接口，两端需清除自定义契约和监听引用。',
            _ => 'Redis 后端绑定使用内置接口，两端需清除自定义契约和监听引用。',
          });
    }
  }

  bool _unique(String id) => _counts[id] == 1;

  void reject(String path, List<String> ids, String message) {
    issues.add(Diagnostic(
      code: 'ARCH-PORT-01',
      severity: DiagnosticSeverity.error,
      path: 'architecture.$path',
      relatedIds: ids,
      explanation: message,
      blocking: true,
    ));
  }
}
