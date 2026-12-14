part of 'service_assembly_plan.dart';

/// 共享解析器中的部署、通信和监听检查。进程归属先于通信解析。
extension _AssemblyNetwork on _AssemblyResolver {
  /// 返回监听是否可以按已确认的部署节点分开校验。
  bool _validateDeployment(RuntimeBoundary boundary) {
    if (!services.any((service) => service.remote)) return false;
    if (boundary.deployment == ServerDeployment.none) {
      reject('extensions.runtimeBoundary.deployment', '远端服务需要明确的进程部署边界。');
      return false;
    }
    final nodes = processNodes.values.toSet();
    if (boundary.deployment != ServerDeployment.multipleNodes) {
      if (nodes.length > 1) {
        reject('extensions.runtimeBoundary.deployment',
            '当前运行边界只使用一台机器。请统一进程的部署节点，或选择“多台机器”。',
            code: ServiceAssemblyPlan.processNodeDiagnosticCode,
            relatedIds: processNodes.keys.toList());
      }
      return false;
    }
    final hasPlacement = processes.values.any(
        (process) => process.attributes.containsKey(serviceProcessNodeField));
    final allPlaced = hasPlacement && processNodes.length == processes.length;
    if (hasPlacement && !allPlaced) {
      for (final process in processes.values.where((process) =>
          !process.attributes.containsKey(serviceProcessNodeField))) {
        reject(
            'architecture.deployments.${process.id}.$serviceProcessNodeField',
            '请为“${process.name}”选择部署节点，完成后按各节点检查监听端口。',
            code: ServiceAssemblyPlan.processNodeDiagnosticCode,
            relatedIds: [process.id]);
      }
    }
    if (allPlaced && nodes.length < 2) {
      reject('extensions.runtimeBoundary.deployment',
          '“多台机器”需要至少两个不同的部署节点，请核对进程归属或调整运行边界。',
          code: ServiceAssemblyPlan.processNodeDiagnosticCode,
          relatedIds: processNodes.keys.toList());
    } else if ((!hasPlacement || allPlaced) &&
        (processes.length < 2 ||
            !calls.any((call) =>
                call.direct?.crossNode == true && !_onSameNode(call)))) {
      reject('extensions.runtimeBoundary.deployment',
          '多节点装配需要至少两个进程和一条跨节点 TLS 直连，明确监听地址和调用目标。');
    }
    if (stateDomains.isNotEmpty) {
      reject(
          'extensions.runtimeBoundary.deployment', '多节点静态直连暂未装配持久状态域的跨节点路由。');
    }
    for (final call in calls
        .where((call) => call.transport != ServiceCallTransport.inProcess)) {
      final route = call.direct;
      if (route != null) {
        if (_onSameNode(call)) continue;
        nonLoopbackDirectAddresses
            .addAll(route.addressProperties(call.target).keys);
        if (route.crossNode) continue;
      }
      reject(
          'architecture.links.${call.id}',
          route == null
              ? '多台机器的运行装配使用同进程调用或 HTTP/gRPC 直连，请调整传输方式。'
              : '跨节点或归属未确认的调用需要 HTTPS 或 gRPC TLS，并配置非回环的监听地址及调用目标。',
          code: ServiceCallLink.diagnosticCode,
          relatedIds: [call.id]);
    }
    return allPlaced && nodes.length > 1;
  }

  String? _nodeFor(String serviceId) =>
      processNodes[processByService[serviceId]];

  bool _onSameNode(ServiceCallLink call) {
    final source = _nodeFor(call.source);
    return source != null && source == _nodeFor(call.target);
  }

  void _ports({required bool separateNodes}) {
    final listeners = _FixedTcpListeners();
    final datagrams = _FixedTcpListeners(udp: true);
    for (final entry in endpoints.entries) {
      final transports = <String>{};
      for (final endpoint in entry.value) {
        final attrs = endpoint.attributes;
        _fields('architecture.endpoints.${endpoint.id}', attrs,
            {'ownerRef', 'transport', 'bind', 'security'});
        final bind = attrs['bind'];
        final transport = attrs['transport'];
        if (!{'tcp', 'websocket', 'kcp', 'http'}.contains(transport) ||
            !transports.add('$transport') ||
            bind is! Map ||
            bind['transport'] != transport ||
            bind['address'] is! String ||
            bind['port'] is! int ||
            bind['port'] < 0 ||
            bind['port'] > 65535) {
          reject('architecture.endpoints.${endpoint.id}',
              '入口需要不重复的 TCP/WebSocket/KCP/HTTP、明确地址和 0–65535 端口，0 表示系统分配临时端口。');
          continue;
        }
        final address = bind['address'] as String;
        try {
          final security = ServiceEndpointSecurity.read(endpoint);
          if (transport == 'kcp') {
            final dataPort = bind.containsKey('dataPort') ? bind['dataPort'] : 0;
            if (security != ServiceEndpointSecurity.tls ||
                !ServiceEndpointSecurity.discoverableAddress(address) ||
                dataPort is! int || dataPort < 0 || dataPort > 65535) {
              reject('architecture.endpoints.${endpoint.id}',
                  'KCP 需要 TLS 控制连接、可发布的具体监听 IP 和 0–65535 的 UDP 数据端口。');
              continue;
            }
            final connections = configurations[entry.key]?.values['runtime.network.maxConnections']?.value;
            if (connections is int && connections > 65536) {
              reject('architecture.endpoints.${endpoint.id}',
                  'KCP 的实际会话容量上限为 65536，请调低职责的网络连接上限。');
              continue;
            }
            if (!ingress.any((route) => route.endpoint.id == endpoint.id)) {
              reject('architecture.endpoints.${endpoint.id}',
                  'KCP 需要至少一条已绑定的类型化客户端入口关系。');
              continue;
            }
            datagrams.reserve(dataPort, address, (entry.key, 'kcp'), endpoint.id,
                node: separateNodes ? _nodeFor(entry.key) : null);
            modules.add('zero-net-kcp');
          } else if (bind.containsKey('dataPort')) {
            reject('architecture.endpoints.${endpoint.id}',
                'UDP 数据端口仅用于 KCP。');
            continue;
          }
          if (transport == 'http' && !ingress.any((route) => route.endpoint.id == endpoint.id)) {
            reject('architecture.endpoints.${endpoint.id}',
                'HTTP 监听需要至少一条已绑定的类型化客户端入口关系。');
            continue;
          }
          if (!security.acceptsAddress(address)) {
            reject(
                'architecture.endpoints.${endpoint.id}',
                security == ServiceEndpointSecurity.plaintext
                    ? '明文入口只允许本机回环地址；跨机器接入请选择TLS加密。'
                    : 'TLS监听地址需要明确的IPv4、IPv6或localhost，不使用URL、域名或区域标识。');
            continue;
          }
        } on FormatException catch (error) {
          reject('architecture.endpoints.${endpoint.id}', error.message);
          continue;
        }
        listeners.reserve(bind['port'] as int, address,
            (entry.key, transport as String), endpoint.id,
            node: separateNodes ? _nodeFor(entry.key) : null);
      }
    }
    final webIngress = ingress.any((route) => route.transport == 'http');
    for (final call in calls) {
      final route = call.direct;
      if (route == null) continue;
      listeners.reserve(route.port, route.listenAddress,
          (call.target, ServiceAssemblyPlan._directListenerKind(call.transport, webIngress)), call.id,
          node: separateNodes ? _nodeFor(call.target) : null, direct: true);
    }
    for (final module in localMetricsModules) {
      if (module.observation case final route?) {
        listeners.reserve(route.port, ServiceMetricObservationPlan.address,
            (route.service, 'metrics:${route.module}'), route.link.object.id,
            node: separateNodes ? _nodeFor(route.service) : null, direct: true);
      }
    }
    diagnostics.addAll(listeners.conflicts());
    diagnostics.addAll(datagrams.conflicts());
  }

  void _resolveProcessPlacement() {
    for (final process in processes.values) {
      if (process.attributes.containsKey(serviceProcessEnvironmentField) &&
          (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion ||
              ServiceProcessEnvironment.forProcess(blueprint.architecture, process) == null)) {
        reject(
          'architecture.deployments.${process.id}.$serviceProcessEnvironmentField',
          '运行环境引用需要 schema 2.0.0 及唯一、已接通的环境对象。',
          code: 'SERVICE-CONFIG-01',
          relatedIds: [process.id],
        );
      }
      try {
        final node = serviceProcessNodeId(process);
        if (node != null) processNodes[process.id] = node;
      } on FormatException catch (failure) {
        reject(
            'architecture.deployments.${process.id}.$serviceProcessNodeField',
            failure.message,
            code: ServiceAssemblyPlan.processNodeDiagnosticCode,
            relatedIds: [process.id]);
      }
      for (final id
          in (process.attributes['roleRefs'] as List).cast<String>()) {
        processByService.update(id, (_) => null, ifAbsent: () => process.id);
      }
    }
  }

  (Set<String>, Set<String>) _resolveCommunication(ArchitectureBlueprint architecture, Set<String> consumed) {
    messages.addAll(ServiceMessagePlan.resolve(
        blueprint, services, processByService, diagnostics));
    consumed.addAll(messages.map((route) => route.contract.id));
    final callPlan = ServiceCallPlan.resolve(
        architecture, services, processes, processByService);
    calls.addAll(callPlan.calls);
    for (final call in calls.where((call) => call.discoverTarget)) {
      final source = nacosPublications[call.source]?.target;
      final target = nacosPublications[call.target]?.target;
      if (source?.group != target?.group || source != null && target != null &&
          (source.serverAddr != target.serverAddr || source.namespace != target.namespace || source.tls != target.tls)) {
        reject('architecture.links.${call.id}',
            '通过 Nacos 发现目标的调用需要两端选择相同的地址、命名空间、服务分组和传输方式。',
            code: 'SERVICE-NACOS-PUBLICATION-01',
            relatedIds: [call.id, call.source, call.target]);
      }
    }
    nacosDirectDirectories = NacosDirectDirectoryPlan.resolve(
        architecture, calls, services, diagnostics);
    if (nacosDirectDirectories.isNotEmpty) {
      modules.add('zero-discovery-nacos');
      consumed.addAll(nacosDirectDirectories.values.map((directory) => directory.id));
    }
    statelessReplicas = StatelessReplicaAssembly.resolve(
        blueprint, processes, processByService, services, endpoints, calls,
        messages, configurations, diagnostics);
    leaseDirectories = LeaseDirectoryPlan.resolve(
        architecture, calls, services, processByService,
        nacosDirectDirectories.keys.toSet(), statelessReplicas, diagnostics);
    if (leaseDirectories.isNotEmpty) {
      modules.add('zero-discovery');
      consumed.addAll(leaseDirectories.map((directory) => directory.id));
    }
    consumed.addAll(statelessReplicas.map((item) => item.group.id));
    final localCalls = _localCallServices(services, calls, messages);
    if (localCalls.isNotEmpty) modules.add('zero-runtime-bootstrap');
    final brokers = {...callPlan.brokersByService};
    for (final route in messages) {
      final broker = route.broker;
      if (broker == null) continue;
      for (final service in [route.source, route.target]) {
        final previous = brokers.putIfAbsent(service.id, () => broker);
        if (previous.id != broker.id) {
          reject('architecture.links.${route.id}.messageBinding',
              '“${service.name}”的 Kafka 关系需要共用同一个外部节点与部署材料。',
              code: 'ARCH-MESSAGE-01', relatedIds: [route.id, service.id]);
        }
      }
    }
    kafkaBrokers = Map.unmodifiable({
      for (final entry in brokers.entries)
        entry.key: entry.value.forEnvironment(
          switch (processes[processByService[entry.key]]) {
            final process? => ServiceProcessEnvironment.forProcess(architecture, process)?.id,
            null => null,
          },
        ),
    });
    for (final call in calls.where((call) => call.brokerRef != null)) {
      _validateKafkaIdentity(call.id, call.source, call.target);
    }
    for (final route in messages.where((route) => route.broker != null)) {
      _validateKafkaIdentity(route.id, route.source.id, route.target.id);
    }
    consumed.addAll(kafkaBrokers.values.map((broker) => broker.id));
    if (messages.any((route) => route.broker != null) ||
        calls.any((call) => call.transport == ServiceCallTransport.kafka)) {
      modules.add('zero-rpc-kafka');
    }
    final traceParticipants = {
      for (final call in calls) ...[call.source, call.target],
      for (final route in messages) ...[route.source.id, route.target.id],
    };
    if (traceParticipants.any((id) => configurations[id]?.callTracing == true)) {
      modules.add('zero-log');
    }
    if (calls.any((call) => call.direct != null)) modules.add('zero-rpc');
    diagnostics.addAll(callPlan.diagnostics);
    consumed.addAll([
      ...calls.map((call) => call.id),
      for (final call in calls)
        if (call.operationContract case final contract?) contract.id,
      ...architecture.links
          .where(ServiceDirectRoute.isDeclared)
          .map((link) => link.id),
    ]);
    for (final service in services) {
      final effective = configurations[service.id]!;
      if (!effective.hasOtlpTrace) continue;
      if (!traceParticipants.contains(service.id) || !effective.callTracing) {
        final module = _frameworkModules[
            (service.id, ModuleInstanceSpec.otlpTraceDefinitionRef)];
        reject(
            module == null
                ? 'architecture.roles.${service.id}.${ServiceDesign.otlpTraceAttribute}'
                : 'architecture.moduleInstances.${module.id}',
            '本机 OTLP 出口要求该服务参与已装配的通信关系，并开启调用链诊断。',
            relatedIds: module == null ? [] : [module.id, service.id]);
      } else {
        modules.add('zero-log-otlp-http');
      }
    }
    for (final service in services.where((s) => s.remote)) {
      if (endpoints[service.id]!.isEmpty &&
          !calls.any((call) => call.target == service.id) &&
          !logCollectors.any((collector) => collector.module.ownerRef == service.id) &&
          !messages.any((route) => route.broker != null && route.target.id == service.id)) {
        reject('architecture.roles.${service.id}',
            '“${service.name}”需要一个外部业务入口或明确调用它的服务；仅内部使用的服务可以不监听TCP/WebSocket。');
      }
    }
    return (traceParticipants, localCalls);
  }
}

typedef _TcpBinding = ({
  (String, String) listener,
  String address,
  String id,
  bool direct,
});

/// 各协议使用同一 TCP 绑定空间。并行路由按接收方和协议共享一个监听。
class _FixedTcpListeners {
  _FixedTcpListeners({this.udp = false});

  final bool udp;
  final _byPort = <(String?, int), Map<String, List<_TcpBinding>>>{};

  void reserve(int port, String address, (String, String) listener, String id,
      {String? node, bool direct = false}) {
    if (port == 0) return;
    final key = ServiceEndpointSecurity.listenerAddressKey(address);
    if (key == null) return;
    final byAddress = _byPort[(node, port)] ??= {};
    (byAddress[key] ??= [])
        .add((listener: listener, address: address, id: id, direct: direct));
  }

  Iterable<Diagnostic> conflicts() sync* {
    for (final entry in _byPort.entries) {
      for (final bindings in _overlapping(entry.value)) {
        final first = bindings.first.listener;
        if (!bindings.any((binding) => binding.listener != first)) continue;
        final (node, port) = entry.key;
        yield _conflict(node, port, bindings);
      }
    }
  }

  Iterable<List<_TcpBinding>> _overlapping(
      Map<String, List<_TcpBinding>> byAddress) sync* {
    if (byAddress.containsKey('::')) {
      yield [for (final bindings in byAddress.values) ...bindings];
      return;
    }
    final local = byAddress['localhost'];
    if (local != null) {
      // localhost 可解析到任一回环族，合为一条诊断；两个具体回环不互斥。
      yield [...local, ...?byAddress['127.0.0.1'], ...?byAddress['::1']];
    }
    for (final entry in byAddress.entries) {
      if (local == null ||
          !const {'localhost', '127.0.0.1', '::1'}.contains(entry.key)) {
        yield entry.value;
      }
    }
  }

  Diagnostic _conflict(String? node, int port, List<_TcpBinding> bindings) {
    final links = <String>{};
    final endpoints = <String>{};
    final addresses = <String>{};
    for (final binding in bindings) {
      (binding.direct ? links : endpoints).add(binding.id);
      addresses.add(binding.address);
    }
    final linkIds = links.toList()..sort();
    final endpointIds = endpoints.toList()..sort();
    final direct = linkIds.isNotEmpty;
    final kcp = bindings.any((binding) => binding.listener.$2 == 'kcp');
    final context = udp
        ? '多个 KCP UDP 数据监听'
        : !direct
            ? kcp ? '多个 TCP 监听（含 KCP 控制端）' : '多个 TCP/WebSocket 入口'
            : endpoints.isEmpty
                ? '多个直连监听'
                : kcp ? '直连监听与客户端 TCP 监听（含 KCP 控制端）'
                      : '直连监听与 TCP/WebSocket 入口';
    final preview = addresses.take(3).join(' / ');
    final more = addresses.length > 3 ? ' 等 ${addresses.length} 个地址' : '';
    final placement = node == null ? '' : '部署节点 $node 上的';
    return Diagnostic(
      code: direct ? ServiceCallLink.diagnosticCode : 'SERVICE-ASSEMBLY-01',
      path: direct
          ? 'architecture.links.${linkIds.first}'
          : 'architecture.endpoints.${endpointIds.first}',
      relatedIds: [...linkIds, ...endpointIds],
      severity: DiagnosticSeverity.error,
      explanation:
          '$placement${context}在端口 $port 的监听地址重叠（$preview$more）。请改用独立的监听地址或端口。',
      blocking: true,
    );
  }
}
