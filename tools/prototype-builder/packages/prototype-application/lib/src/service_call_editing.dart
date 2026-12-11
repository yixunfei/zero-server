import 'package:prototype_domain/prototype_domain.dart';
import 'config_csv_schema.dart' show configCsvSame;
import 'project_generation.dart';
import 'service_editing_ids.dart';
import 'service_kafka_editing.dart';

/// 修改既有links；上游移动/移除服务不隐式删除调用或覆盖旧输入。
class ServiceCallEditing {
  const ServiceCallEditing();
  BlueprintDocument add(BlueprintDocument blueprint,
      {required String source,
      required String target,
      required Iterable<String> operations,
      ServiceCallTransport transport = ServiceCallTransport.inProcess,
      ServiceOperationSemantics semantics =
          ServiceOperationSemantics.unspecified,
      String? stateDomainRef,
      bool retryReadOnly = false,
      bool discoverTarget = false,
      bool returnDirectly = false,
      String? brokerRef,
      String? name}) {
    final (caller, callee) = _ends(blueprint, source, target);
    final (design, broker) =
        _broker(blueprint, source, target, transport, brokerRef);
    final allocation = ServiceEditingIds.allocate(blueprint, 'call');
    final link = BlueprintObject(
        id: allocation.id,
        kind: 'link',
        name: _name(name, '${caller.name}调用${callee.name}'),
        scope: ScopeKind.role,
        scopeRef: source,
        refs: const []);
    final declared = _declare(
        link,
        source,
        target,
        operations,
        transport,
        semantics,
        stateDomainRef,
        retryReadOnly,
        discoverTarget,
        returnDirectly,
        broker);
    return _replace(design, [...design.architecture.links, declared],
        extensions: allocation.extensions);
  }

  BlueprintObject _declare(
      BlueprintObject link,
      String source,
      String target,
      Iterable<String> operations,
      ServiceCallTransport transport,
      ServiceOperationSemantics semantics,
      String? stateDomainRef,
      bool retryReadOnly,
      bool discoverTarget,
      bool returnDirectly,
      String? broker) {
    final declaration = link.copyWith(scopeRef: source, refs: [
      source,
      target,
      if (stateDomainRef != null) stateDomainRef,
      if (broker != null) broker,
    ], attributes: {
      'kind': 'serviceCall',
      'sourceRef': source,
      'targetRef': target,
      'transport': transport.name,
      'operations': operations.toList(),
      if (semantics != ServiceOperationSemantics.unspecified)
        'semantics': semantics.name,
      if (stateDomainRef != null) 'stateDomainRef': stateDomainRef,
      if (retryReadOnly) 'retryReadOnly': true,
      if (discoverTarget) 'discoverTarget': true,
      if (returnDirectly) ServiceCallLink.returnDirectlyField: true,
      if (broker != null) 'brokerRef': broker,
    });
    ServiceCallLink.read(declaration);
    return declaration;
  }

  String _name(String? value, String previous) =>
      value == null || value.trim().isEmpty ? previous : value.trim();

  (BlueprintDocument, String?) _broker(
      BlueprintDocument blueprint,
      String source,
      String target,
      ServiceCallTransport transport,
      String? requested) {
    if (transport != ServiceCallTransport.kafka) return (blueprint, null);
    const editing = ServiceKafkaEditing();
    if (requested != null && requested.isNotEmpty)
      return (blueprint, editing.find(blueprint, requested).id);
    final existing = blueprint.architecture.components
        .where(ServiceKafkaBroker.isBroker)
        .map((object) => object.id)
        .toSet();
    final attached = <String>{
      for (final link in blueprint.architecture.links)
        if ([link.attributes['sourceRef'], link.attributes['targetRef']]
            .any({source, target}.contains))
          if (link.attributes['brokerRef'] case final String id
              when existing.contains(id))
            id,
    };
    final candidates = attached.isNotEmpty ? attached : existing;
    if (candidates.length == 1)
      return (blueprint, editing.find(blueprint, candidates.single).id);
    if (candidates.isNotEmpty) {
      throw const ProjectGenerationException('有多个 Kafka 节点，请明确选择此关系使用的节点。');
    }
    final next = editing.add(blueprint, automatic: true);
    return (next, next.architecture.components.last.id);
  }

  (BlueprintObject, BlueprintObject) _ends(
      BlueprintDocument blueprint, String source, String target) {
    if (source == target) {
      throw const ProjectGenerationException('调用方和接收方必须是不同的服务。');
    }
    final roles = blueprint.architecture.roles;
    final callers = roles.where((r) => r.id == source);
    final targets = roles.where((r) => r.id == target);
    final objects = blueprint.architecture.allObjects;
    if (callers.length != 1 ||
        targets.length != 1 ||
        objects.where((object) => object.id == source).length != 1 ||
        objects.where((object) => object.id == target).length != 1) {
      throw const ProjectGenerationException('请先选择明确的调用服务和目标服务。');
    }
    return (callers.single, targets.single);
  }

  BlueprintDocument remove(BlueprintDocument blueprint, String id) {
    final matches = blueprint.architecture.links.where((l) => l.id == id);
    if (matches.length != 1 ||
        matches.single.attributes['kind'] != 'serviceCall') {
      throw const ProjectGenerationException('该服务调用已变化；不会删除其他架构对象。');
    }
    final next = _replace(blueprint,
        blueprint.architecture.links.where((link) => link.id != id).toList(),
        extensions: ServiceEditingIds.retire(blueprint, 'call', id));
    final broker = matches.single.attributes['brokerRef'];
    return const ServiceKafkaEditing()
        .prune(next, broker is String ? broker : null);
  }

  /// 编辑现有调用保留稳定 ID 及名称，引用同步更新。
  /// [convertDirectInterface] 允许已启用的直连使用明确指定的普通调用传输。
  BlueprintDocument update(BlueprintDocument blueprint, String id,
      {required String source,
      required String target,
      required Iterable<String> operations,
      ServiceCallTransport? transport,
      ServiceOperationSemantics? semantics,
      String? stateDomainRef,
      bool clearStateDomain = false,
      bool? retryReadOnly,
      bool? discoverTarget,
      bool? returnDirectly,
      String? brokerRef,
      bool convertDirectInterface = false,
      String? name}) {
    if (clearStateDomain && stateDomainRef != null) {
      throw const ProjectGenerationException('不能同时移除和指定状态域，请保留一个明确选择。');
    }
    final matches = blueprint.architecture.links.where((l) => l.id == id);
    if (matches.length != 1) {
      throw const ProjectGenerationException('该服务调用已变化，请重新检查原声明。');
    }
    final link = matches.single;
    if (convertDirectInterface) {
      if (transport == null ||
          transport.direct ||
          !ServiceDirectRoute.isDeclared(link) ||
          blueprint.architecture.allObjects.where((o) => o.id == id).length !=
              1) {
        throw const ProjectGenerationException(
            '请选择唯一且已启用的直连，并明确选择同进程或 Kafka 调用。');
      }
    } else if (link.attributes['kind'] != 'serviceCall') {
      throw const ProjectGenerationException('该服务调用已变化，请重新检查原声明。');
    }
    final original = ServiceCallLink.read(link)!;
    _ends(blueprint, source, target);
    final selectedTransport = transport ?? original.transport;
    final (design, broker) = _broker(blueprint, source, target,
        selectedTransport, brokerRef ?? original.brokerRef);
    final replacement = _declare(
        link.copyWith(name: _name(name, original.name), scope: ScopeKind.role),
        source,
        target,
        operations,
        selectedTransport,
        semantics ?? original.semantics,
        clearStateDomain ? null : stateDomainRef ?? original.stateDomainRef,
        retryReadOnly ?? original.retryReadOnly,
        discoverTarget ?? original.discoverTarget,
        returnDirectly ?? original.returnsDirectly,
        broker);
    if (identical(design, blueprint) &&
        configCsvSame(original.object.toJson(), replacement.toJson())) {
      return blueprint;
    }
    final next = _replace(design, [
      for (final link in design.architecture.links)
        link.id == id ? replacement : link
    ]);
    return const ServiceKafkaEditing().prune(next, original.brokerRef);
  }

  BlueprintDocument _replace(
      BlueprintDocument blueprint, List<BlueprintObject> links,
      {Map<String, dynamic>? extensions}) {
    final json = blueprint.toJson();
    final architecture = Map<String, dynamic>.from(json['architecture'] as Map);
    architecture['links'] = links.map((link) => link.toJson()).toList();
    json['architecture'] = architecture;
    if (extensions != null) json['extensions'] = extensions;
    return BlueprintDocument.fromJson(json);
  }
}
