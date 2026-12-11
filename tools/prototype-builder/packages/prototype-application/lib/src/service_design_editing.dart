import 'package:prototype_domain/prototype_domain.dart';
import 'service_material_reference.dart';
import 'service_editing_ids.dart';
import 'project_generation.dart';
import 'service_assembly_plan.dart';

/// 一次明确的职责分配预览。集合只读；装配结果供 UI 复用同次诊断，
/// 不可把此预览当作应用授权或生成准入，应用时会重新计算当前设计。
class ServiceCapabilityAssignmentPreview {
  final ServiceAssemblyPlan assembly;
  final ServiceDesign? target;
  final Set<OnlineCapability> additions;
  final String? blockedReason;

  ServiceCapabilityAssignmentPreview._(
      this.assembly, this.target, this.blockedReason)
      : additions = assembly.unassignedOnlineCapabilities;

  bool get canApply => blockedReason == null && additions.isNotEmpty;
}

/// 编辑现有角色，不替换整份架构；变更后失效引用保留给共享校验定位。
class ServiceDesignEditing {
  const ServiceDesignEditing();

  /// 新增独立逻辑角色。调用方按当前运行边界决定是否同时放入进程。
  BlueprintDocument add(
      BlueprintDocument blueprint, ServiceRuntimeLocation location,
      {String? name}) {
    final allocation = ServiceEditingIds.allocate(blueprint, 'role');
    final sequence = allocation.id.substring('role.service'.length);
    final role = BlueprintObject(
      id: allocation.id,
      kind: 'role',
      name: name ??
          '${location == ServiceRuntimeLocation.local ? '本地模块' : '在线服务'}$sequence',
      scope: ScopeKind.role,
    );
    final json = save(blueprint,
            ServiceDesign(role: role, location: location, features: const []))
        .toJson();
    json['extensions'] = allocation.extensions;
    return BlueprintDocument.fromJson(json);
  }

  /// 移除唯一角色和由编辑器维护的监听，解除简单进程放置。
  /// 业务、数据、调用、详细放置和覆盖仍保留，交给共享诊断解释影响。
  BlueprintDocument remove(BlueprintDocument blueprint, String id) {
    final architecture = blueprint.architecture;
    if (architecture.roles.where((role) => role.id == id).length != 1 ||
        architecture.allObjects.where((object) => object.id == id).length !=
            1) {
      throw const ProjectGenerationException('请选择唯一的服务，原设计保留。');
    }
    if (architecture.moduleInstances.any((module) => module.ownerRef == id)) {
      throw const ProjectGenerationException('该服务仍拥有模块实例，请先在模块属性中移除。');
    }
    if (architecture.ports.any((port) =>
        port.ownerRef == id ||
        architecture.endpoints.any((endpoint) =>
            endpoint.id == port.transportBindingRef &&
            _managedEndpoint(endpoint, id)))) {
      throw const ProjectGenerationException('该服务或其监听端点仍有关联的设计端口，请先解除引用。');
    }
    final json = blueprint.toJson();
    json['extensions'] = ServiceEditingIds.retire(blueprint, 'role', id);
    final graph = json['architecture'] as Map<String, dynamic>;
    graph['roles'] = [
      for (final role in architecture.roles)
        if (role.id != id) role.toJson(),
    ];
    graph['endpoints'] = [
      for (final endpoint in architecture.endpoints)
        if (!_managedEndpoint(endpoint, id) ||
            architecture.allObjects.where((o) => o.id == endpoint.id).length !=
                1)
          endpoint.toJson(),
    ];
    final emptied = <String>[];
    graph['deployments'] = [
      for (final process in architecture.deployments)
        (architecture.allObjects.where((o) => o.id == process.id).length == 1
                ? _detach(process, id, emptied)
                : process)
            .toJson(),
    ];
    var result = BlueprintDocument.fromJson(json);
    for (final process in emptied) {
      try {
        result = removeEmptyProcess(result, processId: process);
      } on ProjectGenerationException {
        // 仍有外部引用或详细放置时保留进程，准入会指出待修复对象。
      }
    }
    return result;
  }

  bool _managedEndpoint(BlueprintObject endpoint, String roleId) {
    final transport = endpoint.attributes['transport'];
    return const {'tcp', 'websocket', 'http'}.contains(transport) &&
        endpoint.id == 'endpoint.$roleId.$transport' &&
        endpoint.scopeRef == roleId &&
        endpoint.attributes['ownerRef'] == roleId &&
        endpoint.refs.length == 1 &&
        endpoint.refs.single == roleId &&
        endpoint.attributes.keys.every(
            const {'ownerRef', 'transport', 'security', 'bind'}.contains);
  }

  BlueprintObject _detach(
      BlueprintObject process, String roleId, List<String> emptied) {
    final refs = process.attributes['roleRefs'];
    if (!isSimpleServiceProcess(process) ||
        refs is! List ||
        !refs.contains(roleId) ||
        refs.any((ref) => ref is! String) ||
        (process.refs.isNotEmpty &&
            (process.refs.length != refs.length ||
                !process.refs.toSet().containsAll(refs)))) {
      return process;
    }
    final remaining = refs.where((ref) => ref != roleId).toList();
    if (remaining.isEmpty) emptied.add(process.id);
    return process.copyWith(
      refs: process.refs.where((ref) => ref != roleId).toList(),
      attributes: {...process.attributes, 'roleRefs': remaining},
    );
  }

  /// 预览未分配在线需求和明确的接收服务。不猜测未知/歧义声明；
  /// 端口、数据域、进程等尚未配置不妨碍分配，仍由同一装配结果报告。
  ServiceCapabilityAssignmentPreview previewUnassignedOnlineCapabilities(
      BlueprintDocument blueprint,
      {required String? roleId}) {
    final assembly = ServiceAssemblyPlan.resolve(blueprint);
    ServiceCapabilityAssignmentPreview blocked(String reason) =>
        ServiceCapabilityAssignmentPreview._(assembly, null, reason);
    final RuntimeBoundary? boundary;
    try {
      boundary = RuntimeBoundary.read(blueprint.extensions);
    } on FormatException {
      return blocked('运行边界格式无效，请先在需求阶段修正；原输入保留。');
    }
    if (boundary == null) return blocked('请先在需求阶段明确运行边界和在线功能。');
    final boundaryErrors = const BlueprintValidator()
        .validate(blueprint)
        .where((d) => d.blocking && d.code.startsWith('BOUNDARY-'));
    if (boundaryErrors.isNotEmpty) {
      return blocked('运行边界存在冲突，请先修正：${boundaryErrors.first.explanation}');
    }
    if (!boundary.networkRequired) return blocked('不联网方案没有可分配的在线需求。');
    final ids = <String>{};
    for (final object in blueprint.architecture.allObjects) {
      if (!ids.add(object.id)) {
        return blocked('存在重复的架构标识，无法确定职责归属；请先修正，原输入保留。');
      }
    }
    for (final role in blueprint.architecture.roles) {
      try {
        if (ServiceDesign.read(role) == null) {
          return blocked('“${role.name}”尚未明确运行位置和职责，请先修正后再分配。');
        }
      } on FormatException {
        return blocked('“${role.name}”的职责声明无法识别，请先修正后再分配。');
      }
    }
    final matches = assembly.services.where((s) => s.id == roleId);
    if (matches.length != 1) return blocked('请选择一个明确存在的接收服务。');
    final target = matches.single;
    if (!target.remote) return blocked('本地模块不能承担在线需求，请选择在线服务。');
    return ServiceCapabilityAssignmentPreview._(assembly, target, null);
  }

  /// 将用户已审查的完整差集加入明确服务。陈旧/空预览受控拒绝，
  /// 不抢占其他服务，不创建数据、入口、部署或材料，保留全部其他输入。
  BlueprintDocument assignUnassignedOnlineCapabilities(
      BlueprintDocument blueprint,
      {required String roleId,
      required Set<OnlineCapability> expectedAdditions}) {
    final preview =
        previewUnassignedOnlineCapabilities(blueprint, roleId: roleId);
    if (preview.blockedReason != null) {
      throw ProjectGenerationException(preview.blockedReason!);
    }
    if (!preview.canApply ||
        preview.additions.length != expectedAdditions.length ||
        !preview.additions.containsAll(expectedAdditions)) {
      throw const ProjectGenerationException('待分配功能已变化，请重新审查当前目标和差异后再应用。');
    }
    final target = preview.target!;
    return save(
        blueprint,
        ServiceDesign(
            role: target.role,
            location: target.location,
            features: {...target.features, ...preview.additions}));
  }

  /// 绑定一个具体监听；取消只移除该入口，其他输入保留。
  BlueprintDocument configureEndpoint(BlueprintDocument blueprint,
      {required String roleId,
      required String transport,
      required bool enabled,
      String? endpointId,
      ServiceEndpointSecurity? security,
      String host = '127.0.0.1',
      Object? port = 0,
      Object? dataPort}) {
    final kcp = transport == 'kcp';
    if ((kcp && security != null && security != ServiceEndpointSecurity.tls) ||
        (!kcp && dataPort != null)) {
      throw const ProjectGenerationException('UDP 数据端口仅用于 KCP，KCP 控制连接要求 TLS。');
    }
    if (!{'tcp', 'websocket', 'kcp', 'http'}.contains(transport) ||
        blueprint.architecture.roles
                .where((role) => role.id == roleId)
                .length !=
            1 ||
        blueprint.architecture.allObjects.where((o) => o.id == roleId).length !=
            1) {
      throw const ProjectGenerationException('请选择已存在的服务和明确的传输方式。');
    }
    final id = endpointId ?? 'endpoint.$roleId.$transport';
    if (!enabled &&
        blueprint.architecture.ports
            .any((port) => port.transportBindingRef == id)) {
      throw const ProjectGenerationException('此监听端点仍被设计端口引用，请先解除传输绑定。');
    }
    if (enabled && blueprint.architecture.ports.any((port) => port.id == id)) {
      throw const ProjectGenerationException('监听端点标识已被设计端口占用。');
    }
    final existing = blueprint.architecture.endpoints.where((e) => e.id == id);
    if (blueprint.architecture.allObjects.where((o) => o.id == id).length > 1) {
      throw const ProjectGenerationException('入口标识重复，无法确定要修改的对象；原输入保留。');
    }
    if (blueprint.architecture.allObjects.any((o) => o.id == id) &&
        existing.isEmpty) {
      throw const ProjectGenerationException('入口标识已被其他对象占用。');
    }
    if (endpointId != null &&
        (existing.isEmpty ||
            existing.single.attributes['ownerRef'] != roleId ||
            existing.single.attributes['transport'] != transport)) {
      throw const ProjectGenerationException('入口与当前服务或传输方式不匹配，请重新定位。');
    }
    final endpoint = existing.isEmpty
        ? BlueprintObject(
            id: id,
            kind: 'endpoint',
            name: '$transport 业务入口',
            scope: ScopeKind.role,
            scopeRef: roleId,
            refs: [roleId])
        : existing.single;
    final json = blueprint.toJson();
    (json['architecture'] as Map)['endpoints'] = [
      for (final item in blueprint.architecture.endpoints)
        if (item.id != id) item.toJson(),
      if (enabled)
        endpoint.copyWith(attributes: {
          ...endpoint.attributes,
          'ownerRef': roleId,
          'transport': transport,
          if (kcp) 'security': ServiceEndpointSecurity.tls.name
          else if (security != null) 'security': security.name,
          'bind': {
            'address': host,
            'port': port,
            'transport': transport,
            if (kcp) 'dataPort': dataPort ?? 0,
          },
        }).toJson(),
    ];
    return BlueprintDocument.fromJson(json);
  }

  /// 一个部署对象表达一个可独立启动的进程；不推导集群或区域。
  BlueprintDocument placeInProcess(BlueprintDocument blueprint,
      {required String roleId,
      required String processId,
      String processName = '服务进程'}) {
    if (processId.trim().isEmpty ||
        processName.trim().isEmpty ||
        blueprint.architecture.roles.where((r) => r.id == roleId).length != 1 ||
        blueprint.architecture.allObjects.where((o) => o.id == roleId).length !=
            1) {
      throw const ProjectGenerationException('请选择服务并填写进程名称。');
    }
    final deployments = blueprint.architecture.deployments;
    for (final deployment in deployments.where(isSimpleServiceProcess)) {
      final refs = deployment.attributes['roleRefs'];
      if (refs != null &&
          (refs is! List || refs.any((value) => value is! String))) {
        throw const ProjectGenerationException(
            '已有进程的服务列表格式无效，请先在部署详情中修正；原输入已保留。');
      }
    }
    final current = deployments.where((d) => d.id == processId);
    final ids = <String>{};
    if (deployments.any((d) => !ids.add(d.id)) ||
        blueprint.architecture.allObjects
                .where((o) => o.id == processId)
                .length >
            1) {
      throw const ProjectGenerationException('进程标识重复，无法确定放置对象；原输入保留。');
    }
    if (blueprint.architecture.allObjects.any((o) => o.id == processId) &&
        current.isEmpty) {
      throw const ProjectGenerationException('进程标识已被其他对象占用。');
    }
    if (current.isNotEmpty && !isSimpleServiceProcess(current.single)) {
      throw const ProjectGenerationException(
          '此对象包含详细部署放置，请在“部署与资源”查看，并为服务选择运行进程。');
    }
    final target = current.isEmpty
        ? BlueprintObject(
            id: processId,
            kind: 'deployment',
            name: processName,
            scope: ScopeKind.deployment)
        : current.single;
    final json = blueprint.toJson();
    (json['architecture'] as Map)['deployments'] = [
      for (final deployment in [
        ...deployments.where((d) => d.id != processId),
        target
      ])
        if (!isSimpleServiceProcess(deployment) ||
            (deployment.id != processId &&
                !deploymentReferencesRole(deployment, roleId)))
          deployment.toJson()
        else
          deployment.copyWith(
            refs: [
              ...deployment.refs.where((id) => id != roleId),
              if (deployment.id == processId) roleId,
            ],
            attributes: {
              ...deployment.attributes,
              'roleRefs': [
                ...((deployment.attributes['roleRefs'] as List?) ?? const [])
                    .where((id) => id != roleId),
                if (deployment.id == processId) roleId,
              ],
            },
          ).toJson(),
    ];
    // 详细部署和实例组继续由规划编辑入口维护，生成时仍会审查这些声明。
    return BlueprintDocument.fromJson(json);
  }

  /// 修改既有进程的节点标识。留空清除归属，服务、引用与进程标识沿用。
  BlueprintDocument setProcessNode(BlueprintDocument blueprint,
      {required String processId, required String? nodeId}) {
    final processes = blueprint.architecture.deployments;
    final matches = processes.where((process) => process.id == processId);
    if (matches.length != 1 ||
        !isSimpleServiceProcess(matches.single) ||
        blueprint.architecture.allObjects
                .where((o) => o.id == processId)
                .length !=
            1) {
      throw const ProjectGenerationException('请选择唯一的运行进程以设置部署节点。');
    }
    final value = nodeId?.trim() ?? '';
    final process = matches.single;
    final attributes = {...process.attributes};
    if (value.isEmpty) {
      if (!attributes.containsKey(serviceProcessNodeField)) return blueprint;
      attributes.remove(serviceProcessNodeField);
    } else {
      final normalized = parseServiceProcessNodeId(value);
      if (attributes[serviceProcessNodeField] == normalized) return blueprint;
      attributes[serviceProcessNodeField] = normalized;
    }
    final json = blueprint.toJson();
    (json['architecture'] as Map)['deployments'] = [
      for (final existing in processes)
        (existing.id == processId
                ? process.copyWith(attributes: attributes)
                : existing)
            .toJson(),
    ];
    return BlueprintDocument.fromJson(json);
  }

  /// 显式移除移动服务后留下的空进程。详细放置及任何外部引用都需先审查，
  /// 不能把移动服务当作删除配置、环境覆盖或自定义扩展的授权。
  BlueprintDocument removeEmptyProcess(BlueprintDocument blueprint,
      {required String processId}) {
    final matches = blueprint.architecture.deployments
        .where((object) => object.id == processId);
    if (matches.length != 1 ||
        blueprint.architecture.allObjects
                .where((object) => object.id == processId)
                .length !=
            1) {
      throw const ProjectGenerationException('请选择唯一存在的空进程；原输入保留。');
    }
    final process = matches.single;
    final roles = process.attributes['roleRefs'];
    if (!isSimpleServiceProcess(process) ||
        roles is! List ||
        roles.isNotEmpty ||
        process.refs.isNotEmpty) {
      throw const ProjectGenerationException(
          '该进程仍有服务、引用或详细放置，请先在架构详情审查；原输入保留。');
    }
    final json = blueprint.toJson();
    (json['architecture'] as Map)['deployments'] = [
      for (final deployment in blueprint.architecture.deployments)
        if (deployment.id != processId) deployment.toJson(),
    ];
    bool mentions(Object? value) =>
        value == processId ||
        (value is List && value.any(mentions)) ||
        (value is Map &&
            (value.keys.any(mentions) || value.values.any(mentions)));
    if (json.entries
        .any((entry) => entry.key != 'editorView' && mentions(entry.value))) {
      throw const ProjectGenerationException('其他配置或架构对象仍引用这个进程，请先修正引用；原输入保留。');
    }
    return BlueprintDocument.fromJson(json);
  }

  BlueprintDocument save(BlueprintDocument blueprint, ServiceDesign service) =>
      _saveRole(blueprint, service.toRole());

  BlueprintDocument _saveRole(
      BlueprintDocument blueprint, BlueprintObject candidate) {
    if (candidate.id.trim().isEmpty || candidate.name.trim().isEmpty) {
      throw const ProjectGenerationException('服务需要稳定标识和显示名称。');
    }
    if (blueprint.architecture.roles
            .where((role) => role.id == candidate.id)
            .length >
        1) {
      throw const ProjectGenerationException('服务标识重复，不能确定要修改的对象；请先修正，原输入保留。');
    }
    if (blueprint.architecture.allObjects.any((object) =>
        object.id == candidate.id &&
        !blueprint.architecture.roles.any((role) => identical(role, object)))) {
      throw const ProjectGenerationException('服务标识已被其他架构对象使用。');
    }
    final json = blueprint.toJson();
    final architecture = Map<String, dynamic>.from(json['architecture'] as Map);
    final roles = blueprint.architecture.roles.toList();
    final index = roles.indexWhere((role) => role.id == candidate.id);
    if (index < 0) {
      roles.add(candidate);
    } else {
      roles[index] = candidate;
    }
    architecture['roles'] = roles.map((r) => r.toJson()).toList();
    json['architecture'] = architecture;
    return BlueprintDocument.fromJson(json);
  }

  BlueprintDocument configureLocalCache(BlueprintDocument blueprint,
          {required String roleId, required bool enabled}) =>
      _configureModule(
          blueprint, roleId, ServiceDesign.localCacheAttribute, enabled);

  BlueprintDocument configureNacosDiscovery(BlueprintDocument blueprint,
          {required String roleId, required bool enabled}) =>
      _configureModule(
          blueprint, roleId, ServiceDesign.discoveryAttribute, enabled);

  BlueprintDocument configureOtlpTrace(BlueprintDocument blueprint,
          {required String roleId, required bool enabled}) =>
      _configureModule(
          blueprint, roleId, ServiceDesign.otlpTraceAttribute, enabled);

  /// 编辑已知用途的外部键；空值恢复稳定服务键，同一用途由该服务共享。
  BlueprintDocument setMaterialAlias(BlueprintDocument blueprint,
      {required String roleId, required String field, required String? alias}) {
    if (!ServiceMaterialReference.supportsField(field)) {
      throw const ProjectGenerationException('无法识别此部署材料用途。');
    }
    if (alias != null && !ServiceMaterialReference.validAlias(alias)) {
      throw const ProjectGenerationException(
          '部署材料别名需要 1–32 位小写字母、数字或横线，首位是字母。');
    }
    final roles = blueprint.architecture.roles.where((r) => r.id == roleId);
    if (roles.length != 1 || ServiceDesign.read(roles.single) == null) {
      throw const ProjectGenerationException('请选择唯一且已声明职责的服务。');
    }
    final role = roles.single;
    final attributes = {...role.attributes};
    const key = ServiceMaterialReference.attribute;
    final original = attributes[key];
    final aliases = original is Map
        ? Map<String, dynamic>.from(original)
        : <String, dynamic>{};
    if (alias == null) {
      aliases.remove(field);
    } else {
      aliases[field] = alias;
    }
    if (aliases.isEmpty) {
      attributes.remove(key);
    } else {
      attributes[key] = aliases;
    }
    return _saveRole(blueprint, role.copyWith(attributes: attributes));
  }

  BlueprintDocument _configureModule(BlueprintDocument blueprint, String roleId,
      String attribute, bool enabled) {
    final roles = blueprint.architecture.roles.where((r) => r.id == roleId);
    if (roles.length != 1) {
      throw const ProjectGenerationException('请选择唯一且已声明职责的服务。');
    }
    final role = roles.single;
    final attributes = {...role.attributes};
    if (enabled) {
      attributes[attribute] = true;
    } else {
      attributes.remove(attribute);
    }
    final candidate = role.copyWith(attributes: attributes);
    if (enabled && ServiceDesign.read(candidate) == null) {
      throw const ProjectGenerationException('请先声明服务的运行位置与职责。');
    }
    return _saveRole(blueprint, candidate);
  }

  /// 首次添加可运行职责时推导一个状态域和本进程内存 provider。
  /// 不替换已有数据域/来源/部署，不删除上游改变后仍有价值的输入。
  BlueprintDocument addDefaultDataDomain(
      BlueprintDocument blueprint, String roleId) {
    final roles = blueprint.architecture.roles.where((r) => r.id == roleId);
    if (roles.length != 1) {
      throw const ProjectGenerationException('请先创建负责数据的服务。');
    }
    final service = ServiceDesign.read(roles.single);
    if (service == null ||
        !service.features.contains(OnlineCapability.userData)) {
      throw const ProjectGenerationException('请先为该服务选择用户数据职责。');
    }
    final existing = blueprint.architecture.dataDomains.where((domain) =>
        domain.attributes['ownerRef'] == roleId &&
        domain.attributes['serviceFeature'] == 'userData');
    if (existing.isNotEmpty) return blueprint;
    final domainId = 'data.$roleId.userData';
    final componentId = 'store.$roleId.userData';
    if (blueprint.architecture.allObjects
        .any((o) => o.id == domainId || o.id == componentId)) {
      throw const ProjectGenerationException('推导的数据标识已被占用，请先审查现有对象。');
    }
    final rawOwners = service.role.attributes['stateOwnerFor'];
    if (rawOwners != null &&
        rawOwners is! String &&
        (rawOwners is! List || rawOwners.any((value) => value is! String))) {
      throw const ProjectGenerationException('已有状态归属格式无效，请先修正；不会清除原输入。');
    }
    final owners = rawOwners is List
        ? rawOwners.cast<String>()
        : rawOwners is String
            ? [rawOwners]
            : <String>[];
    var next = save(
        blueprint,
        ServiceDesign(
            role: service.role.copyWith(attributes: {
              ...service.role.attributes,
              'stateOwnerFor': [...owners, domainId],
            }),
            location: service.location,
            features: service.features));
    final json = next.toJson();
    final architecture = Map<String, dynamic>.from(json['architecture'] as Map);
    architecture['dataDomains'] = [
      ...next.architecture.dataDomains.map((d) => d.toJson()),
      BlueprintObject(
          id: domainId,
          kind: 'dataDomain',
          name: '${service.name}的用户数据',
          scope: ScopeKind.role,
          scopeRef: roleId,
          refs: [
            roleId,
            componentId
          ],
          attributes: {
            'ownerRef': roleId,
            'regionScope': 'process',
            'serviceFeature': 'userData',
            'store': '内存',
            'provider': 'bounded-memory',
            'implementationRef': 'zero-data-json',
            'generationMode': 'runtime',
            'componentRef': componentId,
          }).toJson(),
    ];
    architecture['components'] = [
      ...next.architecture.components.map((c) => c.toJson()),
      BlueprintObject(
          id: componentId,
          kind: 'component',
          name: '${service.name}的进程内存',
          scope: ScopeKind.role,
          scopeRef: roleId,
          refs: [
            roleId
          ],
          attributes: {
            'runtime': 'inProcess',
            'health': 'constructed',
            'provider': 'bounded-memory',
            'ownerRef': roleId
          }).toJson(),
    ];
    json['architecture'] = architecture;
    return BlueprintDocument.fromJson(json);
  }
}
