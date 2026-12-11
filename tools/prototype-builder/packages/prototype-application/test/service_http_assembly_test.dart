import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  const interfaces = ArchitectureDependencyEditing();
  const design = ServiceDesignEditing();
  late BlueprintDocument empty;
  late ServiceCallLink previous;

  setUp(() {
    final initial = RuntimeStarter.distributed.create(const BlueprintDocument(
        project: ProjectSpec(id: 'http-test', name: 'HTTP')));
    previous = ServiceCallLink.read(initial.architecture.links.single)!;
    empty = const ServiceCallEditing().remove(initial, previous.id);
  });

  BlueprintDocument save(BlueprintDocument blueprint,
          {String? id,
          bool assemble = true,
          String method = 'GET',
          String path = '/v1/inspect',
          String protocol = 'HTTP',
          String listenAddress = '',
          String destination = '',
          int port = 18540,
          String inbound = '',
          String outbound = '',
          bool returnDirectly = false,
          String? source,
          String? target}) =>
      interfaces.saveInterface(blueprint,
          id: id,
          type: ArchitectureInterface.http,
          source: source ?? previous.source,
          target: target ?? previous.target,
          name: '只读查询',
          protocol: protocol,
          method: method,
          path: path,
          port: port,
          assemble: assemble,
          listenAddress: listenAddress,
          destination: destination,
          operation: 'inspect',
          outboundMaterial: outbound,
          inboundMaterial: inbound,
          returnDirectly: returnDirectly);

  test('旧 HTTP 规划只有显式选择运行后才装配，稳定 ID 和方向保留', () {
    final old = save(empty, assemble: false);
    final link = old.architecture.links.single;
    expect(ServiceCallLink.read(link), isNull);
    expect(
        ServiceAssemblyPlan.resolve(old).diagnostics,
        contains(predicate<Diagnostic>((issue) =>
            issue.code == ArchitectureInterface.diagnosticCode &&
            issue.relatedIds.contains(link.id))));
    final updated = save(old, id: link.id, outbound: 'api.source');
    final plan = ServiceAssemblyPlan.resolve(updated);
    expect(plan.diagnostics, isEmpty);
    final call = plan.httpCalls.single;
    expect((call.id, call.source, call.target),
        (link.id, previous.source, previous.target));
    expect(call.direct?.timeoutMillis, ServiceDirectRoute.defaultTimeoutMillis);
    expect(call.semantics, ServiceOperationSemantics.readOnly);
    expect(plan.requiredModules,
        allOf(contains('zero-rpc'), isNot(contains('zero-rpc-kafka'))));
    expect(plan.materialKey(ServiceMaterialReference.callKeys(call).first),
        'material.api.source');
    expect(plan.endpoints[call.target], isEmpty);
    final roundTrip =
        const BlueprintCodec().decode(const BlueprintCodec().encode(updated));
    expect(ServiceAssemblyPlan.resolve(roundTrip).valid, isTrue);
  });

  test('签名 HTTP 和外部 HTTPS 分配独立监听并定位同端口冲突', () {
    final direct = save(empty);
    final original = ServiceAssemblyPlan.resolve(direct);
    expect(original.directListenerKind(ServiceCallTransport.http), 'http');
    var mixed = const ModuleEditing().previewMigration(direct).upgraded!;
    final role = previous.target;
    mixed = design.configureEndpoint(mixed,
        roleId: role, transport: 'http', enabled: true, port: 18541,
        security: ServiceEndpointSecurity.tls);
    mixed = interfaces.add(mixed, ArchitectureDependency.externalClient);
    final client = mixed.architecture.components.last.id;
    const protocol = BlueprintObject(id: 'protocol.status', kind: 'protocol',
        name: 'Status', scope: ScopeKind.project, attributes: {
      'kind': OperationContract.kind, 'version': 1, 'operation': 'status',
      'semantics': 'readOnly', 'request': [],
      'response': [{'name': 'count', 'type': 'integer'}], 'errors': [],
    });
    for (final edit in [
      SaveOperationContract(protocol),
      AddArchitecturePort(ArchitecturePort(id: 'port.web.client', name: 'Client',
          ownerRef: client, direction: PortDirection.consume, contractRef: protocol.id)),
      AddArchitecturePort(ArchitecturePort(id: 'port.web.status', name: 'Status',
          ownerRef: role, direction: PortDirection.provide, contractRef: protocol.id,
          transportBindingRef: 'endpoint.$role.http')),
      const SaveArchitecturePortLink('link.web.status', name: 'Web status',
          sourcePortRef: 'port.web.client', targetPortRef: 'port.web.status',
          interaction: PortInteraction.requestResponse),
      ConfigurePortIngress('link.web.status', PortIngressBinding.listener,
          http: PortHttpIngressRoute('GET', '/v1/status')),
    ]) {
      mixed = const ArchitecturePortEditing().apply(mixed, edit, base: mixed);
    }
    final plan = ServiceAssemblyPlan.resolve(mixed);
    expect(plan.diagnostics, isEmpty);
    expect(plan.directListenerKind(ServiceCallTransport.http), 'httpRpc');
    expect(plan.ingress.single.transport, 'http');

    final overlap = design.configureEndpoint(mixed,
        roleId: role, transport: 'http', enabled: true, port: 18540,
        security: ServiceEndpointSecurity.tls);
    final rejected = ServiceAssemblyPlan.resolve(overlap);
    expect(rejected.valid, isFalse);
    expect(rejected.diagnostics.single.relatedIds,
        unorderedEquals([plan.httpCalls.single.id, 'endpoint.$role.http']));
  });

  test('Kafka 与直连显式互换，原 ID、方向及操作保留', () {
    const calls = ServiceCallEditing();
    final starter = RuntimeStarter.distributed.create(empty);
    final seed = ServiceCallLink.read(starter.architecture.links.single)!;
    final before = calls.update(starter, seed.id,
        source: seed.source,
        target: seed.target,
        operations: seed.operations,
        retryReadOnly: true,
        returnDirectly: true);
    final original = ServiceCallLink.read(before.architecture.links.single)!;
    final after = interfaces.saveInterface(before,
        id: original.id,
        type: ArchitectureInterface.http,
        source: original.source,
        target: original.target,
        name: original.name,
        protocol: 'HTTPS',
        method: 'POST',
        path: '/inspect',
        port: 18540,
        assemble: true,
        operation: original.operations.single,
        convertServiceCall: true);
    final plan = ServiceAssemblyPlan.resolve(after);
    expect(plan.diagnostics, isEmpty);
    final direct = plan.httpCalls.single;
    expect([direct.id, direct.source, direct.target, direct.name],
        [original.id, original.source, original.target, original.name]);
    expect(direct.object.scope, ScopeKind.project);
    expect(direct.object.scopeRef, isNull);
    expect(direct.object.refs, [original.source, original.target]);
    expect(direct.operations, original.operations);
    expect(direct.returnsDirectly, isTrue);
    expect(direct.retryReadOnly, isFalse);
    expect(after.architecture.components, isEmpty);
    expect(plan.requiredModules, isNot(contains('zero-rpc-kafka')));

    final back = calls.update(after, direct.id,
        source: direct.source,
        target: direct.target,
        operations: direct.operations,
        transport: ServiceCallTransport.kafka,
        convertDirectInterface: true);
    final returned = ServiceAssemblyPlan.resolve(back);
    expect(returned.diagnostics, isEmpty);
    final kafka = returned.calls.single;
    expect(kafka.id, original.id);
    expect(kafka.operations, original.operations);
    expect(kafka.returnsDirectly, isTrue);
    expect(kafka.object.scopeRef, original.source);
    expect(kafka.object.attributes, isNot(contains('path')));
    expect(kafka.brokerRef, back.architecture.components.single.id);
    expect(returned.requiredModules, contains('zero-rpc-kafka'));
    expect(before.architecture.links.single.toJson(), original.object.toJson());
  });

  test('原位转换保护多操作和状态绑定，保留其他关系引用的 Kafka', () {
    const calls = ServiceCallEditing();
    final starter = RuntimeStarter.distributed.create(empty);
    final original = ServiceCallLink.read(starter.architecture.links.single)!;
    BlueprintDocument convert(BlueprintDocument blueprint,
            {bool enabled = true, bool explicit = true}) =>
        interfaces.saveInterface(blueprint,
            id: original.id,
            type: ArchitectureInterface.grpc,
            source: original.source,
            target: original.target,
            name: original.name,
            protocol: 'h2c',
            method: 'Inspect',
            service: 'game.v1.Inspection',
            port: 18541,
            operation: 'inspect',
            assemble: enabled,
            convertServiceCall: explicit);
    final failure = throwsA(isA<ProjectGenerationException>());
    expect(() => convert(starter, explicit: false), failure);
    expect(() => convert(starter, enabled: false), failure);
    final multiple = calls.update(starter, original.id,
        source: original.source,
        target: original.target,
        operations: ['inspect', 'lookup']);
    expect(() => convert(multiple), failure);
    final state = calls.update(starter, original.id,
        source: original.source,
        target: original.target,
        operations: ['receipt'],
        stateDomainRef: 'domain.state');
    expect(() => convert(state), failure);
    final other = calls.add(starter,
        source: original.source,
        target: original.target,
        operations: ['lookup'],
        semantics: ServiceOperationSemantics.readOnly,
        transport: ServiceCallTransport.kafka);
    final converted = convert(other);
    expect(ServiceAssemblyPlan.resolve(converted).diagnostics, isEmpty);
    expect(converted.architecture.components.single.id, original.brokerRef);
    expect(converted.architecture.links.last.toJson(),
        other.architecture.links.last.toJson());
    expect(converted.architecture.links.first.id, original.id);
  });

  test('同一监听支持多条方法路径，重复路由或不一致端口定位两条关系', () {
    final first = save(empty);
    expect(
        ServiceAssemblyPlan.resolve(save(first, method: 'POST')).valid, isTrue);
    final duplicate = save(first);
    final changedPort = save(first, method: 'POST', port: 18541);
    for (final candidate in [duplicate, changedPort]) {
      final plan = ServiceAssemblyPlan.resolve(candidate);
      expect(plan.valid, isFalse);
      final issue = plan.diagnostics.single;
      expect(issue.code, ServiceCallLink.diagnosticCode);
      expect(issue.relatedIds,
          candidate.architecture.links.map((link) => link.id));
      expect(
          issue.explanation,
          candidate == duplicate
              ? contains('GET /v1/inspect')
              : allOf(contains('端口（18540 / 18541）'), isNot(contains('监听地址'))));
    }
  });

  test('等价 IPv6 写法共用 HTTPS 监听，蓝图保留地址输入', () {
    const compact = '2001:db8::ab';
    const expanded = '2001:0DB8:0000:0000:0000:0000:0000:00AB';
    final first = save(empty,
        protocol: 'HTTPS', listenAddress: compact, destination: compact);
    final mixed = save(first,
        method: 'POST',
        protocol: 'HTTPS',
        listenAddress: expanded,
        destination: expanded);
    final plan = ServiceAssemblyPlan.resolve(mixed);
    expect(plan.diagnostics, isEmpty);
    expect(plan.httpCalls, hasLength(2));
    expect(
        plan.httpCalls.map((call) => call.direct!.listenerSettings),
        everyElement(
            (port: 18540, listenAddress: compact, destination: compact)));
    expect(mixed.architecture.links.last.attributes['listenAddress'], expanded);
    expect(mixed.architecture.links.last.attributes['destination'],
        expanded.toLowerCase());
  });

  test('IPv6 规范写法保留通配地址族，实际不同的监听或目标仍阻断', () {
    const target = '2001:db8::ab';
    final first = save(empty,
        protocol: 'HTTPS', listenAddress: '0.0.0.0', destination: target);
    final different = save(first,
        method: 'POST',
        protocol: 'HTTPS',
        listenAddress: '0:0:0:0:0:0:0:0',
        destination: '2001:db8::cd');
    final issue = ServiceAssemblyPlan.resolve(different).diagnostics.single;
    expect(
        issue.relatedIds, different.architecture.links.map((link) => link.id));
    expect(
        issue.explanation,
        allOf(
            contains('0.0.0.0 / ::'), contains('2001:db8::ab / 2001:db8::cd')));
  });

  test('直连 IPv6 采用最长零段，等长取首段，映射地址保留地址族', () {
    for (final (host, expected) in [
      ('2001:0DB8:0:0:1:0:0:1', '2001:db8::1:0:0:1'),
      ('2001:0DB8:0:0:1:0:0:0', '2001:db8:0:0:1::'),
      ('2001:0DB8::1:1:1:1:1', '2001:db8:0:1:1:1:1:1'),
      ('0:0:0:0:0:0:0:1', '::1'),
      ('0:0:0:0:0:FFFF:C000:0201', '::ffff:192.0.2.1'),
    ]) {
      final link =
          save(empty, protocol: 'HTTPS', listenAddress: host, destination: host)
              .architecture
              .links
              .single;
      final route = ServiceDirectRoute.read(link);
      expect((route.listenAddress, route.destination), (expected, expected),
          reason: host);
    }
  });

  test('交叠冲突各自归组，端口只关联实际占用的关系和入口', () {
    BlueprintDocument https(BlueprintDocument b, String address, String host,
            int port, String method) =>
        save(b,
            protocol: 'HTTPS',
            listenAddress: address,
            destination: host,
            port: port,
            method: method);
    var draft = https(empty, '192.0.2.41', 'node-b.example', 18540, 'GET');
    draft = https(draft, '192.0.2.42', 'node-c.example', 18541, 'GET');
    draft = https(draft, '192.0.2.41', 'node-b.example', 18540, 'POST');
    draft = interfaces.saveInterface(draft,
        type: ArchitectureInterface.grpc,
        source: previous.source,
        target: previous.target,
        name: 'RPC',
        protocol: 'TLS',
        method: 'Inspect',
        service: 'game.v1.Inspection',
        port: 18540,
        listenAddress: '192.0.2.41',
        destination: 'node-b.example',
        assemble: true,
        operation: 'inspect');
    final input = design.configureEndpoint(draft,
        roleId: previous.source,
        transport: 'tcp',
        enabled: true,
        port: 18540,
        security: ServiceEndpointSecurity.tls,
        host: '192.0.2.41');
    final [first, second, third, grpc] =
        input.architecture.links.map((e) => e.id).toList();
    final endpoint = input.architecture.endpoints.single.id;
    final issues = ServiceAssemblyPlan.resolve(input).diagnostics;
    expect(issues, hasLength(3));
    final shared = issues.singleWhere((d) => d.explanation.contains('共用监听'));
    expect(shared.relatedIds, [first, second, third]);
    expect(
        shared.explanation,
        allOf(
            contains('监听地址（192.0.2.41 / 192.0.2.42）'),
            contains('端口（18540 / 18541）'),
            contains('调用目标（node-b.example / node-c.example）')));
    final duplicate =
        issues.singleWhere((d) => d.explanation.contains('GET /v1/inspect'));
    expect(duplicate.relatedIds, [first, second]);
    expect(duplicate.path, shared.path);
    final port = issues.singleWhere(
        (d) => d.explanation.contains('直连监听与 TCP/WebSocket 入口在端口 18540'));
    expect(port.relatedIds, [first, third, grpc, endpoint]);

    final directOnly = ServiceAssemblyPlan.resolve(draft).diagnostics;
    final directPort = directOnly
        .singleWhere((d) => d.explanation.contains('多个直连监听在端口 18540'));
    expect(directPort.relatedIds, [first, third, grpc]);
  });

  test('相同端口可在不同接收地址使用，等价 IPv6 仍冲突', () {
    final outbound = save(empty,
        protocol: 'HTTPS',
        listenAddress: '2001:db8::41',
        destination: 'node-b.example',
        returnDirectly: true);
    BlueprintDocument reverse(String address) => save(outbound,
        protocol: 'HTTPS',
        source: previous.target,
        target: previous.source,
        listenAddress: address,
        destination: 'node-a.example');
    for (final address in ['2001:db8::42', '192.0.2.42']) {
      final plan = ServiceAssemblyPlan.resolve(reverse(address));
      expect(plan.diagnostics, isEmpty);
      expect(plan.httpCalls.map((call) => call.direct!.listenAddress),
          ['2001:db8::41', address]);
    }
    final equivalent = reverse('2001:0DB8:0:0:0:0:0:0041');
    final issue = ServiceAssemblyPlan.resolve(equivalent).diagnostics.single;
    expect(issue.explanation, contains('端口 18540 的监听地址重叠'));
    expect(
        issue.relatedIds, equivalent.architecture.links.map((link) => link.id));
  });

  test('映射 IPv4、localhost 与通配只关联覆盖的监听，动态端口不占用', () {
    final routes = save(
        save(empty,
            protocol: 'HTTPS',
            listenAddress: '192.0.2.41',
            destination: 'node-b.example'),
        protocol: 'HTTP');
    final [https, http] =
        routes.architecture.links.map((link) => link.id).toList();
    BlueprintDocument ingress(
            BlueprintDocument b, String role, String transport, String address,
            {int port = 18540}) =>
        design.configureEndpoint(b,
            roleId: role,
            transport: transport,
            enabled: true,
            security: ServiceEndpointSecurity.tls,
            host: address,
            port: port);
    var bindings = ingress(routes, previous.source, 'tcp', '::ffff:c000:229');
    final mapped = bindings.architecture.endpoints.single.id;
    bindings = ingress(bindings, previous.source, 'websocket', '::1');
    final ipv6 = bindings.architecture.endpoints.last.id;
    final specific = ServiceAssemblyPlan.resolve(bindings).diagnostics.single;
    expect(specific.relatedIds, [https, mapped]);
    expect(specific.explanation,
        allOf(contains('::ffff:c000:229'), contains('192.0.2.41')));

    final local = ingress(bindings, previous.target, 'tcp', 'localhost');
    final alias = local.architecture.endpoints.last.id;
    final localIssues = ServiceAssemblyPlan.resolve(local).diagnostics;
    expect(
        localIssues.map((issue) => issue.relatedIds),
        unorderedEquals([
          [https, mapped],
          [http, ipv6, alias]
        ]));
    for (final wildcard in ['0.0.0.0', '::', '::ffff:0.0.0.0']) {
      final broad = ingress(bindings, previous.target, 'tcp', wildcard);
      final issue = ServiceAssemblyPlan.resolve(broad).diagnostics.single;
      expect(issue.relatedIds,
          unorderedEquals([https, http, mapped, ipv6, alias]));
      expect(issue.explanation, contains('端口 18540 的监听地址重叠'));
    }
    final dynamic = ingress(bindings, previous.target, 'tcp', '::', port: 0);
    expect(ServiceAssemblyPlan.resolve(dynamic).diagnostics.single.relatedIds,
        [https, mapped]);
  });

  test('路由安全、材料冲突和端口冲突由共享准入约束', () {
    for (final path in ['/v1/{id}', '/v1/../x', '/v1/%2f', '/v1?x=1']) {
      expect(
          () => save(empty, path: path),
          throwsA(anyOf(
              isA<FormatException>(), isA<ProjectGenerationException>())));
    }
    expect(() => save(empty, method: 'PUT'), throwsFormatException);
    final aliased = save(empty, inbound: 'same', outbound: 'same');
    final id = aliased.architecture.links.single.id;
    expect(
        ServiceAssemblyPlan.resolve(aliased).diagnostics,
        contains(predicate<Diagnostic>((issue) =>
            issue.code == 'SERVICE-MATERIAL-01' &&
            issue.relatedIds.contains(id))));
    final conflictingPort = design.configureEndpoint(save(empty),
        roleId: previous.source,
        transport: 'tcp',
        enabled: true,
        host: '127.0.0.1',
        port: 18540);
    expect(
        ServiceAssemblyPlan.resolve(conflictingPort).diagnostics,
        contains(predicate<Diagnostic>(
            (issue) => issue.explanation.contains('端口 18540 的监听地址重叠'))));
  });

  test('gRPC h2c 和 TLS 分别装配一元调用，并与 HTTP 区分监听', () {
    final http = save(empty);
    BlueprintDocument grpc(String protocol, String mode, int port,
            {String listenAddress = ''}) =>
        interfaces.saveInterface(http,
            type: ArchitectureInterface.grpc,
            source: previous.source,
            target: previous.target,
            name: '查询配置',
            protocol: protocol,
            method: 'Inspect',
            service: 'game.v1.InspectionService',
            rpcMode: mode,
            port: port,
            listenAddress: listenAddress,
            assemble: true,
            operation: 'inspect');
    final encrypted = ServiceAssemblyPlan.resolve(
        grpc('TLS', 'unary', 18540, listenAddress: '192.0.2.41'));
    expect(encrypted.diagnostics, isEmpty);
    expect(encrypted.grpcCalls.single.transport, ServiceCallTransport.grpcTls);
    expect(
        encrypted.contracts
            .singleWhere((c) =>
                c.id == 'contract.serviceCall.${encrypted.grpcCalls.single.id}')
            .failurePolicy['routing'],
        'fixed-tls-grpcTls-route');
    expect(() => grpc('TLS', 'serverStreaming', 18541), throwsFormatException);
    expect(() => grpc('h2c', 'serverStreaming', 18541), throwsFormatException);
    expect(ServiceAssemblyPlan.resolve(grpc('h2c', 'unary', 18540)).valid,
        isFalse);
    final plan = ServiceAssemblyPlan.resolve(grpc('h2c', 'unary', 18541));
    expect(plan.diagnostics, isEmpty);
    expect(plan.grpcCalls.single.direct?.path,
        '/game.v1.InspectionService/Inspect');
    expect(plan.httpCalls, hasLength(1));
    expect(
        plan.contracts
            .where((c) => c.id.startsWith('contract.serviceCall.'))
            .map((c) => c.failurePolicy['routing']),
        unorderedEquals(
            ['fixed-loopback-http-route', 'fixed-loopback-grpc-route']));
  });

  test('HTTPS 有独立监听与每个目标的信任材料，关系共享接收设置', () {
    final plain = save(empty);
    final encrypted = save(plain,
        protocol: 'HTTPS',
        port: 18541,
        listenAddress: '192.0.2.41',
        destination: 'Node-B.Example');
    final plan = ServiceAssemblyPlan.resolve(encrypted);
    expect(plan.diagnostics, isEmpty);
    final https = plan.httpCalls.last;
    expect(https.transport, ServiceCallTransport.https);
    expect(https.direct!.destination, 'node-b.example');
    expect(https.direct!.listenAddress, '192.0.2.41');
    expect(https.direct!.crossNode, isTrue);
    expect(
        plan.contracts
            .singleWhere((c) => c.id == 'contract.serviceCall.${https.id}')
            .failurePolicy['routing'],
        'fixed-tls-https-route');
    expect(
        ServiceMaterialReference.callKeys(https),
        containsAll([
          '${https.source}.https.trust.${https.target}.certificateFile',
          '${https.target}.https.tls.keyStoreFile',
          '${https.target}.https.tls.passwordFile',
        ]));
    final conflict = save(encrypted,
        protocol: 'HTTPS',
        method: 'POST',
        port: 18541,
        listenAddress: '192.0.2.41',
        destination: 'node-c.example');
    final affected = ServiceAssemblyPlan.resolve(conflict)
        .diagnostics
        .where((issue) => issue.code == ServiceCallLink.diagnosticCode)
        .expand((issue) => issue.relatedIds);
    expect(affected,
        unorderedEquals([https.id, conflict.architecture.links.last.id]));
  });

  test('HTTP 与 gRPC 反向各自运行，平行的可继续调用仍参加循环诊断', () {
    final http = interfaces.saveInterface(empty,
        type: ArchitectureInterface.http,
        source: previous.source,
        target: previous.target,
        name: '读取目录',
        protocol: 'HTTP',
        method: 'GET',
        path: '/catalog',
        port: 18540,
        assemble: true,
        operation: 'inspect',
        returnDirectly: true);
    final grpc = interfaces.saveInterface(http,
        type: ArchitectureInterface.grpc,
        source: previous.target,
        target: previous.source,
        name: '读取状态',
        protocol: 'h2c',
        method: 'Inspect',
        service: 'game.v1.Status',
        port: 18541,
        assemble: true,
        operation: 'inspect');
    final allowed = ServiceAssemblyPlan.resolve(grpc);
    expect(allowed.diagnostics, isEmpty);
    expect(allowed.httpCalls.single.returnsDirectly, isTrue);
    final parallel = save(grpc, method: 'POST');
    final loop = ServiceAssemblyPlan.resolve(parallel)
        .diagnostics
        .where((diagnostic) => diagnostic.explanation.contains('参与服务调用循环'));
    expect(
        loop.expand((diagnostic) => diagnostic.relatedIds),
        unorderedEquals([
          grpc.architecture.links.last.id,
          parallel.architecture.links.last.id,
        ]));
  });

  test('显式同步只替换已启用的同协议监听字段，保留独立关系', () {
    final http = save(empty);
    final first = save(http,
        protocol: 'HTTPS',
        port: 18541,
        path: '/catalog',
        listenAddress: '192.0.2.41',
        destination: 'old.example');
    final second = save(first,
        protocol: 'HTTPS',
        method: 'POST',
        port: 18541,
        inbound: 'own-key',
        listenAddress: '192.0.2.41',
        destination: 'old.example');
    final base = save(second,
        protocol: 'HTTPS', assemble: false, port: 18542, path: '/plan');
    final links = base.architecture.links;
    final changed = interfaces.saveInterface(base,
        id: links[1].id,
        type: ArchitectureInterface.http,
        source: previous.source,
        target: previous.target,
        name: links[1].name,
        protocol: 'HTTPS',
        method: 'GET',
        path: '/catalog',
        port: 18543,
        listenAddress: '192.0.2.42',
        destination: 'new.example',
        operation: 'inspect',
        assemble: true,
        synchronizeListener: true);
    final edited = changed.architecture.links;
    expect(edited.map((link) => link.id), links.map((link) => link.id));
    expect(edited.first.toJson(), links.first.toJson());
    expect(edited.last.toJson(), links.last.toJson());
    expect(ServiceDirectRoute.read(edited[1]).listenerSettings,
        ServiceDirectRoute.read(edited[2]).listenerSettings);
    expect(edited[2].attributes, {
      ...links[2].attributes,
      'port': 18543,
      'listenAddress': '192.0.2.42',
      'destination': 'new.example',
    });
    expect(ServiceDirectRoute.read(links[2]).port, 18541);
  });

  test('多节点部署要求加密且目标与监听均在回环外', () {
    BlueprintDocument multi(BlueprintDocument blueprint) {
      final boundary = RuntimeBoundary.read(blueprint.extensions)!;
      return BlueprintDocument.fromJson({
        ...blueprint.toJson(),
        'extensions': {
          ...blueprint.extensions,
          RuntimeBoundary.extensionKey: boundary
              .copyWith(deployment: ServerDeployment.multipleNodes)
              .toJson(),
        },
      });
    }

    final https = save(empty,
        protocol: 'HTTPS', listenAddress: '::', destination: '2001:db8::41');
    expect(
        ServiceAssemblyPlan.resolve(https).nonLoopbackDirectAddresses, isEmpty);
    final withoutNodeIds = ServiceAssemblyPlan.resolve(multi(https));
    expect(withoutNodeIds.diagnostics, isEmpty);
    expect(withoutNodeIds.nonLoopbackDirectAddresses, {
      '${previous.target}.https.listenAddress',
      '${previous.target}.https.destination',
    });
    for (final target in [
      'localhost',
      '127.0.0.2',
      '::ffff:127.0.0.2',
      'a.localhost'
    ]) {
      final loopback = save(empty,
          protocol: 'HTTPS', listenAddress: '192.0.2.41', destination: target);
      expect(ServiceAssemblyPlan.resolve(multi(loopback)).valid, isFalse);
    }
    final mixed = save(https, method: 'POST', port: 18543);
    expect(ServiceAssemblyPlan.resolve(multi(mixed)).valid, isFalse);
    for (final target in [
      'https://node-b',
      '0.0.0.0',
      '::',
      '::ffff:0.0.0.0'
    ]) {
      expect(() => save(empty, protocol: 'HTTPS', destination: target),
          throwsA(isA<ProjectGenerationException>()));
    }
  });

  test('明确两个部署节点后，通配同端口可共存，回环只用于同节点', () {
    var candidate = save(empty,
        protocol: 'HTTPS',
        listenAddress: '0.0.0.0',
        destination: 'worker.test',
        returnDirectly: true);
    candidate = interfaces.saveInterface(candidate,
        type: ArchitectureInterface.grpc,
        source: previous.target,
        target: previous.source,
        name: '反向查询',
        protocol: 'TLS',
        method: 'Inspect',
        service: 'game.v1.Inspection',
        port: 18540,
        assemble: true,
        operation: 'inspect',
        listenAddress: '::',
        destination: 'edge.test',
        returnDirectly: true);
    const peer = 'role.mirror';
    candidate = design.save(
        candidate,
        ServiceDesign(
          role: const BlueprintObject(
              id: peer, kind: 'role', name: '同机查询', scope: ScopeKind.role),
          location: ServiceRuntimeLocation.server,
          features: [],
        ));
    candidate = design.placeInProcess(candidate,
        roleId: peer, processId: 'process.mirror');
    candidate = save(candidate, target: peer, port: 18541);
    final legacy = BlueprintDocument.fromJson({
      ...candidate.toJson(),
      'extensions': {
        ...candidate.extensions,
        RuntimeBoundary.extensionKey:
            RuntimeBoundary.read(candidate.extensions)!
                .copyWith(deployment: ServerDeployment.multipleNodes)
                .toJson(),
      },
    });
    final [https, grpc, local] =
        legacy.architecture.links.map((link) => link.id).toList();
    final before = ServiceAssemblyPlan.resolve(legacy);
    expect(before.diagnostics.any((issue) => issue.relatedIds.contains(local)),
        isTrue);
    expect(before.diagnostics.any((issue) => issue.relatedIds.length == 2),
        isTrue);

    final main = before.processFor(previous.source)!;
    final worker = before.processFor(previous.target)!;
    final partial =
        design.setProcessNode(legacy, processId: main, nodeId: 'edge-a');
    expect(
        ServiceAssemblyPlan.resolve(partial)
            .diagnostics
            .where((issue) =>
                issue.code == ServiceAssemblyPlan.processNodeDiagnosticCode)
            .map((issue) => issue.relatedIds.single),
        unorderedEquals([worker, 'process.mirror']));
    final complete = design.setProcessNode(
      design.setProcessNode(partial, processId: worker, nodeId: 'worker-b'),
      processId: 'process.mirror',
      nodeId: 'EDGE-A',
    );
    final resolved = ServiceAssemblyPlan.resolve(complete);
    expect(resolved.diagnostics, isEmpty);
    expect(resolved.nodeFor(previous.source), 'edge-a');
    expect(resolved.nodeFor(previous.target), 'worker-b');
    expect(resolved.nodeFor(peer), 'edge-a');
    expect(resolved.calls.map((call) => call.id), [https, grpc, local]);
    final shared = interfaces.saveInterface(complete,
        type: ArchitectureInterface.grpc,
        source: peer,
        target: previous.source,
        name: '同节点共享接收端',
        protocol: 'TLS',
        method: 'InspectPeer',
        service: 'game.v1.Inspection',
        port: 18540,
        assemble: true,
        operation: 'inspect',
        listenAddress: '::',
        destination: 'edge.test',
        returnDirectly: true);
    final withLocalTls = save(shared,
        target: peer,
        protocol: 'HTTPS',
        listenAddress: '::1',
        destination: '::1',
        port: 18542,
        returnDirectly: true);
    final mixture = ServiceAssemblyPlan.resolve(withLocalTls);
    expect(mixture.diagnostics, isEmpty);
    expect(mixture.calls.map(mixture.requiresNonLoopback),
        [true, true, false, true, false]);
    expect(mixture.nonLoopbackDirectAddresses, {
      '${previous.target}.https.listenAddress',
      '${previous.target}.https.destination',
      '${previous.source}.grpcTls.listenAddress',
      '${previous.source}.grpcTls.destination',
    });

    final overlap = design.configureEndpoint(complete,
        roleId: peer, transport: 'tcp', enabled: true, port: 18540);
    final issue = ServiceAssemblyPlan.resolve(overlap).diagnostics.single;
    expect(issue.relatedIds, [grpc, overlap.architecture.endpoints.last.id]);
    expect(issue.explanation, contains('部署节点 edge-a'));

    final remotePeer = design.setProcessNode(complete,
        processId: 'process.mirror', nodeId: 'worker-b');
    final denial = ServiceAssemblyPlan.resolve(remotePeer).diagnostics.single;
    expect(denial.relatedIds, [local]);
    expect(denial.explanation, contains('HTTPS 或 gRPC TLS'));
    final same =
        design.setProcessNode(complete, processId: worker, nodeId: 'EDGE-a');
    expect(
        ServiceAssemblyPlan.resolve(same).diagnostics.any((issue) =>
            issue.code == ServiceAssemblyPlan.processNodeDiagnosticCode &&
            issue.explanation.contains('至少两个不同')),
        isTrue);
  });
}
