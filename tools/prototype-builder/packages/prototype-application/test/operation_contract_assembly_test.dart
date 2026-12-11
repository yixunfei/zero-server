import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

import 'service_call_assembly_test.dart' show together;
import 'service_process_assembly_test.dart' show twoProcesses;

const _editing = ArchitecturePortEditing();
const _codec = BlueprintCodec();
const _protocol = BlueprintObject(
  id: 'protocol.measure',
  kind: 'protocol',
  name: 'Measure',
  scope: ScopeKind.project,
  attributes: {
    'kind': OperationContract.kind,
    'version': 3,
    'operation': 'measure',
    'semantics': 'readOnly',
    'request': [
      {'name': 'units', 'type': 'integer'},
    ],
    'response': [
      {'name': 'count', 'type': 'integer'},
    ],
    'errors': ['OUT_OF_RANGE'],
  },
);
const _linkId = 'link.measure';

BlueprintDocument _edit(BlueprintDocument draft, PortEdit command) =>
    _editing.apply(draft, command, base: draft);

BlueprintDocument _declare(BlueprintDocument base) {
  var draft = const ModuleEditing().previewMigration(base).upgraded!;
  for (final command in [
    SaveOperationContract(_protocol),
    AddArchitecturePort(const ArchitecturePort(
        id: 'port.out',
        name: 'Out',
        ownerRef: 'role.alpha',
        direction: PortDirection.consume,
        contractRef: 'protocol.measure')),
    AddArchitecturePort(const ArchitecturePort(
        id: 'port.in',
        name: 'In',
        ownerRef: 'role.beta',
        direction: PortDirection.provide,
        contractRef: 'protocol.measure')),
    const SaveArchitecturePortLink(_linkId,
        name: 'Measure',
        sourcePortRef: 'port.out',
        targetPortRef: 'port.in',
        interaction: PortInteraction.requestResponse),
  ]) {
    draft = _edit(draft, command);
  }
  return draft;
}

void main() {
  test('显式客户端入口分开选择 TCP 和 WebSocket，拒绝重复路由', () {
    const services = ServiceDesignEditing();
    var draft = BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: const ProjectSpec(id: 'ingress-probe', name: 'Ingress probe'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline()
            .copyWith(
                gameplay: GameplayLocation.none, state: StateBoundary.remote)
            .toJson(),
      },
    );
    draft = services.add(draft, ServiceRuntimeLocation.server);
    final service = draft.architecture.roles.single.id;
    draft = services.placeInProcess(draft,
        roleId: service, processId: 'process.ingress');
    for (final transport in ['tcp', 'websocket']) {
      draft = services.configureEndpoint(draft,
          roleId: service, transport: transport, enabled: true);
    }
    draft = const ArchitectureDependencyEditing()
        .add(draft, ArchitectureDependency.externalClient);
    final client = draft.architecture.components.single.id;
    draft = _edit(draft, SaveOperationContract(_protocol));
    draft = _edit(
        draft,
        AddArchitecturePort(ArchitecturePort(
            id: 'port.client',
            name: 'Client',
            ownerRef: client,
            direction: PortDirection.consume,
            contractRef: _protocol.id)));
    for (final endpoint in draft.architecture.endpoints) {
      final transport = endpoint.attributes['transport'];
      final port = 'port.$transport';
      final link = 'link.$transport';
      draft = _edit(
          draft,
          AddArchitecturePort(ArchitecturePort(
              id: port,
              name: endpoint.name,
              ownerRef: service,
              direction: PortDirection.provide,
              contractRef: _protocol.id,
              transportBindingRef: endpoint.id)));
      draft = _edit(
          draft,
          SaveArchitecturePortLink(link,
              name: endpoint.name,
              sourcePortRef: 'port.client',
              targetPortRef: port,
              interaction: PortInteraction.requestResponse));
      draft =
          _edit(draft, ConfigurePortIngress(link, PortIngressBinding.listener));
    }
    final plan =
        ServiceAssemblyPlan.resolve(_codec.decode(_codec.encode(draft)));
    expect(plan.diagnostics.map((issue) => issue.toJson()), isEmpty);
    expect(plan.calls, isEmpty);
    expect(plan.ingress.map((route) => route.transport), ['tcp', 'websocket']);
    expect(plan.ingress.first.contract.wireOperation,
        'protocol.measure:3:measure');
    expect(plan.ingress.first.client, client);
    expect(plan.requiredModules, contains('zero-net'));
    expect(plan.requiredModules, isNot(contains('zero-rpc')));

    final duplicated = _edit(
        _edit(
            draft,
            const SaveArchitecturePortLink('link.duplicate',
                name: 'Duplicate',
                sourcePortRef: 'port.client',
                targetPortRef: 'port.tcp',
                interaction: PortInteraction.requestResponse)),
        const ConfigurePortIngress(
            'link.duplicate', PortIngressBinding.listener));
    expect(
        ServiceAssemblyPlan.resolve(duplicated).diagnostics,
        contains(predicate<Diagnostic>((issue) =>
            issue.path == 'architecture.links.link.duplicate.ingressBinding')));
    final disabled = _edit(draft, const ConfigurePortIngress('link.tcp', null));
    expect(ServiceAssemblyPlan.resolve(disabled).valid, isFalse);
  });

  test('本地调用只为参与职责解析预算并保留覆盖来源', () {
    const services = ServiceDesignEditing();
    var local = BlueprintDocument(
      schemaVersion: ModuleInstanceSpec.schemaVersion,
      project: const ProjectSpec(id: 'local-probe', name: 'Local probe'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson()
      },
      configuration: const [
        ConfigValue(
            path: 'runtime.localCall.maxInflight',
            value: 4,
            type: 'int',
            unit: 'request',
            scope: ScopeKind.project,
            allowOverride: true,
            changeMode: 'startup',
            source: 'project-probe'),
        ConfigValue(
            path: 'runtime.localCall.maxInflight',
            value: 1,
            type: 'int',
            unit: 'request',
            scope: ScopeKind.role,
            scopeRef: 'role.beta',
            changeMode: 'startup',
            source: 'role-probe'),
      ],
    );
    for (final id in ['role.alpha', 'role.beta', 'role.gamma']) {
      local = services.save(
          local,
          ServiceDesign(
            role: BlueprintObject(
                id: id, kind: 'role', name: id, scope: ScopeKind.role),
            location: ServiceRuntimeLocation.local,
            features: const [],
          ));
    }
    final draft = _declare(local);
    final selected =
        _edit(draft, ConfigurePortRequest(_linkId, PortRequestBinding(400)));
    final plan = ServiceAssemblyPlan.resolve(selected);
    expect(plan.diagnostics, isEmpty);
    expect(plan.network, isFalse);
    expect(plan.localCallServices, {'role.alpha', 'role.beta'});
    expect(plan.requiredModules, contains('zero-runtime-bootstrap'));
    expect(plan.requiredModules, isNot(contains('zero-net')));
    expect(
        plan.configurations['role.alpha']!['runtime.localCall.maxInflight'], 4);
    expect(
        plan.configurations['role.beta']!['runtime.localCall.maxInflight'], 1);
    expect(plan.configurations['role.gamma']!.values, isEmpty);
    expect(
        plan.configurations['role.beta']!
            .values['runtime.localCall.maxInflight']!.sourceChain,
        [
          'catalog.default',
          'project:local-probe:project-probe',
          'role:role.beta:role-probe'
        ]);
    expect(
        plan.bindings.map((item) => item.providerId),
        containsAll([
          'repository.service.localCall',
          'repository.service.customBusiness'
        ]));
    expect(
        ServiceAssemblyPlan.resolve(draft).diagnostics.any((item) =>
            item.path == 'configuration.runtime.localCall.maxInflight' &&
            item.blocking),
        isTrue);

    final parallel = _edit(
        selected,
        const SaveArchitecturePortLink('link.wait',
            name: 'Wait',
            sourcePortRef: 'port.out',
            targetPortRef: 'port.in',
            interaction: PortInteraction.requestResponse));
    final combined = _edit(
        parallel,
        ConfigurePortRequest(
            'link.wait',
            PortRequestBinding(350,
                execution: PortRequestExecution.synchronous)));
    final reopened = _codec.decode(_codec.encode(combined));
    final mixed = ServiceAssemblyPlan.resolve(reopened);
    expect(mixed.diagnostics, isEmpty);
    expect(mixed.calls.map((call) => (call.id, call.waitsSynchronously)),
        [(_linkId, false), ('link.wait', true)]);
    expect(mixed.localCallServices, plan.localCallServices);
  });

  test('仅实际绑定解除缺口，v2 保存重开保留契约、方向及期限', () {
    final draft = _declare(together());
    expect(ServiceAssemblyPlan.resolve(draft).valid, isFalse);
    final selected =
        _edit(draft, ConfigurePortRequest(_linkId, PortRequestBinding(275)));
    final reopened = _codec.decode(_codec.encode(selected));
    final plan = ServiceAssemblyPlan.resolve(reopened);
    expect(plan.diagnostics, isEmpty);
    expect(plan.calls.single.operations, {'protocol.measure:3:measure'});
    expect(plan.calls.single.source, 'role.alpha');
    expect(plan.calls.single.target, 'role.beta');
    expect(plan.calls.single.portLink!.requestBinding!.deadlineMillis, 275);
    expect(plan.calls.single.canConvertToDirect, isFalse);
    expect(
        _codec
            .encode(_edit(selected, const ConfigurePortRequest(_linkId, null))),
        _codec.encode(draft));
  });

  test('Kafka 类型化关系保留中介、操作身份及异步期限', () {
    const kafka = ServiceKafkaEditing();
    final draft = kafka.add(_declare(twoProcesses()));
    final broker = draft.architecture.components.last.id;
    final binding = PortRequestBinding.kafka(350);
    expect(binding.toJson(), {
      'transport': 'kafka',
      'execution': 'async',
      'deadlineMillis': 350,
    });
    expect(
        () => PortRequestBinding.fromJson({...binding.toJson(), 'route': {}}),
        throwsFormatException);

    BlueprintDocument via(BlueprintDocument document, String? intermediary) =>
        _edit(
            document,
            SaveArchitecturePortLink(_linkId,
                name: 'Measure',
                sourcePortRef: 'port.out',
                targetPortRef: 'port.in',
                interaction: PortInteraction.requestResponse,
                viaRef: intermediary,
                replace: true));

    final unplaced = _edit(draft, ConfigurePortRequest(_linkId, binding));
    expect(
        ServiceAssemblyPlan.resolve(unplaced).diagnostics,
        contains(predicate<Diagnostic>(
            (issue) => issue.explanation.contains('有效的外部 Kafka'))));
    final selected = via(unplaced, broker);
    final reopened = _codec.decode(_codec.encode(selected));
    final plan = ServiceAssemblyPlan.resolve(reopened);
    expect(plan.diagnostics, isEmpty);
    final call = plan.calls.single;
    expect(call.transport, ServiceCallTransport.kafka);
    expect(call.operations, {'protocol.measure:3:measure'});
    expect(call.portLink!.requestBinding!.deadlineMillis, 350);
    expect(call.brokerRef, broker);
    expect(call.retryReadOnly, isFalse);
    expect(call.direct, isNull);
    expect(plan.localCallServices, isEmpty);
    for (final service in [call.source, call.target]) {
      expect(plan.configurations[service]!.values.keys,
          contains('runtime.rpc.connection.connectTimeoutMillis'));
    }
    expect(() => kafka.remove(selected, broker),
        throwsA(isA<ProjectGenerationException>()));

    final sync = _edit(
        selected,
        ConfigurePortRequest(
            _linkId,
            PortRequestBinding.kafka(350,
                execution: PortRequestExecution.synchronous)));
    expect(ServiceAssemblyPlan.resolve(sync).calls, isEmpty);
    expect(
        ServiceAssemblyPlan.resolve(sync).diagnostics,
        contains(predicate<Diagnostic>(
            (issue) => issue.explanation.contains('同步等待'))));
  });

  test('版本变更和契约删除有保护，未知绑定及跨进程不会降级', () {
    final draft = _declare(together());
    expect(
        () => _edit(draft, const RemoveOperationContract('protocol.measure')),
        throwsFormatException);
    final changed = _protocol.copyWith(attributes: {
      ..._protocol.attributes,
      'errors': ['NOT_AVAILABLE'],
    });
    expect(() => _edit(draft, SaveOperationContract(changed, replace: true)),
        throwsFormatException);
    final next = _edit(
        draft,
        SaveOperationContract(
            changed.copyWith(attributes: {
              ...changed.attributes,
              'version': 4,
            }),
            replace: true));
    expect(
        OperationContract.read(next.architecture.protocols.single).version, 4);
    expect(
        () => PortRequestBinding.fromJson({
              'transport': 'inProcess',
              'execution': 'parallel',
              'deadlineMillis': 250,
            }),
        throwsFormatException);
    final separated = _edit(_declare(twoProcesses()),
        ConfigurePortRequest(_linkId, PortRequestBinding(250)));
    final plan = ServiceAssemblyPlan.resolve(separated);
    expect(plan.valid, isFalse);
    expect(plan.calls, isEmpty);
    expect(
        plan.diagnostics.any((issue) =>
            issue.relatedIds.contains(_linkId) &&
            issue.explanation.contains('同一个明确进程')),
        isTrue);
  });

  test('同步部署缺口可保存，在线同进程及 HTTP 均拒绝运行', () {
    for (final (base, route) in [
      (together(), null),
      (twoProcesses(), PortHttpPostRoute('/technical/measure', 18083)),
    ]) {
      final binding = PortRequestBinding(250,
          http: route, execution: PortRequestExecution.synchronous);
      final draft =
          _edit(_declare(base), ConfigurePortRequest(_linkId, binding));
      final saved = _codec.decode(_codec.encode(draft));
      final link = ArchitecturePortLink.read(saved.architecture.links.single)!;
      expect(link.requestBinding!.toJson(), binding.toJson());
      final plan = ServiceAssemblyPlan.resolve(saved);
      expect(plan.calls, isEmpty);
      expect(
          plan.diagnostics.any((issue) =>
              issue.blocking &&
              issue.relatedIds.contains(_linkId) &&
              issue.explanation.contains('同步等待当前需要两个纯本地职责')),
          isTrue);
    }
  });

  test('HTTP POST 复用固定路由、进程准入与材料键，保持端口身份', () {
    final binding = PortRequestBinding.fromJson({
      'transport': 'http',
      'execution': 'async',
      'deadlineMillis': 600,
      'route': {
        'path': '/technical/measure',
        'port': 18083,
        'outboundMaterial': 'caller.measure',
        'inboundMaterial': 'target.measure',
      },
    });
    final command = ConfigurePortRequest(_linkId, binding);
    final saved = _edit(_declare(twoProcesses()), command);
    final plan =
        ServiceAssemblyPlan.resolve(_codec.decode(_codec.encode(saved)));
    expect(plan.diagnostics, isEmpty);
    final call = plan.directCalls.single;
    expect(call.operations, {'protocol.measure:3:measure'});
    expect(call.portLink!.sourcePortRef, 'port.out');
    expect(call.portLink!.targetPortRef, 'port.in');
    expect(call.direct!.method, 'POST');
    expect(call.direct!.path, '/technical/measure');
    expect(call.direct!.listenAddress, ServiceDirectRoute.loopback);
    expect(call.direct!.timeoutMillis, 600);
    expect(
        plan.materialKey(
            'role.alpha.http.link.measure.outbound.credentialsFile'),
        contains('caller.measure'));
    final sameProcess =
        ServiceAssemblyPlan.resolve(_edit(_declare(together()), command));
    expect(sameProcess.calls, isEmpty);
    expect(
        sameProcess.diagnostics.any((item) =>
            item.relatedIds.contains(_linkId) &&
            item.explanation.contains('两个不同且明确的运行进程')),
        isTrue);
    expect(() => PortHttpPostRoute('/technical/measure', 0),
        throwsFormatException);
    expect(() => PortHttpPostRoute('https://example.test/', 18083),
        throwsFormatException);
  });

  for (final transport in [
    ServiceCallTransport.https,
    ServiceCallTransport.grpcTls
  ]) {
    test('${transport.name} 复用跨节点地址及 TLS 材料准入，保留类型化契约', () {
      const design = ServiceDesignEditing();
      final separate = _declare(twoProcesses());
      var multi = BlueprintDocument.fromJson({
        ...separate.toJson(),
        'extensions': {
          ...separate.extensions,
          RuntimeBoundary.extensionKey:
              RuntimeBoundary.read(separate.extensions)!
                  .copyWith(deployment: ServerDeployment.multipleNodes)
                  .toJson(),
        },
      });
      multi = design.setProcessNode(multi,
          processId: 'process.alpha', nodeId: 'edge-a');
      multi = design.setProcessNode(multi,
          processId: 'process.beta', nodeId: 'worker-b');
      final draft = multi;
      final binding = PortRequestBinding.fromJson({
        'transport': transport.name,
        'execution': 'async',
        'deadlineMillis': 600,
        'route': {
          if (transport.httpFamily)
            'path': '/technical/measure'
          else ...{'service': 'technical.Measure', 'method': 'Read'},
          'port': 18443,
          'listenAddress': '0.0.0.0',
          'destination': 'Worker.Example',
          'outboundMaterial': 'caller.measure',
          'inboundMaterial': 'target.measure',
        },
      });
      final selected = _edit(draft, ConfigurePortRequest(_linkId, binding));
      final reopened = _codec.decode(_codec.encode(selected));
      final plan = ServiceAssemblyPlan.resolve(reopened);
      expect(plan.diagnostics, isEmpty);
      final call = plan.directCalls.single;
      expect(call.portLink!.requestBinding!.toJson(), binding.toJson());
      expect(call.transport, transport);
      expect(
          call.direct!.path,
          transport.httpFamily
              ? '/technical/measure'
              : '/technical.Measure/Read');
      expect(call.operations, {'protocol.measure:3:measure'});
      expect(call.direct!.destination, 'worker.example');
      expect(call.direct!.listenAddress, '0.0.0.0');
      expect(plan.nodeFor(call.target), 'worker-b');
      expect(plan.requiresNonLoopback(call), isTrue);
      expect(
          ServiceMaterialReference.callKeys(call),
          containsAll([
            'role.alpha.${transport.name}.link.measure.outbound.credentialsFile',
            'role.beta.${transport.name}.link.measure.inbound.credentialsFile',
            'role.alpha.${transport.name}.trust.role.beta.certificateFile',
            'role.beta.${transport.name}.tls.keyStoreFile',
            'role.beta.${transport.name}.tls.passwordFile',
          ]));
      expect(
          plan.materialKey(
              'role.alpha.${transport.name}.link.measure.outbound.credentialsFile'),
          contains('caller.measure'));

      final json = binding.toJson();
      final loopback = PortRequestBinding.fromJson({
        ...json,
        'route': {
          ...json['route'] as Map<String, Object>,
          'listenAddress': '127.0.0.1',
          'destination': 'localhost',
        }
      });
      final refused = ServiceAssemblyPlan.resolve(
          _edit(draft, ConfigurePortRequest(_linkId, loopback)));
      expect(
          refused.diagnostics.any((issue) =>
              issue.blocking &&
              issue.relatedIds.contains(_linkId) &&
              issue.explanation.contains('非回环')),
          isTrue);
      expect(
          ServiceAssemblyPlan.resolve(_edit(_declare(together()),
                  ConfigurePortRequest(_linkId, loopback)))
              .valid,
          isFalse);
    });
  }

  for (final transport in [
    ServiceCallTransport.tcp,
    ServiceCallTransport.websocket
  ]) {
    test('服务间 ${transport.name} 使用独立监听键，并检测与客户端监听的端口冲突', () {
      final json = {
        'transport': transport.name,
        'execution': 'async',
        'deadlineMillis': 600,
        'route': {'channel': 'technical.measure', 'port': 18443}
      };
      final binding = PortRequestBinding.fromJson(json);
      expect(binding.toJson(), json);
      final command = ConfigurePortRequest(_linkId, binding);
      final plan =
          ServiceAssemblyPlan.resolve(_edit(_declare(twoProcesses()), command));
      expect(plan.diagnostics, isEmpty);
      final call = plan.directCalls.single;
      expect(call.transport.listenerKind, '${transport.name}Rpc');
      expect(call.direct!.method, 'FRAME');
      expect(call.direct!.path, '/technical.measure');
      expect(ServiceMaterialReference.callKeys(call), hasLength(2));
      expect(() => PortTcpFrameRoute('technical/measure', 18443),
          throwsFormatException);
      expect(() => PortTcpFrameRoute('technical.measure', 0),
          throwsFormatException);
      final sameProcess =
          ServiceAssemblyPlan.resolve(_edit(_declare(together()), command));
      expect(sameProcess.valid, isFalse);
      final occupied = const ServiceDesignEditing().configureEndpoint(
          twoProcesses(),
          roleId: 'role.beta',
          transport: transport.name,
          enabled: true,
          port: 18443);
      final collision =
          ServiceAssemblyPlan.resolve(_edit(_declare(occupied), command));
      expect(collision.valid, isFalse);
      expect(
          collision.diagnostics
              .any((item) => item.relatedIds.contains(_linkId)),
          isTrue);
    });
  }

  test('h2c 一元请求在回环跨进程运行，错误的路由和传输字段拒绝', () {
    final route = {
      'service': 'technical.Measure',
      'method': 'Read',
      'port': 18443
    };
    final json = {
      'transport': 'grpc',
      'execution': 'async',
      'deadlineMillis': 600,
      'route': route
    };
    final binding = PortRequestBinding.fromJson(json);
    expect(binding.toJson(), json);
    final plan = ServiceAssemblyPlan.resolve(_edit(
        _declare(twoProcesses()), ConfigurePortRequest(_linkId, binding)));
    expect(plan.diagnostics, isEmpty);
    final call = plan.directCalls.single;
    expect(call.direct!.method, 'Read');
    expect(call.direct!.path, '/technical.Measure/Read');
    expect(call.direct!.listenAddress, ServiceDirectRoute.loopback);
    expect(ServiceMaterialReference.callKeys(call), hasLength(2));
    expect(() => PortRequestBinding.fromJson({...json, 'transport': 'grpcTls'}),
        throwsFormatException);
    expect(
        () => PortRequestBinding.fromJson({
              ...json,
              'route': {...route, 'listenAddress': '127.0.0.1'}
            }),
        throwsFormatException);
    expect(
        () => PortRequestBinding.fromJson({
              ...json,
              'route': {...route, 'method': 'not-a-method'}
            }),
        throwsFormatException);

    final clear = PortHttpPostRoute('/technical/measure', 18443).toJson();
    expect(() => PortHttpPostRoute.fromJson(clear, encrypted: true),
        throwsFormatException);
    expect(
        () => PortHttpPostRoute.fromJson(
            {...clear, 'listenAddress': '127.0.0.1'}),
        throwsFormatException);
    expect(
        () => PortHttpPostRoute.https('/technical/measure', 18443,
            listenAddress: '0.0.0.0', destination: 'https://localhost'),
        throwsFormatException);
  });
}
