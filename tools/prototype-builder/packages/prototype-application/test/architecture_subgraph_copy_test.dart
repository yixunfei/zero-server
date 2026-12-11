import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

const _copy = ArchitectureSubgraphCopy();
const _codec = BlueprintCodec();
const _roles = {'role.service1', 'role.service2'};

const _lookup = BlueprintObject(
  id: 'protocol.lookup',
  kind: 'protocol',
  name: '查询',
  scope: ScopeKind.project,
  attributes: {
    'kind': 'operationContract',
    'version': 1,
    'operation': 'lookup',
    'semantics': 'readOnly',
    'request': [],
    'response': [],
    'errors': [],
  },
);

BlueprintDocument _fixture() {
  const services = ServiceDesignEditing();
  var base = const BlueprintDocument(
    schemaVersion: ModuleInstanceSpec.schemaVersion,
    project: ProjectSpec(id: 'copy-subgraph', name: '子图复制'),
  );
  for (var i = 0; i < 3; i++) {
    base = services.add(base, ServiceRuntimeLocation.local);
  }
  const modules = ModuleEditing();
  const ports = ArchitecturePortEditing();
  base = modules.apply(
    base,
    const AddPlanningModule('module.input',
        ownerRef: 'role.service1', name: '调用'),
    base: base,
  );
  base = ports.apply(
    base,
    SaveOperationContract(_lookup),
    base: base,
  );
  for (final port in const [
    ArchitecturePort(
      id: 'port.request',
      name: '发起',
      ownerRef: 'module.input',
      direction: PortDirection.consume,
      contractRef: 'protocol.lookup',
    ),
    ArchitecturePort(
      id: 'port.reply',
      name: '提供',
      ownerRef: 'role.service2',
      direction: PortDirection.provide,
      contractRef: 'protocol.lookup',
    ),
    ArchitecturePort(
      id: 'port.outside',
      name: '其他提供方',
      ownerRef: 'role.service3',
      direction: PortDirection.provide,
    ),
  ]) {
    base = ports.apply(base, AddArchitecturePort(port), base: base);
  }
  for (final (id, target) in [
    ('link.inside', 'port.reply'),
    ('link.outside', 'port.outside')
  ]) {
    base = ports.apply(
        base,
        SaveArchitecturePortLink(
          id,
          name: '查询',
          sourcePortRef: 'port.request',
          targetPortRef: target,
          interaction: PortInteraction.requestResponse,
        ),
        base: base);
  }
  return base;
}

BlueprintDocument _localRequestFixture() {
  const services = ServiceDesignEditing();
  const modules = ModuleEditing();
  const ports = ArchitecturePortEditing();
  var base = _emptyLocalBlueprint();
  base = ports.apply(base, SaveOperationContract(_lookup), base: base);
  for (final (role, module) in const [
    ('role.service1', 'module.client'),
    ('role.service2', 'module.handler'),
  ]) {
    base = services.add(base, ServiceRuntimeLocation.local);
    base = modules.apply(
      base,
      AddRequestPortModule(module, ownerRef: role, name: module),
      base: base,
    );
  }
  for (final (id, module, direction) in const [
    ('port.request', 'module.client', PortDirection.consume),
    ('port.async', 'module.handler', PortDirection.provide),
    ('port.sync', 'module.handler', PortDirection.provide),
  ]) {
    base = ports.apply(
      base,
      AddArchitecturePort(ArchitecturePort(
        id: id,
        name: id,
        ownerRef: module,
        direction: direction,
        contractRef: 'protocol.lookup',
      )),
      base: base,
    );
  }
  for (final (id, target, mode, deadline) in const [
    ('link.async', 'port.async', PortRequestExecution.asynchronous, 650),
    ('link.sync', 'port.sync', PortRequestExecution.synchronous, 700),
  ]) {
    base = ports.apply(
      base,
      SaveArchitecturePortLink(
        id,
        name: id,
        sourcePortRef: 'port.request',
        targetPortRef: target,
        interaction: PortInteraction.requestResponse,
      ),
      base: base,
    );
    base = ports.apply(
      base,
      ConfigurePortRequest(id, PortRequestBinding(deadline, execution: mode)),
      base: base,
    );
  }
  return base;
}

BlueprintDocument _emptyLocalBlueprint() => BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: const ProjectSpec(id: 'request-copy', name: '同进程请求复制'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson(),
      },
    );

const _messageContract = BlueprintObject(
  id: 'protocol.measure',
  kind: 'protocol',
  name: '计量',
  scope: ScopeKind.project,
  attributes: {
    'kind': MessagePayloadContract.kind,
    'version': 2,
    'message': 'measure',
    'payload': [
      {'name': 'units', 'type': 'integer'},
    ],
  },
);
const _maxInflight = 'runtime.localCall.maxInflight';

ConfigValue _messageBudget(int value,
        {String? role, bool allowOverride = true}) =>
    ConfigValue(
      path: _maxInflight,
      type: 'int',
      unit: 'request',
      value: value,
      source: role == null ? 'project-policy' : 'receiver-policy',
      scope: role == null ? ScopeKind.project : ScopeKind.role,
      scopeRef: role,
      allowOverride: allowOverride,
    );

BlueprintDocument _localMessageFixture() {
  const services = ServiceDesignEditing();
  const modules = ModuleEditing();
  const ports = ArchitecturePortEditing();
  var draft = _emptyLocalBlueprint();
  for (final (role, module) in const [
    ('role.service1', 'module.sender'),
    ('role.service2', 'module.receiver'),
  ]) {
    draft = services.add(draft, ServiceRuntimeLocation.local);
    draft = modules.apply(
      draft,
      AddPlanningModule(module, ownerRef: role, name: module),
      base: draft,
    );
    draft = modules.apply(draft, BindMessagePortModule(module), base: draft);
  }
  for (final edit in [
    SaveMessagePayloadContract(_messageContract),
    AddArchitecturePort(const ArchitecturePort(
      id: 'port.out',
      name: '发出',
      ownerRef: 'module.sender',
      direction: PortDirection.consume,
      contractRef: 'protocol.measure',
    )),
    AddArchitecturePort(const ArchitecturePort(
      id: 'port.in',
      name: '接收',
      ownerRef: 'module.receiver',
      direction: PortDirection.provide,
      contractRef: 'protocol.measure',
    )),
    const SaveArchitecturePortLink(
      'link.measure',
      name: '计量',
      sourcePortRef: 'port.out',
      targetPortRef: 'port.in',
      interaction: PortInteraction.oneWay,
    ),
    ConfigurePortMessage('link.measure', PortMessageBinding(400)),
  ]) {
    draft = ports.apply(draft, edit, base: draft);
  }
  return BlueprintDocument.fromJson({
    ...draft.toJson(),
    'configuration': [
      _messageBudget(4).toJson(),
      _messageBudget(1, role: 'role.service2', allowOverride: false).toJson(),
    ],
  });
}

BlueprintDocument _messageDestination({
  int projectLimit = 4,
  bool allowOverride = true,
  BlueprintObject protocol = _messageContract,
}) {
  final json = _emptyLocalBlueprint().toJson();
  (json['project'] as Map<String, dynamic>)['id'] = 'message-destination';
  (json['architecture'] as Map<String, dynamic>)['protocols'] = [
    protocol.toJson()
  ];
  json['configuration'] = [
    _messageBudget(projectLimit, allowOverride: allowOverride).toJson(),
  ];
  return BlueprintDocument.fromJson(json);
}

BlueprintDocument _bindCache(
  BlueprintDocument base, {
  String consumer = 'role.service1',
  PortResourceBinding binding = PortResourceBinding.localCache,
}) {
  const ports = ArchitecturePortEditing();
  for (final port in [
    ArchitecturePort(
      id: 'port.borrow',
      name: '借用',
      ownerRef: consumer,
      direction: PortDirection.consume,
    ),
    const ArchitecturePort(
      id: 'port.cache',
      name: '缓存',
      ownerRef: 'cache.original',
      direction: PortDirection.provide,
    ),
  ]) {
    base = ports.apply(base, AddArchitecturePort(port), base: base);
  }
  base = ports.apply(
    base,
    const SaveArchitecturePortLink(
      'link.cache',
      name: '借用本地缓存',
      sourcePortRef: 'port.borrow',
      targetPortRef: 'port.cache',
      interaction: PortInteraction.resourceAccess,
    ),
    base: base,
  );
  return ports.apply(
    base,
    ConfigurePortResource('link.cache', binding),
    base: base,
  );
}

void main() {
  test('发布端口随子图一次映射，保留已选订阅并拒绝重复订阅', () {
    const ports = ArchitecturePortEditing();
    var source = const ServiceDesignEditing()
        .add(_localMessageFixture(), ServiceRuntimeLocation.local);
    for (final edit in [
      AddArchitecturePort(const ArchitecturePort(
        id: 'port.extra',
        name: '第二接收端',
        ownerRef: 'role.service3',
        direction: PortDirection.provide,
        contractRef: 'protocol.measure',
      )),
      const SaveArchitecturePortLink(
        'link.measure',
        name: '第一个订阅',
        sourcePortRef: 'port.out',
        targetPortRef: 'port.in',
        interaction: PortInteraction.publishSubscribe,
        replace: true,
      ),
      const SaveArchitecturePortLink(
        'link.extra',
        name: '第二个订阅',
        sourcePortRef: 'port.out',
        targetPortRef: 'port.extra',
        interaction: PortInteraction.publishSubscribe,
      ),
      ConfigurePortMessage('link.extra', PortMessageBinding(750)),
    ]) {
      source = ports.apply(source, edit, base: source);
    }
    final selection = {..._roles, 'role.service3'};
    final full = _copy.preview(source, selection);
    expect(full.blockers, isEmpty);
    expect(full.messageRoutes.map((route) => route.link.sourcePortRef).toSet(),
        {full.idMapping['port.out']});
    expect(full.messageRoutes.map((route) => route.link.targetPortRef).toSet(),
        {full.idMapping['port.in'], full.idMapping['port.extra']});
    expect(full.messageRoutes.map((route) => route.deadlineMillis),
        unorderedEquals([400, 750]));
    expect(full.messageRoutes.every((route) => route.subscription), isTrue);
    final plan = ServiceAssemblyPlan.resolve(full.accept(source));
    expect(plan.diagnostics.where((issue) => issue.blocking), isEmpty);
    expect(plan.messages, hasLength(4));
    expect(
        plan.configurations[full.idMapping['role.service2']]![_maxInflight], 1);
    expect(
        plan.configurations[full.idMapping['role.service3']]![_maxInflight], 4);

    final partial = _copy.preview(source, _roles);
    expect(partial.disconnectedLinks, ['link.extra']);
    expect(partial.messageRoutes.single.target.id,
        partial.idMapping['role.service2']);
    expect(ServiceAssemblyPlan.resolve(partial.accept(source)).valid, isTrue);

    var duplicate = ports.apply(
        source,
        const SaveArchitecturePortLink(
          'link.duplicate',
          name: '重复订阅',
          sourcePortRef: 'port.out',
          targetPortRef: 'port.in',
          interaction: PortInteraction.publishSubscribe,
        ),
        base: source);
    duplicate = ports.apply(duplicate,
        ConfigurePortMessage('link.duplicate', PortMessageBinding(400)),
        base: duplicate);
    final refused = _copy.preview(duplicate, selection);
    expect(refused.canApply, isFalse);
    expect(refused.blockers.join(' '), contains('只能启用一条订阅关系'));
  });

  test('本地消息复制保持原图、副本投递端口和锁定的职责预算', () {
    final source = _localMessageFixture();
    final bytes = _codec.encode(source);
    final preview = _copy.preview(source, _roles);
    expect(preview.blockers, isEmpty);
    expect(preview.retainedContracts, [_messageContract.id]);
    final ids = preview.idMapping;
    final copy = preview.messageRoutes.single;
    expect(copy.id, ids['link.measure']);
    expect(copy.source.id, ids['role.service1']);
    expect(copy.target.id, ids['role.service2']);
    expect(copy.sourceModuleRef, ids['module.sender']);
    expect(copy.targetModuleRef, ids['module.receiver']);
    expect(copy.link.sourcePortRef, ids['port.out']);
    expect(copy.link.targetPortRef, ids['port.in']);
    expect(copy.contract.wireMessage, 'protocol.measure:2:measure');
    expect(copy.link.messageBinding!.toJson(), {
      'transport': 'inProcess',
      'execution': 'async',
      'delivery': 'at-most-once',
      'deadlineMillis': 400,
    });
    final result = preview.accept(source);
    final assembled =
        ServiceAssemblyPlan.resolve(_codec.decode(_codec.encode(result)));
    expect(assembled.diagnostics.where((issue) => issue.blocking), isEmpty);
    expect(assembled.messages.map((route) => route.id),
        unorderedEquals(['link.measure', copy.id]));
    expect(result.configuration.first.toJson(),
        source.configuration.first.toJson());
    expect(result.configuration.last.toJson(),
        {...source.configuration.last.toJson(), 'scopeRef': copy.target.id});
    expect(assembled.configurations['role.service2']![_maxInflight], 1);
    expect(assembled.configurations[copy.target.id]![_maxInflight], 1);
    final budget = preview.messageConfiguration[copy.target.id]![_maxInflight]!;
    expect(budget.value, 1);
    expect(budget.source, 'role:${copy.target.id}:receiver-policy');
    expect(budget.sourceChain, [
      'catalog.default',
      'project:request-copy:project-policy',
      budget.source,
    ]);
    expect(budget.allowsOverride, isFalse);
    expect(
        preview.messageConfiguration[copy.source.id]![_maxInflight]!.value, 4);
    expect(_codec.encode(source), bytes);
  });

  test('消息导入重用兼容契约与预算，冲突和旧确认拒绝写入', () {
    final source = _localMessageFixture();
    final destination = _messageDestination();
    final imported = _copy.preview(source, _roles, into: destination);
    expect(imported.blockers, isEmpty);
    expect(imported.retainedContracts, [_messageContract.id]);
    expect(imported.importedContracts, isEmpty);
    final added = imported.accept(destination, source: source);
    expect(ServiceAssemblyPlan.resolve(added).valid, isTrue);
    final sender = imported.messageRoutes.single.source.id;
    expect(imported.messageConfiguration[sender]![_maxInflight]!.source,
        'project:message-destination:project-policy');
    expect(() => imported.accept(destination, source: added),
        throwsFormatException);
    expect(() => imported.accept(added, source: source), throwsFormatException);

    final wrongBudget = _copy.preview(source, _roles,
        into: _messageDestination(projectLimit: 6));
    expect(wrongBudget.canApply, isFalse);
    expect(wrongBudget.blockers.join(' '), contains('无法保持有效预算'));
    final locked = _copy.preview(source, _roles,
        into: _messageDestination(allowOverride: false));
    expect(locked.canApply, isFalse);
    expect(locked.blockers.join(' '), contains('项目值禁止覆盖'));
    final conflicting = _copy.preview(source, _roles,
        into: _messageDestination(
            protocol: _messageContract.copyWith(
          attributes: {..._messageContract.attributes, 'version': 3},
        )));
    expect(conflicting.canApply, isFalse);
    expect(conflicting.blockers.join(' '), contains('协议定义与源蓝图不一致'));
  });

  test('单侧消息子图保留未绑定端口和显式预算，未知参数仍阻断', () {
    final source = _localMessageFixture();
    final preview = _copy.preview(source, {'role.service2'});
    expect(preview.blockers, isEmpty);
    expect(preview.disconnectedLinks, ['link.measure']);
    expect(preview.messageRoutes, isEmpty);
    final pending = preview.unboundMessageConfiguration.single;
    expect(pending.scopeRef, preview.idMapping['role.service2']);
    expect(pending.value, 1);
    expect(pending.allowOverride, isFalse);
    final draft = preview.accept(source);
    expect(draft.configuration.last.toJson(), pending.toJson());
    final port = preview.idMapping['port.in'];
    expect(
      ServiceAssemblyPlan.resolve(draft).diagnostics,
      contains(predicate<Diagnostic>((issue) =>
          issue.blocking &&
          issue.code == 'ARCH-PORT-UNBOUND' &&
          issue.relatedIds.contains(port))),
    );
    final unknown = BlueprintDocument.fromJson({
      ...source.toJson(),
      'configuration': [
        ...source.configuration.map((value) => value.toJson()),
        {
          ..._messageBudget(1, role: 'role.service2').toJson(),
          'path': 'runtime.localCall.unknown'
        },
      ],
    });
    final refused = _copy.preview(unknown, _roles);
    expect(refused.canApply, isFalse);
    expect(refused.blockers.join(' '), contains('runtime.localCall.unknown'));
  });

  test('复制本地请求模块、两种关系和端口归属并复用同一操作契约', () {
    final source = _localRequestFixture();
    final original = _codec.encode(source);
    final preview = _copy.preview(source, _roles);
    expect(preview.blockers, isEmpty);
    final mapping = preview.idMapping;
    expect(preview.retainedContracts, [_lookup.id]);
    expect(preview.requestCalls, hasLength(2));
    final assembled = ServiceAssemblyPlan.resolve(preview.accept(source));
    expect(assembled.diagnostics.where((item) => item.blocking), isEmpty);
    expect(assembled.calls, hasLength(4));
    final resolved = {for (final call in assembled.calls) call.id: call};
    for (final call in preview.requestCalls) {
      expect(call.source, mapping['role.service1']);
      expect(call.target, mapping['role.service2']);
      expect(call.sourceModuleRef, mapping['module.client']);
      expect(call.targetModuleRef, mapping['module.handler']);
      expect(call.portLink!.sourcePortRef, mapping['port.request']);
      expect(call.operationContract?.id, _lookup.id);
      final old = call.id == mapping['link.async'] ? 'link.async' : 'link.sync';
      expect(call.portLink!.targetPortRef,
          mapping[resolved[old]!.portLink!.targetPortRef]);
      expect(call.portLink!.requestBinding!.toJson(),
          resolved[old]!.portLink!.requestBinding!.toJson());
    }
    expect(_codec.encode(source), original);
  });

  test('单侧复制会断开原运行关系并保留可重新接线的设计端口', () {
    final source = _localRequestFixture();
    final preview = _copy.preview(source, {'role.service1'});
    expect(preview.blockers, isEmpty);
    expect(preview.disconnectedLinks, ['link.async', 'link.sync']);
    expect(preview.requestCalls, isEmpty);
    final draft = preview.accept(source);
    final port = preview.idMapping['port.request']!;
    final module = draft.architecture.moduleInstances.singleWhere(
        (module) => module.id == preview.idMapping['module.client']);
    expect(module.isRequestPortModule, isTrue);
    expect(module.portRefs, [port]);
    expect(
        ServiceAssemblyPlan.resolve(draft).diagnostics,
        contains(predicate<Diagnostic>((item) =>
            item.blocking &&
            item.code == 'ARCH-PORT-UNBOUND' &&
            item.relatedIds.contains(port))));
  });

  test('跨蓝图导入复用共享装配，预算改变或内部请求不可运行时拒绝', () {
    final source = _localRequestFixture();
    final destination = _emptyLocalBlueprint();
    final imported = _copy.preview(source, _roles, into: destination);
    expect(imported.blockers, isEmpty);
    expect(imported.importedContracts, [_lookup.id]);
    final merged = imported.accept(destination, source: source);
    expect(ServiceAssemblyPlan.resolve(merged).calls, hasLength(2));

    final updatedDefaults = BlueprintDocument.fromJson({
      ...destination.toJson(),
      'configuration': [
        const ConfigValue(
          path: 'runtime.localCall.maxInflight',
          type: 'int',
          value: 8,
          unit: 'request',
          source: 'destination-policy',
          scope: ScopeKind.project,
        ).toJson(),
      ],
    });
    final mismatch = _copy.preview(source, _roles, into: updatedDefaults);
    expect(mismatch.canApply, isFalse);
    expect(mismatch.blockers.join(' '), contains('有效同进程调用预算'));

    final json = source.toJson();
    (json['architecture'] as Map<String, dynamic>)['links'] = [
      for (final link in source.architecture.links)
        (link.id == 'link.async'
                ? link.copyWith(attributes: {
                    ...link.attributes,
                    PortRequestBinding.field:
                        PortRequestBinding.kafka(650).toJson(),
                  })
                : link)
            .toJson(),
    ];
    final unsupported = _copy.preview(BlueprintDocument.fromJson(json), _roles);
    expect(unsupported.canApply, isFalse);
    expect(unsupported.blockers.join(' '), contains('link.async 含运行绑定'));
  });

  test('形状有效但装配不接受的请求不会随副本生成', () {
    final source = _localRequestFixture();
    final writable = const ArchitecturePortEditing().apply(
      source,
      SaveOperationContract(
          _lookup.copyWith(attributes: {
            ..._lookup.attributes,
            'version': 2,
            'semantics': 'idempotentWrite',
          }),
          replace: true),
      base: source,
    );
    final preview = _copy.preview(writable, _roles);
    expect(validateArchitecturePorts(writable), isEmpty);
    expect(preview.canApply, isFalse);
    expect(preview.requestCalls, isEmpty);
    expect(preview.blockers.join(' '), contains('写入仍需单独装配'));
  });

  test('跨蓝图已有同名关系的诊断保留在目标草稿', () {
    final source = _localRequestFixture();
    final json = _emptyLocalBlueprint().toJson();
    (json['architecture'] as Map<String, dynamic>)['links'] = [
      ArchitecturePortLink.create(
        id: 'link.async',
        name: '待修复关系',
        sourcePortRef: 'port.missingSource',
        targetPortRef: 'port.missingTarget',
        interaction: PortInteraction.requestResponse,
      ).toJson(),
    ];
    final destination = BlueprintDocument.fromJson(json);
    final preview = _copy.preview(source, _roles, into: destination);
    expect(preview.blockers, isEmpty);
    expect(preview.requestCalls, hasLength(2));
    final copied = preview.accept(destination, source: source);
    expect(
      validateArchitecturePorts(copied).map((issue) => issue.path),
      validateArchitecturePorts(destination).map((issue) => issue.path),
    );
  });

  test('跨蓝图复制保留目标草稿，带入所需协议并重新分配整组选区 ID', () {
    final source = _fixture();
    final destination = const ServiceDesignEditing().add(
      const BlueprintDocument(
        schemaVersion: ModuleInstanceSpec.schemaVersion,
        project: ProjectSpec(id: 'copy-destination', name: '目标草稿'),
        editorView: {'selected': 'role.service1'},
      ),
      ServiceRuntimeLocation.local,
    );
    final sourceBytes = _codec.encode(source);
    final destinationBytes = _codec.encode(destination);
    final preview = _copy.preview(source, _roles, into: destination);
    expect(preview.blockers, isEmpty);
    expect(preview.importedContracts, ['protocol.lookup']);
    expect(preview.retainedContracts, isEmpty);
    expect(preview.disconnectedLinks, ['link.outside']);
    expect(
        preview.idMapping.values
            .toSet()
            .intersection(preview.idMapping.keys.toSet()),
        isEmpty);
    expect(() => preview.accept(destination), throwsFormatException);
    expect(() => preview.accept(source, source: source), throwsFormatException);
    expect(
      () => preview.accept(destination, source: _codec.decode(sourceBytes)),
      throwsFormatException,
    );
    final imported = preview.accept(destination, source: source);
    expect(imported.project.id, 'copy-destination');
    expect(imported.editorView, destination.editorView);
    expect(imported.architecture.roles.first.toJson(),
        destination.architecture.roles.single.toJson());
    expect(imported.architecture.links, hasLength(1));
    final protocol = imported.architecture.protocols.single;
    expect(
        OperationContract.read(protocol).wireOperation,
        OperationContract.read(source.architecture.protocols.single)
            .wireOperation);
    expect(
        imported.architecture.ports
            .every((port) => port.contractRef == protocol.id),
        isTrue);
    expect(_codec.encode(source), sourceBytes);
    expect(_codec.encode(destination), destinationBytes);
    final again = _copy.preview(source, _roles, into: imported);
    expect(again.blockers, isEmpty);
    expect(again.retainedContracts, [protocol.id]);
    expect(again.importedContracts, isEmpty);
    expect(
        again.accept(imported, source: source).architecture.protocols.single.id,
        protocol.id);
  });

  test('跨蓝图复制拒绝冲突协议或会接管目标悬空引用的协议', () {
    final source = _fixture();
    var destination = const BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: ProjectSpec(id: 'conflicting-destination', name: '目标'),
    );
    final protocol = source.architecture.protocols.single;
    final different =
        protocol.copyWith(attributes: {...protocol.attributes, 'version': 2});
    destination = const ArchitecturePortEditing().apply(
      destination,
      SaveOperationContract(different),
      base: destination,
    );
    final conflict = _copy.preview(source, _roles, into: destination);
    expect(conflict.canApply, isFalse);
    expect(conflict.blockers.single, contains('protocol.lookup'));
    expect(conflict.retainedContracts, isEmpty);
    final json = destination.toJson();
    final architecture = json['architecture'] as Map<String, Object?>;
    architecture['protocols'] = [];
    architecture['ports'] = [
      const ArchitecturePort(
        id: 'port.unresolved',
        name: '未解析端口',
        ownerRef: 'role.missing',
        direction: PortDirection.provide,
        contractRef: 'protocol.lookup',
      ).toJson(),
    ];
    final unresolved = BlueprintDocument.fromJson(json);
    final blocked = _copy.preview(source, _roles, into: unresolved);
    expect(blocked.canApply, isFalse);
    expect(blocked.blockers.single, contains('protocol.lookup'));
    expect(blocked.importedContracts, isEmpty);
  });

  test('跨蓝图复制使用目标配置，拒绝本地缓存有效值偏移', () {
    const id = 'cache.original';
    const selected = {'role.service1'};
    const path = 'runtime.cache.local.maxEntries';
    final base = _fixture();
    final source = _bindCache(const ModuleEditing().apply(
      base,
      const AddCacheModule(id, ownerRef: 'role.service1', name: '缓存'),
      base: base,
    ));
    final destination = BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: const ProjectSpec(id: 'cache-destination', name: '目标'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson(),
      },
    );
    final preview = _copy.preview(source, selected, into: destination);
    expect(preview.blockers, isEmpty);
    final imported = preview.accept(destination, source: source);
    expect(ServiceAssemblyPlan.resolve(imported).localCacheAccesses.single.id,
        preview.idMapping['link.cache']);
    final different = BlueprintDocument.fromJson({
      ...destination.toJson(),
      'configuration': [
        const ConfigValue(
          path: path,
          type: 'int',
          value: 3,
          unit: '条',
          source: 'target-policy',
          scope: ScopeKind.project,
        ).toJson(),
      ],
    });
    final conflict = _copy.preview(source, selected, into: different);
    expect(conflict.canApply, isFalse);
    expect(conflict.blockers.join(' '), contains('有效缓存参数'));
  });

  test('缓存副本保留显式值和继承，启动键及后续编辑彼此独立', () {
    const path = 'runtime.cache.local.maxEntries';
    const id = 'cache.original';
    const modules = ModuleEditing();
    var base = const ServiceDesignEditing().add(
      BlueprintDocument(
        schemaVersion: ModuleInstanceSpec.schemaVersion,
        project: const ProjectSpec(id: 'cache-copy', name: '缓存副本'),
        extensions: {
          RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson(),
        },
      ),
      ServiceRuntimeLocation.local,
    );
    base = modules.apply(
      base,
      const AddCacheModule(id, ownerRef: 'role.service1', name: '缓存'),
      base: base,
    );
    base = modules.apply(base, ConfigureModule(id, {path: 2}), base: base);
    base = _bindCache(base);
    final preview = _copy.preview(base, {'role.service1'});
    expect(preview.blockers, isEmpty);
    final newId = preview.idMapping[id]!;
    final copyAccess = preview.cacheAccesses.single;
    expect(copyAccess.id, preview.idMapping['link.cache']);
    expect(copyAccess.link.sourcePortRef, preview.idMapping['port.borrow']);
    expect(copyAccess.link.targetPortRef, preview.idMapping['port.cache']);
    expect(copyAccess.module.spec.id, newId);
    expect(copyAccess.owner, preview.idMapping['role.service1']);
    final effective = preview.cacheConfiguration[newId]!;
    expect(effective[path]!.value, 2);
    expect(effective[path]!.sourceChain.last, 'module:$newId');
    expect(
      effective['runtime.cache.local.ttlMillis']!.sourceChain.last,
      isNot(startsWith('module:')),
    );
    final candidate = preview.accept(base);
    final edited = modules.apply(
      candidate,
      ConfigureModule(newId, {path: 4}),
      base: candidate,
    );
    final plan = ServiceAssemblyPlan.resolve(edited);
    final accesses = {
      for (final access in plan.localCacheAccesses) access.id: access,
    };
    expect(accesses, hasLength(2));
    expect(accesses['link.cache']!.module.spec.id, id);
    expect(accesses[copyAccess.id]!.module.spec.id, newId);
    final caches = {
      for (final cache in plan.localCacheModules) cache.spec.id: cache,
    };
    expect(caches[id]!.configuration[path]!.value, 2);
    expect(caches[newId]!.configuration[path]!.value, 4);
    expect(caches[newId]!.spec.configuration.keys, [path]);
    expect(
      caches[id]!.propertyKey(path),
      isNot(caches[newId]!.propertyKey(path)),
    );
    expect(caches[id]!.spec.ownerRef, isNot(caches[newId]!.spec.ownerRef));
  });

  test('缓存借用复制拒绝跨职责借用和其他资源类型', () {
    var base = _fixture();
    base = const ModuleEditing().apply(
      base,
      const AddCacheModule(
        'cache.original',
        ownerRef: 'role.service1',
        name: '缓存',
      ),
      base: base,
    );
    final crossOwner = _bindCache(base, consumer: 'role.service2');
    final invalid = _copy.preview(crossOwner, _roles);
    expect(invalid.canApply, isFalse);
    expect(invalid.blockers.join(' '), contains('职责自身的消费端口'));
    final detached = _copy.preview(crossOwner, {'role.service1'});
    expect(detached.canApply, isTrue);
    expect(detached.disconnectedLinks, contains('link.cache'));
    expect(detached.cacheAccesses, isEmpty);
    final unsupported = _copy.preview(
      _bindCache(base, binding: PortResourceBinding.redisCacheBackend),
      _roles,
    );
    expect(unsupported.canApply, isFalse);
    expect(unsupported.blockers.join(' '), contains('link.cache 含运行绑定'));
  });

  test('复制缓存时复用启动配置校验并保留继承来源', () {
    const path = 'runtime.cache.local.maxEntries';
    const modules = ModuleEditing();
    var base = const ServiceDesignEditing().add(
      BlueprintDocument(
        schemaVersion: ModuleInstanceSpec.schemaVersion,
        project: const ProjectSpec(id: 'cache-copy-config', name: '缓存配置'),
        extensions: {
          RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson(),
        },
        configuration: const [
          ConfigValue(
            path: path,
            type: 'int',
            value: 3,
            unit: '条',
            source: 'project-settings',
            scope: ScopeKind.project,
            allowOverride: false,
          ),
        ],
      ),
      ServiceRuntimeLocation.local,
    );
    const id = 'cache.inherited';
    base = modules.apply(
        base, const AddCacheModule(id, ownerRef: 'role.service1', name: '继承'),
        base: base);
    final preview = _copy.preview(base, {'role.service1'});
    expect(preview.blockers, isEmpty);
    final newId = preview.idMapping[id]!;
    final cache = preview.accept(base).architecture.moduleInstances.last;
    expect(cache.configuration, isEmpty);
    expect(preview.cacheConfiguration[newId]![path]!.value, 3);
    expect(preview.cacheConfiguration[newId]![path]!.source,
        'project:cache-copy-config:project-settings');
    final json = base.toJson();
    final graph = json['architecture'] as Map<String, dynamic>;
    graph['moduleInstances'] = [
      {
        ...base.architecture.moduleInstances.single.toJson(),
        'configuration': {path: 2},
      }
    ];
    final broken = BlueprintDocument.fromJson(json);
    final invalid = _copy.preview(broken, {'role.service1'});
    expect(invalid.canApply, isFalse);
    expect(invalid.blockers.join(' '), contains('上级配置禁止覆盖'));
  });

  test('复制规划子图时重映射归属和内边，并列出断开关系和共享契约', () {
    final base = _fixture();
    final original = _codec.encode(base);
    final preview = _copy.preview(base, _roles);
    expect(preview.blockers, isEmpty);
    expect(preview.disconnectedLinks, ['link.outside']);
    expect(preview.retainedContracts, ['protocol.lookup']);
    final ids = preview.idMapping;
    expect(ids, hasLength(6));
    final edited = _codec.decode(_codec.encode(preview.accept(base)));
    final graph = edited.architecture;
    expect(graph.roles, hasLength(5));
    expect(graph.protocols.single.id, 'protocol.lookup');
    final module = graph.moduleInstances
        .singleWhere((item) => item.id == ids['module.input']);
    expect(module.ownerRef, ids['role.service1']);
    expect(module.portRefs, [ids['port.request']]);
    final port =
        graph.ports.singleWhere((item) => item.id == ids['port.request']);
    expect(port.ownerRef, module.id);
    expect(port.contractRef, 'protocol.lookup');
    expect(graph.links, hasLength(3));
    final link = ArchitecturePortLink.read(
        graph.links.singleWhere((item) => item.id == ids['link.inside']))!;
    expect(link.sourcePortRef, port.id);
    expect(link.targetPortRef, ids['port.reply']);
    expect(validateArchitecturePorts(edited), isEmpty);
    expect(_codec.encode(base), original);
    expect(() => preview.accept(edited), throwsFormatException);
    final again = _copy.preview(edited, _roles);
    expect(again.blockers, isEmpty);
    expect(again.idMapping.values.toSet().intersection(ids.values.toSet()),
        isEmpty);
  });

  test('分配避开未参与的悬空引用并保留旧关系诊断', () {
    final base = _fixture();
    final json = base.toJson();
    final graph = json['architecture'] as Map<String, dynamic>;
    final oldLink = ArchitecturePortLink.create(
      id: 'link.call9',
      name: '旧关系',
      sourcePortRef: 'port.missing',
      targetPortRef: 'port.role.service5.1',
      interaction: PortInteraction.requestResponse,
    );
    graph['links'] = [
      ...base.architecture.links.map((link) => link.toJson()),
      oldLink.toJson()
    ];
    final old = BlueprintDocument.fromJson(json);
    final preview = _copy.preview(old, _roles);
    expect(preview.blockers, isEmpty);
    expect(preview.idMapping['role.service1'], 'role.service4');
    expect(preview.idMapping['link.inside'], 'link.call10');
    expect(preview.idMapping['port.reply'], 'port.role.service5.2');
    final candidate = preview.accept(old);
    expect(validateArchitecturePorts(candidate).single.relatedIds,
        validateArchitecturePorts(old).single.relatedIds);
    expect(
        candidate.architecture.links
            .firstWhere((link) => link.id == oldLink.id)
            .toJson(),
        oldLink.toJson());
  });

  test('部署、运行模块、未知对象字段和过期或旧版输入均有明确拒绝', () {
    final base = _fixture();
    final json = base.toJson();
    final graph = json['architecture'] as Map<String, dynamic>;
    graph['deployments'] = [
      const BlueprintObject(
        id: 'process.selected',
        kind: 'deployment',
        name: '进程',
        scope: ScopeKind.project,
        attributes: {
          'roleRefs': ['role.service1']
        },
      ).toJson()
    ];
    graph['moduleInstances'] = [
      ...base.architecture.moduleInstances.map((item) => item.toJson()),
      ModuleInstanceSpec(
        id: 'module.live',
        name: '本地缓存',
        ownerRef: 'role.service2',
        definitionRef: 'cache',
        providerRef: 'local',
      ).toJson(),
    ];
    graph['roles'] = [
      for (final role in base.architecture.roles)
        (role.id == 'role.service2'
                ? role.copyWith(attributes: {
                    ...role.attributes,
                    'instanceId': 'synthetic-identity',
                  })
                : role)
            .toJson(),
    ];
    final blocked = BlueprintDocument.fromJson(json);
    final preview = _copy.preview(blocked, _roles);
    expect(preview.canApply, isFalse);
    expect(preview.blockers.join(' '), contains('process.selected'));
    expect(preview.blockers.join(' '), contains('module.live'));
    expect(preview.blockers.join(' '), contains('role.service2'));
    expect(preview.blockers.join(' '), isNot(contains('synthetic-identity')));
    expect(() => preview.accept(blocked), throwsFormatException);
    final old =
        const BlueprintDocument(project: ProjectSpec(id: 'old', name: '旧版'));
    expect(_copy.preview(old, _roles).blockers.single, contains('2.0.0'));
  });
}
