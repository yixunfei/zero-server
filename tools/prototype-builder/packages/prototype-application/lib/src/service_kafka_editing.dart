import 'dart:convert';

import 'package:prototype_domain/prototype_domain.dart';

import 'project_generation.dart';
import 'service_assembly_plan.dart';
import 'service_container_deployment.dart';
import 'service_process_environment.dart';

/// 原节点和关系稳定 ID 的显式迁移。应用前核对预览所基于的设计。
final class ServiceKafkaMergePreview {
  final ServiceKafkaBroker removed;
  final ServiceKafkaBroker retained;
  final List<BlueprintObject> references;
  final BlueprintDocument _base;
  final BlueprintDocument _result;

  ServiceKafkaMergePreview._(this.removed, this.retained,
      Iterable<BlueprintObject> references, this._base, this._result)
      : references = List.unmodifiable(references);

  BlueprintDocument apply(BlueprintDocument current) {
    if (!identical(current, _base) &&
        jsonEncode(current.toJson()) != jsonEncode(_base.toJson())) {
      throw const ProjectGenerationException('Kafka 合并预览已经过时，请重新预览。');
    }
    return _result;
  }
}

/// 只编辑 Kafka 拓扑和公开地址，现有服务材料及认证由运行时管理。
class ServiceKafkaEditing {
  const ServiceKafkaEditing();

  BlueprintDocument add(BlueprintDocument blueprint, {bool automatic = false}) {
    final occupied = {
      for (final object in blueprint.architecture.allObjects) ...[
        object.id,
        ...object.refs
      ],
    };
    var number = 1;
    while (occupied.contains('component.kafka$number')) {
      number++;
    }
    final broker = BlueprintObject(
      id: 'component.kafka$number',
      kind: 'component',
      name: 'Kafka $number',
      scope: ScopeKind.project,
      attributes: {
        'purpose': ServiceKafkaBroker.purpose,
        'runtime': 'external',
        'provider': 'kafka',
        'health': 'rpc-topic-readiness',
        if (automatic) 'automatic': true,
      },
    );
    return _write(blueprint, [...blueprint.architecture.components, broker]);
  }

  BlueprintDocument update(BlueprintDocument blueprint, String id,
      {required String name,
      required String bootstrap,
      Map<String, String>? environments,
      String? expectedClusterId}) {
    final broker = _object(blueprint, id);
    final next = broker.copyWith(
        name: name.trim(),
        attributes: {
          ...broker.attributes,
        }
          ..remove('automatic')
          ..remove('bootstrap')
          ..removeWhere((key, _) =>
              expectedClusterId != null && key == 'expectedClusterId')
          ..removeWhere(
              (key, _) => environments != null && key == 'environmentBootstrap')
          ..addAll({
            if (bootstrap.trim().isNotEmpty) 'bootstrap': bootstrap.trim(),
            if (expectedClusterId != null && expectedClusterId.trim().isNotEmpty)
              'expectedClusterId': expectedClusterId.trim(),
            if (environments != null && environments.isNotEmpty)
              'environmentBootstrap': {
                for (final entry in environments.entries)
                  entry.key: entry.value.trim(),
              },
          }));
    final checked = ServiceKafkaBroker.read(next)!;
    for (final id in checked.environmentBootstrap.keys) {
      if (ServiceProcessEnvironment.target(blueprint.architecture, id) ==
          null) {
        throw FormatException('Kafka 地址覆盖引用了失效的环境 $id，请选择已定义环境。');
      }
    }
    return _write(blueprint, [
      for (final component in blueprint.architecture.components)
        component.id == id ? next : component,
    ]);
  }

  ServiceKafkaBroker find(BlueprintDocument blueprint, String id) =>
      ServiceKafkaBroker.read(_object(blueprint, id))!;

  ServiceKafkaMergePreview previewMerge(
      BlueprintDocument blueprint, String fromId, String toId) {
    if (fromId == toId) {
      throw const ProjectGenerationException('请选择两个不同的 Kafka 集群。');
    }
    final removed = find(blueprint, fromId);
    final retained = find(blueprint, toId);
    if (ServiceContainerSettings.read(blueprint)
        .resources
        .containsKey(fromId)) {
      throw ProjectGenerationException('先在容器产物中关闭 $fromId 的本地部署，再合并已有引用。');
    }
    final references = <BlueprintObject>[];
    final json = blueprint.toJson();
    final graph = json['architecture'] as Map<String, dynamic>;
    graph['components'] = [
      for (final node in blueprint.architecture.components)
        if (node.id != fromId) node.toJson(),
    ];
    graph['links'] = [
      for (final link in blueprint.architecture.links)
        _mergeReference(
                link, fromId, toId, references, const ['brokerRef', 'viaRef'])
            .toJson(),
    ];
    graph['messageContracts'] = [
      for (final message in blueprint.architecture.messageContracts)
        _mergeReference(
                message, fromId, toId, references, const ['brokerComponentRef'])
            .toJson(),
    ];
    final unresolved =
        _referencePath({...json}..remove('editorView'), fromId, '');
    if (unresolved != null) {
      throw ProjectGenerationException(
          '引用 $unresolved 需要单独迁移，请在该对象上先调整 $fromId。');
    }
    final result = BlueprintDocument.fromJson(json);
    final original = ServiceAssemblyPlan.resolve(blueprint)
        .diagnostics
        .where((issue) => issue.blocking)
        .map((issue) => (issue.code, issue.path, issue.explanation))
        .toSet();
    final newIssue = ServiceAssemblyPlan.resolve(result)
        .diagnostics
        .where((issue) =>
            issue.blocking &&
            !original.contains((issue.code, issue.path, issue.explanation)))
        .firstOrNull;
    if (newIssue != null)
      throw ProjectGenerationException(newIssue.explanation);
    return ServiceKafkaMergePreview._(
        removed, retained, references, blueprint, result);
  }

  BlueprintObject _mergeReference(BlueprintObject object, String fromId,
      String toId, List<BlueprintObject> references, List<String> fields) {
    final used =
        fields.where((field) => object.attributes[field] == fromId).toList();
    if (used.isEmpty) return object;
    references.add(object);
    return object.copyWith(
      refs:
          {for (final ref in object.refs) ref == fromId ? toId : ref}.toList(),
      attributes: {...object.attributes, for (final field in used) field: toId},
    );
  }

  String? _referencePath(Object? value, String id, String path) {
    if (value == id) return path;
    if (value is Map) {
      for (final entry in value.entries) {
        final next = path.isEmpty ? '${entry.key}' : '$path.${entry.key}';
        if (entry.key == id) return next;
        final found = _referencePath(entry.value, id, next);
        if (found != null) return found;
      }
    } else if (value is List) {
      for (final (index, item) in value.indexed) {
        final found = _referencePath(item, id, '$path[$index]');
        if (found != null) return found;
      }
    }
    return null;
  }

  BlueprintObject _object(BlueprintDocument blueprint, String id) {
    final objects =
        blueprint.architecture.allObjects.where((object) => object.id == id);
    if (objects.length != 1 || !ServiceKafkaBroker.isBroker(objects.single)) {
      throw const ProjectGenerationException('请选择唯一且有效的 Kafka 节点。');
    }
    return objects.single;
  }

  BlueprintDocument remove(BlueprintDocument blueprint, String id) {
    _object(blueprint, id);
    if (_referenced(blueprint, id)) {
      throw const ProjectGenerationException('该 Kafka 节点仍被引用，请先修改或删除相关关系。');
    }
    return _removeNode(blueprint, id);
  }

  /// 只回收随调用自动添加、且仍未经编辑和无引用的组件。
  BlueprintDocument prune(BlueprintDocument blueprint, String? id) {
    if (id == null || _referenced(blueprint, id)) return blueprint;
    final objects =
        blueprint.architecture.allObjects.where((object) => object.id == id);
    if (objects.length != 1 ||
        !ServiceKafkaBroker.isBroker(objects.single) ||
        objects.single.attributes['automatic'] != true) return blueprint;
    return _removeNode(blueprint, id);
  }

  BlueprintDocument _removeNode(BlueprintDocument blueprint, String id) {
    final next = _write(blueprint,
        blueprint.architecture.components.where((object) => object.id != id));
    final selection = ServiceContainerSettings.tryRead(blueprint);
    if (selection == null || !selection.resources.containsKey(id)) return next;
    return ServiceContainerSettings(
      processes: selection.processes,
      resources: {...selection.resources}..remove(id),
      hostIngress: selection.hostIngress,
    ).install(next);
  }

  bool _referenced(BlueprintDocument blueprint, String id) =>
      blueprint.architecture.ports.any((port) => port.ownerRef == id) ||
      blueprint.architecture.allObjects.any((object) =>
          object.refs.contains(id) ||
          object.scopeRef == id ||
          object.attributes['brokerRef'] == id ||
          object.attributes['brokerComponentRef'] == id ||
          (ArchitecturePortLink.isDeclared(object) &&
              object.attributes['viaRef'] == id)) ||
      blueprint.requirements.nodes.any((node) =>
          node.ownerRef == id ||
          node.stateRefs.contains(id) ||
          node.constraintRefs.contains(id));

  BlueprintDocument _write(
      BlueprintDocument blueprint, Iterable<BlueprintObject> components) {
    final json = blueprint.toJson();
    final graph = json['architecture'] as Map<String, dynamic>;
    graph['components'] =
        components.map((component) => component.toJson()).toList();
    return BlueprintDocument.fromJson(json);
  }
}
