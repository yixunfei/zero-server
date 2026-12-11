import 'package:prototype_domain/prototype_domain.dart';
import 'project_generation.dart';

/// 状态域/负责服务/来源的原子编辑；不隐式迁移持久数据或刷新来源确认。
class ServiceStateEditing {
  const ServiceStateEditing();

  BlueprintDocument add(BlueprintDocument blueprint,
      {required String owner,
      required String name,
      int generation = 0,
      String? dataScopeRef}) {
    _unique(blueprint);
    _owner(blueprint, owner);
    if (dataScopeRef != null) {
      if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion) {
        throw const ProjectGenerationException('请先预览并接受 schema 2.0.0 升级。');
      }
      DataScope.require(blueprint.architecture, dataScopeRef);
    }
    final occupied = <String>{
      for (final object in blueprint.architecture.allObjects) ...[
        object.id,
        ...object.refs,
        if (object.scopeRef != null) object.scopeRef!,
      ],
      for (final role in blueprint.architecture.roles) ..._owned(role),
      for (final binding in blueprint.bindings)
        if (binding.contractRef.startsWith('contract.serviceState.'))
          binding.contractRef.substring('contract.serviceState.'.length),
    };
    final int sequence;
    try {
      sequence = ServiceStateDomain.readAllocationCursor(blueprint.extensions);
    } on FormatException catch (failure) {
      throw ProjectGenerationException(failure.message);
    }
    var number = sequence;
    while (occupied.contains('data.state$number') ||
        occupied.contains('store.state$number')) {
      number++;
    }
    if (number >= ServiceStateDomain.maximumAllocationCursor)
      throw const ProjectGenerationException('状态标识分配已达到设计边界，不能复用旧标识。');
    final domain = BlueprintObject(
        id: 'data.state$number',
        kind: 'dataDomain',
        name: name.trim(),
        scope: ScopeKind.role,
        scopeRef: owner,
        refs: [
          owner,
          'store.state$number',
          if (dataScopeRef != null) dataScopeRef,
        ],
        attributes: {
          'purpose': ServiceStateDomain.purpose,
          'ownerRef': owner,
          'componentRef': 'store.state$number',
          'generation': generation,
          if (dataScopeRef != null) 'dataScopeRef': dataScopeRef,
          'regionScope': 'service',
          'provider': ServiceStateDomain.provider,
          'implementationRef': ServiceStateDomain.implementation,
          'generationMode': 'runtime',
        });
    final parsed = ServiceStateDomain.read(domain)!;
    final result = _replace(blueprint, null, parsed, _source(parsed)).toJson();
    result['extensions'] = {
      ...blueprint.extensions,
      ServiceStateDomain.allocationExtension: number + 1
    };
    return BlueprintDocument.fromJson(result);
  }

  /// 保留数据域和来源ID；只改变明确字段，其他引用仍需用户审查。
  BlueprintDocument update(BlueprintDocument blueprint, String id,
      {required String owner, required String name, required int generation}) {
    final original = _existing(blueprint, id);
    _owner(blueprint, owner);
    if (owner != original.owner && _sharedComponent(blueprint, original)) {
      throw const ProjectGenerationException(
          '这个存储来源还被其他对象使用，不能随单个状态域改换负责服务；原设计保留。');
    }
    final next = ServiceStateDomain.read(original.object.copyWith(
        name: name.trim(),
        scopeRef: owner,
        refs: [
          owner,
          original.component,
          if (original.dataScopeRef case final scope?) scope,
        ],
        attributes: {
          ...original.object.attributes,
          'ownerRef': owner,
          'generation': generation
        }))!;
    final source = blueprint.architecture.components
        .singleWhere((c) => c.id == original.component);
    return _replace(
        blueprint,
        original,
        next,
        source.copyWith(
            scopeRef: owner,
            refs: [owner],
            attributes: {...source.attributes, 'ownerRef': owner}));
  }

  /// 只移除声明及未被其他对象引用的精确来源，不删除数据库、配置或其他对象引用。
  BlueprintDocument remove(BlueprintDocument blueprint, String id) {
    final original = _existing(blueprint, id);
    return _replace(
        blueprint,
        original,
        null,
        _sharedComponent(blueprint, original)
            ? blueprint.architecture.components
                .singleWhere((c) => c.id == original.component)
            : null);
  }

  ServiceStateDomain _existing(BlueprintDocument blueprint, String id) {
    _unique(blueprint);
    final matches = blueprint.architecture.dataDomains.where((d) => d.id == id);
    if (matches.length != 1)
      throw const ProjectGenerationException('状态域已变化，请重新选择；不修改其他对象。');
    final value = ServiceStateDomain.read(matches.single);
    if (value == null)
      throw const ProjectGenerationException('此对象不是通用服务状态，不能覆盖其原有声明。');
    final sources =
        blueprint.architecture.components.where((c) => c.id == value.component);
    if (sources.length != 1)
      throw const ProjectGenerationException('状态存储来源已失效，请先修正引用；原输入保留。');
    value.requireComponent(sources.single);
    return value;
  }

  void _unique(BlueprintDocument blueprint) {
    final ids = <String>{};
    if (blueprint.architecture.allObjects.any((o) => !ids.add(o.id))) {
      throw const ProjectGenerationException('架构标识重复，不能确定要修改哪个对象；原输入保留。');
    }
  }

  void _owner(BlueprintDocument blueprint, String id) {
    final roles = blueprint.architecture.roles.where((r) => r.id == id);
    if (roles.length != 1 || ServiceDesign.read(roles.single)?.remote != true) {
      throw const ProjectGenerationException(
          '请选择一个明确的在线服务负责持久状态；这不会创建房间或消息集群。');
    }
  }

  bool _sharedComponent(
          BlueprintDocument blueprint, ServiceStateDomain value) =>
      blueprint.architecture.allObjects.any((o) =>
          o.id != value.id &&
          o.id != value.component &&
          (o.refs.contains(value.component) || o.scopeRef == value.component));

  BlueprintObject _source(ServiceStateDomain domain) => BlueprintObject(
          id: domain.component,
          kind: 'component',
          name: '${domain.name}的存储来源',
          scope: ScopeKind.role,
          scopeRef: domain.owner,
          refs: [
            domain.owner
          ],
          attributes: {
            'runtime': 'external',
            'provider': ServiceStateDomain.provider,
            'ownerRef': domain.owner
          });

  List<String> _owned(BlueprintObject role) {
    final raw = role.attributes['stateOwnerFor'];
    final values = raw == null
        ? <Object>[]
        : raw is String
            ? <Object>[raw]
            : raw;
    if (values is! List ||
        values.any((v) => v is! String) ||
        values.toSet().length != values.length) {
      throw const ProjectGenerationException('已有状态归属格式无效或重复，不能清除原输入；请先修正。');
    }
    return values.cast<String>();
  }

  BlueprintDocument _replace(
      BlueprintDocument blueprint,
      ServiceStateDomain? old,
      ServiceStateDomain? next,
      BlueprintObject? source) {
    final json = blueprint.toJson();
    final architecture = Map<String, dynamic>.from(json['architecture'] as Map);
    architecture['roles'] = [
      for (final role in blueprint.architecture.roles)
        if (role.id == old?.owner || role.id == next?.owner)
          role.copyWith(attributes: {
            ...role.attributes,
            'stateOwnerFor': [
              for (final id in _owned(role))
                if (id != old?.id && id != next?.id) id,
              if (role.id == next?.owner) next!.id,
            ]
          }).toJson()
        else
          role.toJson(),
    ];
    architecture['dataDomains'] = [
      for (final domain in blueprint.architecture.dataDomains)
        if (domain.id != old?.id)
          domain.toJson()
        else if (next != null)
          next.object.toJson(),
      if (old == null && next != null) next.object.toJson(),
    ];
    architecture['components'] = [
      for (final component in blueprint.architecture.components)
        if (component.id != old?.component)
          component.toJson()
        else if (source != null)
          source.toJson(),
      if (old == null && source != null) source.toJson(),
    ];
    json['architecture'] = architecture;
    return BlueprintDocument.fromJson(json);
  }
}
