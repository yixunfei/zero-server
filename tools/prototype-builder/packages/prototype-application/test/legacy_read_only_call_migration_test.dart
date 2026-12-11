import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

import 'service_call_assembly_test.dart' show together;
import 'service_process_assembly_test.dart' show twoProcesses;

const _codec = BlueprintCodec();
const _migration = LegacyReadOnlyCallMigration();
const _inspect = BlueprintObject(
  id: 'protocol.inspect',
  kind: 'protocol',
  name: 'Inspect',
  scope: ScopeKind.project,
  attributes: {
    'kind': 'operationContract',
    'version': 2,
    'operation': 'inspect',
    'semantics': 'readOnly',
    'request': [
      {'name': 'units', 'type': 'integer'},
    ],
    'response': [
      {'name': 'units', 'type': 'integer'},
    ],
    'errors': [],
  },
);

BlueprintDocument _legacy({
  bool returnDirectly = false,
  bool retryReadOnly = false,
  bool discoverTarget = false,
  ServiceCallTransport transport = ServiceCallTransport.inProcess,
  Iterable<String> operations = const ['inspect'],
}) {
  var base = const ModuleEditing()
      .previewMigration(
        transport == ServiceCallTransport.kafka ? twoProcesses() : together(),
      )
      .upgraded!;
  if (discoverTarget) {
    for (final id in ['role.alpha', 'role.beta']) {
      base = const ServiceDesignEditing().configureNacosDiscovery(
        base,
        roleId: id,
        enabled: true,
      );
    }
  }
  final linked = const ServiceCallEditing().add(
    base,
    source: 'role.alpha',
    target: 'role.beta',
    operations: operations,
    transport: transport,
    semantics: ServiceOperationSemantics.readOnly,
    returnDirectly: returnDirectly,
    retryReadOnly: retryReadOnly,
    discoverTarget: discoverTarget,
  );
  return const ArchitecturePortEditing().apply(
    linked,
    SaveOperationContract(_inspect),
    base: linked,
  );
}

BlueprintDocument _legacyInterface(
  ArchitectureInterface type,
  String protocol,
  String method,
) {
  final base = const ModuleEditing().previewMigration(twoProcesses()).upgraded!;
  final direct = const ArchitectureDependencyEditing().saveInterface(
    base,
    type: type,
    source: 'role.alpha',
    target: 'role.beta',
    name: '旧接口读取',
    protocol: protocol,
    method: method,
    path: '/technical/inspect',
    service: 'technical.Legacy',
    port: 41841,
    timeoutMillis: 1250,
    assemble: true,
    operation: 'inspect',
    listenAddress: const {'TLS', 'HTTPS'}.contains(protocol) ? '127.0.0.1' : '',
    destination: const {'TLS', 'HTTPS'}.contains(protocol) ? 'localhost' : '',
    outboundMaterial: 'inspect-client',
    inboundMaterial: 'inspect-server',
  );
  return const ArchitecturePortEditing().apply(
    direct,
    SaveOperationContract(_inspect),
    base: direct,
  );
}

void main() {
  test('旧只读调用显式选契约并保留关系标识、职责及进程', () {
    final old = _legacy();
    final source = _codec.encode(old);
    final id = old.architecture.links.single.id;
    final proposal = _migration.preview(
      old,
      linkId: id,
      contractId: _inspect.id,
    );
    expect(proposal.call.id, id);
    expect(proposal.sourcePort.ownerRef, 'role.alpha');
    expect(proposal.sourcePort.direction, PortDirection.consume);
    expect(proposal.targetPort.ownerRef, 'role.beta');
    expect(proposal.targetPort.direction, PortDirection.provide);
    final result = _codec.decode(_codec.encode(proposal.accept(old)));
    final before = ServiceAssemblyPlan.resolve(old);
    final after = ServiceAssemblyPlan.resolve(result);
    expect(after.valid, isTrue);
    expect(after.calls.single.operationContract!.version, 2);
    expect(after.calls.single.transport, ServiceCallTransport.inProcess);
    expect(after.calls.single.waitsSynchronously, isFalse);
    expect(after.processFor('role.alpha'), before.processFor('role.alpha'));
    expect(result.architecture.ports.map((port) => port.id).toSet(), {
      proposal.sourcePort.id,
      proposal.targetPort.id,
    });
    expect(() => proposal.accept(_codec.decode(source)), throwsFormatException);
    expect(_codec.encode(old), source);
  });

  test('跨行为映射、缺少契约和不能等价的旧声明拒绝迁移', () {
    for (final base in [
      _legacy(returnDirectly: true),
      _legacy(operations: ['inspect', 'other']),
    ]) {
      expect(
        () => _migration.preview(
          base,
          linkId: base.architecture.links.single.id,
          contractId: _inspect.id,
        ),
        throwsFormatException,
      );
    }
    final base = _legacy();
    expect(
      () => _migration.preview(
        base,
        linkId: base.architecture.links.single.id,
        contractId: 'protocol.missing',
      ),
      throwsFormatException,
    );
    final incompatible = const ArchitecturePortEditing().apply(
      base,
      SaveOperationContract(
        _inspect.copyWith(
          attributes: {
            ..._inspect.attributes,
            'operation': 'other',
            'version': 3,
          },
        ),
        replace: true,
      ),
      base: base,
    );
    expect(
      () => _migration.preview(
        incompatible,
        linkId: incompatible.architecture.links.single.id,
        contractId: _inspect.id,
      ),
      throwsFormatException,
    );
  });

  test('固定 Kafka 的迁移保留 Broker、进程与材料', () {
    final old = _legacy(transport: ServiceCallTransport.kafka);
    final before = ServiceAssemblyPlan.resolve(old);
    final original = before.calls.single;
    final preview = _migration.preview(
      old,
      linkId: original.id,
      contractId: _inspect.id,
    );
    final after = ServiceAssemblyPlan.resolve(preview.accept(old));
    expect(after.diagnostics.where((issue) => issue.blocking), isEmpty);
    expect(after.calls.single.portLink?.viaRef, original.brokerRef);
    expect(after.calls.single.transport, ServiceCallTransport.kafka);
    expect(after.calls.single.source, original.source);
    expect(after.calls.single.target, original.target);
    expect(after.calls.single.portLink?.requestBinding?.deadlineMillis, 300000);
    expect(
      after.processFor(original.source),
      before.processFor(original.source),
    );
    expect(
      after.processFor(original.target),
      before.processFor(original.target),
    );
    expect(after.materialReferences.keys, before.materialReferences.keys);
  });

  test('Kafka 发现和重试迁移保留运行选路及职责预算', () {
    final old = _legacy(
      transport: ServiceCallTransport.kafka,
      discoverTarget: true,
      retryReadOnly: true,
    );
    final before = ServiceAssemblyPlan.resolve(old);
    final preview = _migration.preview(
      old,
      linkId: before.calls.single.id,
      contractId: _inspect.id,
    );
    final result = _codec.decode(_codec.encode(preview.accept(old)));
    final after = ServiceAssemblyPlan.resolve(result);
    expect(after.diagnostics.where((issue) => issue.blocking), isEmpty);
    expect(after.calls.single.discoverTarget, isTrue);
    expect(after.calls.single.retryReadOnly, isTrue);
    expect(after.discoveredCallTargets, before.discoveredCallTargets);
    expect(after.readRetryServices, before.readRetryServices);
    for (final service in before.services) {
      expect(
        after.configurations[service.id]!.values.map(
          (key, value) => MapEntry(key, value.toJson()),
        ),
        before.configurations[service.id]!.values.map(
          (key, value) => MapEntry(key, value.toJson()),
        ),
      );
    }
  });

  for (final (protocol, transport) in [
    ('HTTP', ServiceCallTransport.http),
    ('HTTPS', ServiceCallTransport.https),
  ]) {
    test('$protocol 迁移保留路径、地址、期限、材料及直接返回限制', () {
      final base = const ModuleEditing()
          .previewMigration(twoProcesses())
          .upgraded!;
      final link = const ArchitectureDependencyEditing().saveInterface(
        base,
        type: ArchitectureInterface.http,
        source: 'role.alpha',
        target: 'role.beta',
        name: '旧 $protocol 读取',
        protocol: protocol,
        method: 'POST',
        path: '/technical/inspect',
        port: 41844,
        timeoutMillis: 2500,
        assemble: true,
        operation: 'inspect',
        listenAddress: transport.encrypted ? '127.0.0.1' : '',
        destination: transport.encrypted ? 'localhost' : '',
        returnDirectly: true,
        outboundMaterial: 'inspect-client',
        inboundMaterial: 'inspect-server',
      );
      final old = const ArchitecturePortEditing().apply(
        link,
        SaveOperationContract(_inspect),
        base: link,
      );
      final before = ServiceAssemblyPlan.resolve(old);
      final proposal = _migration.preview(
        old,
        linkId: before.calls.single.id,
        contractId: _inspect.id,
      );
      final after = ServiceAssemblyPlan.resolve(
        _codec.decode(_codec.encode(proposal.accept(old))),
      );
      expect(after.diagnostics.where((issue) => issue.blocking), isEmpty);
      final call = after.calls.single;
      expect(call.transport, transport);
      expect(
        call.direct!.listenerSettings,
        before.calls.single.direct!.listenerSettings,
      );
      expect(call.returnsDirectly, isTrue);
      expect(call.direct?.returnsDirectly, isTrue);
      expect(call.direct?.path, '/technical/inspect');
      expect(call.direct?.port, 41844);
      expect(call.direct?.timeoutMillis, 2500);
      expect(
        after.materialReferences.map(
          (key, value) => MapEntry(key, value.externalKey),
        ),
        before.materialReferences.map(
          (key, value) => MapEntry(key, value.externalKey),
        ),
      );
    });
  }

  for (final protocol in ['h2c', 'TLS']) {
    test('旧 gRPC $protocol 一元调用保留路径、安全配置和期限', () {
      final old = _legacyInterface(
        ArchitectureInterface.grpc,
        protocol,
        'Inspect',
      );
      final before = ServiceAssemblyPlan.resolve(old);
      final call = before.calls.single;
      final proposal = _migration.preview(
        old,
        linkId: call.id,
        contractId: _inspect.id,
      );
      final after = ServiceAssemblyPlan.resolve(
        _codec.decode(_codec.encode(proposal.accept(old))),
      );
      expect(after.diagnostics.where((issue) => issue.blocking), isEmpty);
      final result = after.calls.single;
      expect(result.transport, call.transport);
      expect(result.direct!.listenerSettings, call.direct!.listenerSettings);
      expect(result.direct!.path, '/technical.Legacy/Inspect');
      expect(result.direct!.method, 'Inspect');
      expect(result.direct!.timeoutMillis, 1250);
      expect(result.direct!.outboundAlias, 'inspect-client');
      expect(result.direct!.inboundAlias, 'inspect-server');
      expect(after.materialReferences.keys, before.materialReferences.keys);
    });
  }

  for (final protocol in ['HTTP', 'HTTPS']) {
    test('旧 $protocol GET 保留原路由', () {
      final old = _legacyInterface(ArchitectureInterface.http, protocol, 'GET');
      final original = _codec.encode(old);
      final call = ServiceAssemblyPlan.resolve(old).calls.single;
      expect(_migration.contractsFor(old, call), isEmpty);
      expect(
        () => _migration.preview(old, linkId: call.id, contractId: _inspect.id),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('旧 GET'),
          ),
        ),
      );
      expect(_codec.encode(old), original);
    });
  }
}
