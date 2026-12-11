import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';
import 'service_process_assembly_test.dart' show twoProcesses;

BlueprintDocument together() {
  const editing = ServiceDesignEditing();
  return editing.removeEmptyProcess(
      editing.placeInProcess(twoProcesses(),
          roleId: 'role.alpha', processId: 'process.beta'),
      processId: 'process.alpha');
}

void main() {
  const calls = ServiceCallEditing();
  BlueprintDocument linked() => calls.add(together(),
      source: 'role.alpha',
      target: 'role.beta',
      operations: ['read', 'submit']);
  test('传输与操作语义分开保存，旧调用不猜只读，只读远程选择真实贡献', () {
    final old = linked();
    expect(ServiceCallLink.read(old.architecture.links.single)!.semantics,
        ServiceOperationSemantics.unspecified);
    var b = calls.add(twoProcesses(),
        source: 'role.alpha',
        target: 'role.beta',
        operations: ['lookup'],
        transport: ServiceCallTransport.kafka,
        semantics: ServiceOperationSemantics.readOnly);
    final id = b.architecture.links.single.id;
    b = calls.update(b, id,
        source: 'role.alpha',
        target: 'role.beta',
        operations: ['lookup', 'inspect']);
    final read = ServiceCallLink.read(b.architecture.links.single)!;
    expect(read.id, id);
    expect(read.transport, ServiceCallTransport.kafka);
    expect(read.semantics, ServiceOperationSemantics.readOnly);
    final plan = ServiceAssemblyPlan.resolve(b);
    expect(plan.diagnostics, isEmpty);
    expect(plan.valid, isTrue);
    expect(plan.requiredModules, contains('zero-rpc-kafka'));
    expect(plan.requiredModules, isNot(contains('zero-rpc-query')));
    expect(
        plan.bindings.any(
            (binding) => binding.providerId == 'repository.serviceCall.kafka'),
        isTrue);
    for (final service in ['role.alpha', 'role.beta']) {
      expect(plan.configurations[service]!['runtime.rpc.requestTimeoutMillis'],
          isNotNull);
    }
    for (final semantics in ServiceOperationSemantics.values
        .where((s) => s != ServiceOperationSemantics.readOnly)) {
      final write = calls.update(b, id,
          source: 'role.alpha',
          target: 'role.beta',
          operations: ['lookup'],
          semantics: semantics);
      expect(ServiceAssemblyPlan.resolve(write).valid, isFalse,
          reason: semantics.name);
    }
    final statefulJson =
        jsonDecode(jsonEncode(b.toJson())) as Map<String, dynamic>;
    final target =
        ((statefulJson['architecture'] as Map)['roles'] as List).last as Map;
    (target['attributes'] as Map)['stateOwnerFor'] = ['domain.authority'];
    expect(
        ServiceAssemblyPlan.resolve(BlueprintDocument.fromJson(statefulJson))
            .diagnostics
            .any((d) => d.explanation.contains('owner路由')),
        isTrue);
    expect(plan.diagnostics.any((d) => d.explanation.contains('两个不同且明确')),
        isFalse);
    final restored =
        BlueprintDocument.fromJson(jsonDecode(jsonEncode(b.toJson())));
    expect(restored.toJson(), b.toJson());
    final noSemantics = calls.update(b, id,
        source: 'role.alpha',
        target: 'role.beta',
        operations: ['read'],
        semantics: ServiceOperationSemantics.unspecified);
    expect(
        ServiceAssemblyPlan.resolve(noSemantics)
            .diagnostics
            .any((d) => d.explanation.contains('不能根据操作名称')),
        isTrue);
  });
  test('循环诊断定位实际闭环，不把排在前面的下游调用当成原因', () {
    final base = together();
    final process = base.architecture.deployments.single.id;
    const edit = ServiceDesignEditing();
    final added = edit.add(base, ServiceRuntimeLocation.server);
    final tail = added.architecture.roles.last.id;
    var design = edit.placeInProcess(added, roleId: tail, processId: process);
    design = calls
        .add(design, source: 'role.beta', target: tail, operations: ['read']);
    design = calls.add(design,
        source: 'role.alpha', target: 'role.beta', operations: ['read']);
    design = calls.add(design,
        source: 'role.beta', target: 'role.alpha', operations: ['read']);
    final downstream = design.architecture.links.first.id;
    final participants =
        design.architecture.links.skip(1).map((link) => link.id);
    final cycles = ServiceAssemblyPlan.resolve(design)
        .diagnostics
        .where((issue) => issue.explanation.contains('参与服务调用循环'));
    expect(cycles.map((issue) => issue.relatedIds.single), participants);
    expect(cycles.expand((issue) => issue.relatedIds),
        isNot(contains(downstream)));
    final fixed = calls.remove(design, design.architecture.links.last.id);
    expect(
        ServiceAssemblyPlan.resolve(fixed)
            .diagnostics
            .where((issue) => issue.explanation.contains('循环')),
        isEmpty);
  });

  test('普通只读关系可声明直接返回，调整后保留两条独立反向调用', () {
    for (final transport in [
      ServiceCallTransport.inProcess,
      ServiceCallTransport.kafka,
    ]) {
      final base = transport == ServiceCallTransport.inProcess
          ? together()
          : twoProcesses();
      final first = calls.add(base,
          source: 'role.alpha',
          target: 'role.beta',
          operations: ['read'],
          transport: transport,
          semantics: ServiceOperationSemantics.readOnly,
          returnDirectly: true);
      final id = first.architecture.links.single.id;
      final second = calls.add(first,
          source: 'role.beta',
          target: 'role.alpha',
          operations: ['lookup'],
          transport: transport,
          semantics: ServiceOperationSemantics.readOnly);
      final edited = calls.update(second, id,
          source: 'role.alpha',
          target: 'role.beta',
          operations: ['read'],
          name: '只读业务');
      final roundTrip =
          const BlueprintCodec().decode(const BlueprintCodec().encode(edited));
      final plan = ServiceAssemblyPlan.resolve(roundTrip);
      expect(plan.diagnostics, isEmpty);
      expect(plan.calls.map((call) => (call.id, call.returnsDirectly)),
          [(id, true), (second.architecture.links.last.id, false)]);
      final continued = calls.update(edited, id,
          source: 'role.alpha',
          target: 'role.beta',
          operations: ['read'],
          returnDirectly: false);
      expect(
          ServiceAssemblyPlan.resolve(continued)
              .diagnostics
              .where((d) => d.explanation.contains('参与服务调用循环')),
          hasLength(2));
    }
  });

  test('接收后直接返回要求只读且未绑定状态域', () {
    expect(
        () => calls.add(together(),
            source: 'role.alpha',
            target: 'role.beta',
            operations: ['write'],
            semantics: ServiceOperationSemantics.idempotentWrite,
            returnDirectly: true),
        throwsFormatException);
    expect(
        () => calls.add(together(),
            source: 'role.alpha',
            target: 'role.beta',
            operations: ['receipt'],
            stateDomainRef: 'state.example',
            semantics: ServiceOperationSemantics.readOnly,
            returnDirectly: true),
        throwsFormatException);
    final old = linked().architecture.links.single;
    expect(ServiceCallLink.read(old)!.returnsDirectly, isFalse);
    expect(
        () => ServiceCallLink.read(old.copyWith(attributes: {
              ...old.attributes,
              ServiceCallLink.returnDirectlyField: 'true',
            })),
        throwsFormatException);
  });

  test('直接接口的协议和方向在同一提交更新，运行准入定位到原关系', () {
    const edit = ArchitectureDependencyEditing();
    final base = twoProcesses();
    final http = edit.saveInterface(base,
        type: ArchitectureInterface.http,
        source: 'role.alpha',
        target: 'role.beta',
        name: '接口',
        protocol: 'HTTPS',
        method: 'GET',
        path: '/items/{id}',
        outboundMaterial: 'client.api',
        timeoutMillis: 1500);
    final original = http.architecture.links.single;
    final grpc = edit.saveInterface(http,
        id: original.id,
        type: ArchitectureInterface.grpc,
        source: 'role.beta',
        target: 'role.alpha',
        name: original.name,
        protocol: 'TLS',
        method: 'Inspect',
        service: 'game.v1.RoomService',
        rpcMode: 'serverStreaming',
        inboundMaterial: 'listener.api',
        timeoutMillis: 1500);
    final link = grpc.architecture.links.single;
    expect(link.id, original.id);
    expect(link.refs, ['role.beta', 'role.alpha']);
    expect(link.attributes, containsPair('connectionType', 'grpcRequest'));
    expect(link.attributes, containsPair('rpcMode', 'serverStreaming'));
    expect(link.attributes, containsPair('timeoutMillis', 1500));
    expect(link.attributes, isNot(contains('path')));
    expect(
        BlueprintDocument.fromJson(grpc.toJson())
            .architecture
            .links
            .single
            .toJson(),
        link.toJson());
    final plan = ServiceAssemblyPlan.resolve(grpc);
    expect(plan.valid, isFalse);
    expect(
        plan.diagnostics
            .singleWhere((d) => d.code == ArchitectureInterface.diagnosticCode)
            .relatedIds,
        [link.id]);
    expect(
        () => edit.saveInterface(base,
            type: ArchitectureInterface.grpc,
            source: 'role.alpha',
            target: 'role.beta',
            name: '接口',
            protocol: 'TLS',
            service: 'game/RoomService',
            method: 'Inspect'),
        throwsA(isA<ProjectGenerationException>()));
    expect(base.architecture.links, isEmpty);
  });
  test('内部服务无监听但必须有有效入站调用，移除调用不静默开启端口', () {
    var b = linked();
    for (final transport in ['tcp', 'websocket']) {
      b = const ServiceDesignEditing().configureEndpoint(b,
          roleId: 'role.beta', transport: transport, enabled: false);
    }
    final assembly = ServiceAssemblyPlan.resolve(b);
    expect(assembly.diagnostics, isEmpty);
    expect(assembly.endpoints['role.beta'], isEmpty);
    final removed = calls.remove(b, b.architecture.links.single.id);
    expect(
        ServiceAssemblyPlan.resolve(removed)
            .diagnostics
            .any((d) => d.path == 'architecture.roles.role.beta' && d.blocking),
        isTrue);
    expect(removed.architecture.endpoints.map((e) => e.toJson()).toList(),
        b.architecture.endpoints.map((e) => e.toJson()).toList());
  });
  test('只读 Kafka 显式重试仅向调用服务贡献共享策略', () {
    final base = calls.add(twoProcesses(),
        source: 'role.alpha',
        target: 'role.beta',
        operations: ['lookup'],
        transport: ServiceCallTransport.kafka,
        semantics: ServiceOperationSemantics.readOnly);
    final id = base.architecture.links.single.id;
    expect(base.architecture.links.single.attributes,
        isNot(contains('retryReadOnly')));
    expect(ServiceAssemblyPlan.resolve(base).readRetryServices, isEmpty);
    BlueprintDocument update(
            {bool? retryReadOnly,
            ServiceOperationSemantics? semantics,
            ServiceCallTransport? transport,
            String? stateDomainRef}) =>
        calls.update(base, id,
            source: 'role.alpha',
            target: 'role.beta',
            operations: ['lookup'],
            retryReadOnly: retryReadOnly,
            semantics: semantics,
            transport: transport,
            stateDomainRef: stateDomainRef);
    final selected = update(retryReadOnly: true);
    final parsed = BlueprintDocument.fromJson(selected.toJson());
    final plan = ServiceAssemblyPlan.resolve(parsed);
    expect(plan.diagnostics, isEmpty);
    expect(plan.readRetryServices, {'role.alpha'});
    const path = 'runtime.rpc.retry.maxAttempts';
    expect(plan.configurations['role.alpha']![path], 3);
    expect(plan.configurations['role.beta']!.values, isNot(contains(path)));
    expect(
        ServiceAssemblyPlan.resolve(update(retryReadOnly: false))
            .configurations['role.alpha']!
            .values,
        isNot(contains(path)));
    for (final bad in [
      update(
          retryReadOnly: true,
          semantics: ServiceOperationSemantics.singleAttemptWrite),
      update(retryReadOnly: true, transport: ServiceCallTransport.inProcess),
      update(retryReadOnly: true, stateDomainRef: 'data.authority'),
    ]) {
      expect(
          ServiceAssemblyPlan.resolve(bad).diagnostics,
          contains(predicate<Diagnostic>((d) =>
              d.path == 'architecture.links.$id' &&
              d.explanation.contains('安全重试需要'))));
      expect(bad.architecture.links.single.attributes['retryReadOnly'], isTrue);
    }
  });
  test('显式同进程调用参与共享准入，不引入房间/集群或新资源模块', () {
    final b = linked();
    final assembly = ServiceAssemblyPlan.resolve(b);
    expect(assembly.diagnostics, isEmpty);
    expect(assembly.calls.single.operations, {'read', 'submit'});
    expect(assembly.requiredModules,
        ServiceAssemblyPlan.resolve(together()).requiredModules);
    final plan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: b, catalog: builtInCatalog()));
    expect(
        const GenerationReadinessUseCase()
            .check(blueprint: b, plan: plan)
            .blockers,
        isEmpty);
  });
  test('发现选路只从明确声明的无状态目标独立实例中选择', () {
    const editing = ServiceDesignEditing();
    final before = calls.add(twoProcesses(),
        source: 'role.alpha',
        target: 'role.beta',
        operations: ['lookup'],
        transport: ServiceCallTransport.kafka,
        semantics: ServiceOperationSemantics.readOnly,
        discoverTarget: true);
    expect(ServiceAssemblyPlan.resolve(before).diagnostics.single.explanation,
        contains('两端启用 Nacos'));
    var selected = before;
    for (final role in ['role.alpha', 'role.beta']) {
      selected = editing.configureNacosDiscovery(selected,
          roleId: role, enabled: true);
    }
    final plan = ServiceAssemblyPlan.resolve(selected);
    expect(plan.diagnostics, isEmpty);
    expect(plan.discoveredCallTargets, {'role.beta'});
    expect(
        plan.calls.single.routingLabel, ServiceCallLink.discoveryRoutingLabel);
    final mixed = calls.add(selected,
        source: 'role.alpha',
        target: 'role.beta',
        operations: ['inspect'],
        transport: ServiceCallTransport.kafka,
        semantics: ServiceOperationSemantics.readOnly);
    expect(ServiceAssemblyPlan.resolve(mixed).diagnostics.single.explanation,
        contains('不能同时接收固定消费组和发现选路'));
    expect(
        ServiceMaterialReference.callKeys(plan.calls.single),
        containsAll([
          'role.alpha.discovery.credentialsFile',
          'role.beta.discovery.credentialsFile',
        ]));
    final invalid = calls.update(selected, plan.calls.single.id,
        source: 'role.alpha',
        target: 'role.beta',
        operations: ['lookup'],
        semantics: ServiceOperationSemantics.singleAttemptWrite);
    expect(
        ServiceAssemblyPlan.resolve(invalid).diagnostics,
        contains(
            predicate<Diagnostic>((d) => d.explanation.contains('发现选路只支持'))));
    final fixed = calls.update(selected, plan.calls.single.id,
        source: 'role.alpha',
        target: 'role.beta',
        operations: ['lookup'],
        discoverTarget: false);
    expect(ServiceAssemblyPlan.resolve(fixed).discoveredCallTargets, isEmpty);
    expect(fixed.architecture.links.single.id, plan.calls.single.id);
  });
  test('移动服务保留调用并诊断；返回原进程可恢复，不静默变更传输', () {
    final original = linked();
    final moved = const ServiceDesignEditing().placeInProcess(original,
        roleId: 'role.alpha', processId: 'process.alpha', processName: '独立');
    final assembly = ServiceAssemblyPlan.resolve(moved);
    expect(assembly.valid, isFalse);
    expect(
        assembly.diagnostics
            .any((d) => d.code == 'SERVICE-CALL-01' && d.blocking),
        isTrue);
    expect(moved.architecture.links.single.toJson(),
        original.architecture.links.single.toJson());
    final restored = const ServiceDesignEditing().removeEmptyProcess(
        const ServiceDesignEditing().placeInProcess(moved,
            roleId: 'role.alpha', processId: 'process.beta'),
        processId: 'process.alpha');
    expect(ServiceAssemblyPlan.resolve(restored).valid, isTrue);
  });
  test('循环/未知传输/额外字段/失效引用/重复操作都阻断，原声明保留', () {
    final b = linked();
    final cycle = calls.add(b,
        source: 'role.beta', target: 'role.alpha', operations: ['read']);
    expect(
        ServiceAssemblyPlan.resolve(cycle)
            .diagnostics
            .any((d) => d.explanation.contains('循环')),
        isTrue);
    for (final patch in <Map<String, Object?>>[
      {'transport': 'rpc'},
      {'semantics': 'unknown'},
      {'semantics': null},
      {'retry': true},
      {'retryReadOnly': 'true'},
      {'retryReadOnly': null},
      {'discoverTarget': 'true'},
      {'discoverTarget': null},
      {'targetRef': 'missing'},
      {
        'operations': ['read', 'read']
      },
      {'operations': <String>[]},
    ]) {
      final json = jsonDecode(jsonEncode(b.toJson())) as Map<String, dynamic>;
      final link =
          ((json['architecture'] as Map)['links'] as List).single as Map;
      (link['attributes'] as Map).addAll(patch);
      final changed = BlueprintDocument.fromJson(json);
      expect(ServiceAssemblyPlan.resolve(changed).valid, isFalse,
          reason: '$patch');
      expect(changed.toJson(), json);
    }
  });
  test('编辑保留稳定ID；显式移除只删除选定调用，不伪造旧链接支持', () {
    final original = linked();
    final link = original.architecture.links.single;
    final updated = calls.update(original, link.id,
        source: 'role.beta', target: 'role.alpha', operations: ['status']);
    expect(updated.architecture.links.single.id, link.id);
    expect(updated.architecture.links.single.name, link.name);
    expect(
        ServiceAssemblyPlan.resolve(updated).calls.single.source, 'role.beta');
    final removed = calls.remove(updated, link.id);
    expect(removed.architecture.links, isEmpty);
    expect(removed.architecture.roles.map((r) => r.toJson()),
        original.architecture.roles.map((r) => r.toJson()));
    final json =
        jsonDecode(jsonEncode(original.toJson())) as Map<String, dynamic>;
    ((((json['architecture'] as Map)['links'] as List).single
        as Map)['attributes'] as Map)['kind'] = 'server';
    final legacy = BlueprintDocument.fromJson(json);
    expect(ServiceAssemblyPlan.resolve(legacy).valid, isFalse);
    expect(() => calls.remove(legacy, link.id),
        throwsA(isA<ProjectGenerationException>()));
  });
}
