import 'package:prototype_domain/prototype_domain.dart';

import 'service_process_environment.dart';

/// 只读原模型，不能消除未知链路或猜测进程归属。
class ServiceCallPlan {
  final List<ServiceCallLink> calls;
  final List<Diagnostic> diagnostics;
  final Map<String, ServiceKafkaBroker> brokersByService;
  ServiceCallPlan._(this.calls, this.diagnostics, this.brokersByService);

  static bool hasModulesOutsideInboundRequests(
    Iterable<ModuleInstanceSpec> modules,
    String receiver,
    Iterable<ServiceCallLink> inbound,
  ) {
    final inboundModulePorts = <String, Set<String>>{};
    for (final call in inbound) {
      if (call.targetModuleRef case final module?) {
        (inboundModulePorts[module] ??= {}).add(call.portLink!.targetPortRef);
      }
    }
    return modules.where((module) => module.ownerRef == receiver).any((module) {
      final selected = inboundModulePorts[module.id];
      return !module.isRequestPortModule ||
          module.configuration.isNotEmpty ||
          selected == null ||
          !selected.containsAll(module.portRefs);
    });
  }

  /// 配置编辑器可提前显示显式本地绑定的预算，装配仍验证契约及拓扑。
  static Set<String> localOperationCandidates(
      ArchitectureBlueprint architecture) {
    final local = {
      for (final role in architecture.roles)
        if (role.attributes['runtimeLocation'] ==
            ServiceRuntimeLocation.local.name)
          role.id,
    };
    if (local.isEmpty) return const {};
    late final requestPorts = requestPortServiceOwners(architecture);
    late final messagePorts = messagePortServiceOwners(architecture);

    final participants = <String>{};
    for (final object in architecture.links) {
      final link = ArchitecturePortLink.read(object);
      if (link == null ||
          (link.requestBinding?.transport != ServiceCallTransport.inProcess &&
              (link.messageBinding == null || link.messageBinding!.viaKafka))) {
        continue;
      }
      final request = link.requestBinding?.transport == ServiceCallTransport.inProcess;
      final ports = request ? requestPorts : messagePorts;
      final from = ports[link.sourcePortRef];
      final to = ports[link.targetPortRef];
      if (local.contains(from) &&
          local.contains(to) &&
          (from != to || link.messageBinding != null)) {
        participants.addAll([from!, to!]);
      }
    }
    return participants;
  }

  /// 配置与装配共用显式的 Kafka 关系。未就绪的草稿也可以先编辑预算。
  static Set<String> kafkaCandidates(ArchitectureBlueprint architecture,
      {bool includeMessages = true}) {
    late final requestPorts = requestPortServiceOwners(architecture);
    late final messagePorts = messagePortServiceOwners(architecture);
    final participants = <String>{};
    for (final object in architecture.links) {
      final attributes = object.attributes;
      if (attributes['kind'] == 'serviceCall' &&
          attributes['transport'] == ServiceCallTransport.kafka.name) {
        if (attributes['sourceRef'] case final String source) {
          participants.add(source);
        }
        if (attributes['targetRef'] case final String target) {
          participants.add(target);
        }
      } else if (ArchitecturePortLink.read(object) case final link?
          when link.requestBinding?.transport == ServiceCallTransport.kafka ||
              (includeMessages && link.messageBinding?.viaKafka == true)) {
        final ports = link.requestBinding?.transport == ServiceCallTransport.kafka
            ? requestPorts
            : messagePorts;
        if (ports[link.sourcePortRef] case final source?) {
          participants.add(source);
        }
        if (ports[link.targetPortRef] case final target?) {
          participants.add(target);
        }
      }
    }
    return participants;
  }

  /// 只读重试预算归发起职责，模块端口通过所属职责解析。
  static Set<String> kafkaReadRetryCandidates(ArchitectureBlueprint architecture) {
    late final ports = requestPortServiceOwners(architecture);
    return {
      for (final object in architecture.links)
        if (object.attributes case {
          'kind': 'serviceCall', 'transport': 'kafka', 'semantics': 'readOnly',
          'retryReadOnly': true, 'sourceRef': final String source,
        } when !object.attributes.containsKey('stateDomainRef'))
          source
        else if (ArchitecturePortLink.read(object) case final link?
            when link.requestBinding?.retryReadOnly == true &&
                ports[link.sourcePortRef] != null)
          ports[link.sourcePortRef]!,
    };
  }

  /// 允许先编辑显式关系的追踪参数，实际消费仍由装配确认。
  static Set<String> nonKafkaTraceCandidates(ArchitectureBlueprint architecture) {
    late final requestPorts = requestPortServiceOwners(architecture);
    late final messagePorts = messagePortServiceOwners(architecture);
    final participants = <String>{};
    for (final object in architecture.links) {
      if (object.attributes case {
        'kind': 'serviceCall',
        'transport': final String transport,
        'sourceRef': final String source,
        'targetRef': final String target,
      } when ServiceCallTransport.values.any(
          (value) => value != ServiceCallTransport.kafka && value.name == transport)) {
        participants.addAll([source, target]);
      } else if (ArchitecturePortLink.read(object) case final link?
          when (link.requestBinding != null &&
                  link.requestBinding!.transport != ServiceCallTransport.kafka) ||
              link.messageBinding?.viaKafka == false) {
        final ports = link.requestBinding == null ? messagePorts : requestPorts;
        if (ports[link.sourcePortRef] case final source?) participants.add(source);
        if (ports[link.targetPortRef] case final target?) participants.add(target);
      }
    }
    return participants;
  }

  /// 请求预算使用显式接线的模块所属职责，拓扑和契约仍由装配验证。
  static Map<String, String> requestPortServiceOwners(
      ArchitectureBlueprint architecture) {
    return _portServiceOwners(architecture, _requestModuleOwners(architecture));
  }

  static Map<String, String> messagePortServiceOwners(
      ArchitectureBlueprint architecture) {
    return _portServiceOwners(
        architecture, _moduleOwners(architecture, (module) => module.isMessagePortModule));
  }

  static Map<String, String> _portServiceOwners(ArchitectureBlueprint architecture,
      Map<String, ModuleInstanceSpec> owners) => {
    for (final port in architecture.ports)
      port.id: _portServiceOwner(port, owners),
  };

  static String _portServiceOwner(
      ArchitecturePort port, Map<String, ModuleInstanceSpec> owners) {
    final module = owners[port.ownerRef];
    return module != null && module.portRefs.contains(port.id)
        ? module.ownerRef
        : port.ownerRef;
  }

  static Map<String, ModuleInstanceSpec> _requestModuleOwners(
      ArchitectureBlueprint architecture) =>
      _moduleOwners(architecture, (module) => module.isRequestPortModule);

  static Map<String, ModuleInstanceSpec> _moduleOwners(
      ArchitectureBlueprint architecture, bool Function(ModuleInstanceSpec) eligible) {
    final occupied = {
      ...architecture.allObjects.map((object) => object.id),
      ...architecture.ports.map((port) => port.id),
    };
    final modules = <String, ModuleInstanceSpec>{};
    for (final module in architecture.moduleInstances) {
      if (!occupied.add(module.id)) {
        modules.remove(module.id);
      } else if (eligible(module) && module.configuration.isEmpty) {
        modules[module.id] = module;
      }
    }
    return modules;
  }

  /// 跨进程状态调用的源职责需要独立的有界只读查询配置。
  static Set<String> stateQueryCandidates(ArchitectureBlueprint architecture) {
    late final ports = requestPortServiceOwners(architecture);
    return {
      for (final object in architecture.links)
        if (object.attributes case {
          'kind': 'serviceCall',
          'transport': 'kafka',
          'sourceRef': final String source,
          'stateDomainRef': String(),
        })
          source
        else if (ArchitecturePortLink.read(object) case final link?
            when link.requestBinding?.transport == ServiceCallTransport.kafka &&
                link.requestBinding?.stateOwner != null)
          if (ports[link.sourcePortRef] case final source?) source,
    };
  }

  factory ServiceCallPlan.resolve(
      ArchitectureBlueprint architecture,
      List<ServiceDesign> services,
      Map<String, BlueprintObject> processes,
      Map<String, String?> processByService) {
    final calls = <ServiceCallLink>[];
    final diagnostics = <Diagnostic>[];
    final brokers = <String, ServiceKafkaBroker>{};
    final brokersByService = <String, ServiceKafkaBroker>{};
    final roles = {for (final service in services) service.id: service};
    final declaredStateOwners = {
      for (final domain in architecture.dataDomains)
        if (domain.attributes['purpose'] == ServiceStateDomain.purpose)
          if (domain.attributes['ownerRef'] case final String owner) owner,
    };
    final counts = <String, int>{};
    for (final object in architecture.allObjects) {
      counts.update(object.id, (n) => n + 1, ifAbsent: () => 1);
    }
    for (final port in architecture.ports) {
      counts.update(port.id, (n) => n + 1, ifAbsent: () => 1);
    }
    final ports = {for (final port in architecture.ports) port.id: port};
    final requestOwners = _requestModuleOwners(architecture);
    final moduleIds = architecture.moduleInstances.map((module) => module.id).toSet();
    final protocols = {
      for (final protocol in architecture.protocols) protocol.id: protocol
    };
    void reject(String id, String message) => diagnostics.add(Diagnostic(
        code: ServiceCallLink.diagnosticCode,
        path: 'architecture.links.$id',
        relatedIds: [id],
        severity: DiagnosticSeverity.error,
        explanation: message,
        blocking: true));
    for (final object
        in architecture.components.where(ServiceKafkaBroker.isBroker)) {
      try {
        if (counts[object.id] == 1) {
          final broker = ServiceKafkaBroker.read(object)!;
          for (final id in broker.environmentBootstrap.keys) {
            if (ServiceProcessEnvironment.target(architecture, id) == null) {
              throw FormatException('Kafka 集群 ${broker.id} 的地址覆盖引用了失效的运行环境 $id。');
            }
          }
          brokers[object.id] = broker;
        }
      } on FormatException catch (failure) {
        diagnostics.add(Diagnostic(
          code: ServiceKafkaBroker.diagnosticCode,
          path: 'architecture.components.${object.id}',
          relatedIds: [object.id],
          severity: DiagnosticSeverity.error,
          explanation: failure.message,
          blocking: true,
        ));
      }
    }
    for (final object in architecture.links) {
      try {
        final call = ArchitecturePortLink.isDeclared(object) &&
                object.attributes.containsKey(PortRequestBinding.field)
            ? _boundRequest(object, ports, protocols, counts, requestOwners,
                moduleIds)
            : ServiceCallLink.read(object);
        if (call == null) continue;
        calls.add(call);
        final source = roles[call.source];
        final target = roles[call.target];
        final localOperation = call.operationContract != null &&
            call.typedStateOwner == null &&
            call.transport == ServiceCallTransport.inProcess &&
            source?.remote == false &&
            target?.remote == false;
        if (call.waitsSynchronously && !localOperation) {
          reject(call.id, '“${call.name}”的同步等待当前需要两个纯本地职责及同进程传输。');
          continue;
        }
        if (source == null ||
            target == null ||
            counts[call.id] != 1 ||
            counts[call.source] != 1 ||
            counts[call.target] != 1 ||
            (!localOperation && (!source.remote || !target.remote))) {
          reject(
              call.id,
              call.operationContract == null
                  ? '调用及两端引用须唯一，两端须为已声明的服务器职责；重复、失效或本地模块引用不能当成远端调用。'
                  : '调用及两端引用须唯一。同进程自定义调用可连接两个本地职责，其他调用须连接两个已声明的服务器职责。');
          continue;
        }
        final owner = processByService[call.source];
        final targetOwner = processByService[call.target];
        final statelessKafka = ServiceCallLink.allowsReadRetry(
            call.transport, call.semantics, call.stateDomainRef);
        if (call.retryReadOnly && !statelessKafka) {
          reject(call.id, '“${call.name}”的安全重试需要无状态 Kafka 只读查询。请关闭重试或修正调用声明。');
        }
        if (call.discoverTarget) {
          if (!statelessKafka) {
            reject(call.id, '“${call.name}”的发现选路只支持无状态 Kafka 只读查询。');
          }
          final targetTcp = architecture.endpoints.any((endpoint) =>
              endpoint.attributes['ownerRef'] == call.target &&
              endpoint.attributes['transport'] == 'tcp');
          if (!source.nacosDiscovery || !target.nacosDiscovery || !targetTcp) {
            reject(call.id, '“${call.name}”的发现选路需要两端启用 Nacos，并为目标启用 TCP 入口。');
          }
          if (targetOwner != null &&
              (processes[targetOwner]!.attributes['roleRefs'] as List).length !=
                  1) {
            reject(call.id, '“${call.name}”的目标需独占部署进程，避免启动副本时复制同进程的其他职责。');
          }
        }
        if (call.stateDomainRef != null) {
          final matches = architecture.dataDomains
              .where((domain) => domain.id == call.stateDomainRef);
          if (matches.length != 1 || counts[call.stateDomainRef] != 1) {
            reject(call.id, '“${call.name}”绑定的状态域已失效或不唯一；请重新选择，原引用不会被静默删除。');
          } else {
            final domain = ServiceStateDomain.read(matches.single);
            if (domain == null || domain.owner != call.target) {
              reject(call.id,
                  '“${call.name}”需要绑定目标服务负责的持久状态域；不能把其他数据域或服务当成权威处理者。');
            } else {
              domain.requireBinding(architecture);
              final allowed = switch (call.semantics) {
                ServiceOperationSemantics.readOnly => const {'receipt'},
                ServiceOperationSemantics.idempotentWrite => const {
                    'commit',
                    'receipt'
                  },
                _ => const <String>{},
              };
              final selected = call.typedStateOwner == null
                  ? call.operations
                  : {call.typedStateOwner!.operation.name};
              if (selected.difference(allowed).isNotEmpty) {
                reject(call.id,
                    '“${call.name}”绑定持久状态域：只读查询仅允许receipt；幂等写入允许commit和receipt。业务动作由目标的Mutation注册；未声明或不可安全重发的写入不能套用此协议。');
              }
            }
          }
        }
        if (!localOperation &&
            call.transport == ServiceCallTransport.inProcess &&
            (owner == null || owner != targetOwner)) {
          reject(call.id, '“${call.name}”选择同进程调用，两端必须放在同一个明确进程；跨进程不会回退为本地调用。');
        }
        final stateOwners = target.role.attributes['stateOwnerFor'];
        final targetHasState = target.features.isNotEmpty ||
            (stateOwners is List && stateOwners.isNotEmpty) ||
            (stateOwners is String && stateOwners.isNotEmpty) ||
            declaredStateOwners.contains(call.target);
        if (call.direct != null) {
          if (owner == null || targetOwner == null || owner == targetOwner) {
            reject(call.id, '“${call.name}”的直连需要两个不同且明确的运行进程。');
          }
          if (targetHasState) {
            reject(call.id, '“${call.name}”的接收方持有已声明的业务状态；只读直连需要无权威状态的目标。');
          }
        }
        if (call.transport == ServiceCallTransport.kafka) {
          final broker = brokers[call.brokerRef];
          if (broker == null) {
            reject(
                call.id, '“${call.name}”需要绑定唯一、有效的外部 Kafka 节点。请在关系属性中选择或创建节点。');
          } else {
            for (final service in [source, target]) {
              final previous =
                  brokersByService.putIfAbsent(service.id, () => broker);
              if (previous.id != broker.id) {
                reject(call.id,
                    '“${service.name}”只有一个 Kafka 客户端和一组部署材料，相关调用必须选用同一个 Kafka 节点。');
              }
            }
          }
          if (owner == null || targetOwner == null || owner == targetOwner) {
            reject(call.id, '“${call.name}”选择跨进程调用，需要两个不同且明确的运行进程。');
          }
          if (call.semantics == ServiceOperationSemantics.unspecified) {
            reject(call.id, '“${call.name}”必须声明操作行为；不能根据操作名称推断只读或幂等。');
          }
          if (call.stateDomainRef == null &&
              call.semantics != ServiceOperationSemantics.readOnly) {
            reject(call.id,
                '“${call.name}”的跨进程写入仍需持久幂等/原结果查询与owner装配；声明已保留，不能伪装只读或自动重发。');
          }
          if (call.stateDomainRef == null && targetHasState) {
            reject(call.id,
                '“${call.name}”的目标持有已声明状态，必须接入owner路由后生成；不能把Kafka消费组分配当作权威状态归属。');
          }
        }
      } on FormatException catch (failure) {
        reject(object.id, failure.message);
      }
    }
    final typedDomains = {
      for (final call in calls)
        if (call.typedStateOwner case final binding?) binding.domainRef,
    };
    final moduleProviders = <String, ServiceCallLink>{};
    for (final call in calls) {
      if (call.typedStateOwner == null &&
          typedDomains.contains(call.stateDomainRef)) {
        reject(call.id, '同一权威状态域不能混用类型化绑定和旧式调用。请按关系完成迁移。');
      }
      if (call.targetModuleRef == null) continue;
      final port = call.portLink!.targetPortRef;
      final previous = moduleProviders.putIfAbsent(port, () => call);
      final first = previous.typedStateOwner;
      final current = call.typedStateOwner;
      if ((first?.domainRef, first?.operation) !=
          (current?.domainRef, current?.operation)) {
        final message = '模块提供端口 $port 需要使用同一个处理器绑定。请为不同权威状态域、操作或用户处理器选择独立端口。';
        reject(previous.id, message);
        reject(call.id, message);
      }
    }
    diagnostics.addAll(_directRouteConflicts(calls, roles));
    final fixedTargets = calls
        .where((call) =>
            call.transport == ServiceCallTransport.kafka &&
            !call.discoverTarget)
        .map((call) => call.target)
        .toSet();
    for (final call in calls.where((call) => call.discoverTarget)) {
      if (fixedTargets.contains(call.target)) {
        reject(call.id, '“${call.name}”的目标不能同时接收固定消费组和发现选路。请选择一种入站策略。');
      }
    }
    for (final call
        in _cyclicCalls(calls.where((call) => !call.returnsDirectly))) {
      reject(
          call.id,
          '“${call.name}”参与服务调用循环（${roles[call.source]?.name ?? call.source} → '
          '${roles[call.target]?.name ?? call.target}）。请调整方向，或为其中一条符合条件的只读关系选择“接收方处理后直接返回”。');
    }
    final invalid = diagnostics.expand((item) => item.relatedIds).toSet();
    calls.removeWhere(
        (call) => call.operationContract != null && invalid.contains(call.id));
    return ServiceCallPlan._(List.unmodifiable(calls),
        List.unmodifiable(diagnostics), Map.unmodifiable(brokersByService));
  }

  static ServiceCallLink _boundRequest(
    BlueprintObject object,
    Map<String, ArchitecturePort> ports,
    Map<String, BlueprintObject> protocols,
    Map<String, int> counts,
    Map<String, ModuleInstanceSpec> requestOwners,
    Set<String> moduleIds,
  ) {
    final link = ArchitecturePortLink.read(object);
    if (link == null || link.requestBinding == null) {
      throw const FormatException('端口关系的运行请求绑定无效。');
    }
    final source = ports[link.sourcePortRef];
    final target = ports[link.targetPortRef];
    if (source == null ||
        target == null ||
        counts[source.id] != 1 ||
        counts[target.id] != 1 ||
        source.direction != PortDirection.consume ||
        target.direction != PortDirection.provide ||
        source.ownerRef == target.ownerRef ||
        source.transportBindingRef != null ||
        target.transportBindingRef != null ||
        source.contractRef != target.contractRef) {
      throw const FormatException('运行绑定需要两个不同服务的消费和提供端口及同一操作契约。监听由关系声明。');
    }
    final protocol = protocols[source.contractRef];
    if (protocol == null || counts[protocol.id] != 1) {
      throw const FormatException('运行绑定需要唯一的操作契约。');
    }
    final contract = OperationContract.read(protocol);
    if (link.requestBinding!.stateOwner case final state?) {
      _requireStateContract(contract, state.operation);
    } else if (contract.semantics != ServiceOperationSemantics.readOnly) {
      throw const FormatException('当前自定义运行绑定只接通只读操作，写入仍需单独装配。');
    }
    final binding = link.requestBinding!;
    String resolveOwner(ArchitecturePort port) {
      if (!moduleIds.contains(port.ownerRef)) return port.ownerRef;
      final module = requestOwners[port.ownerRef];
      if (module == null || !module.portRefs.contains(port.id)) {
        throw const FormatException('模块端口需要显式绑定请求端口实现，并保留准确的端口清单。');
      }
      final sameProcess = binding.transport == ServiceCallTransport.inProcess;
      final remoteTransport = binding.transport.direct ||
          binding.transport == ServiceCallTransport.kafka;
      if (!sameProcess &&
          (!remoteTransport ||
              binding.execution != PortRequestExecution.asynchronous)) {
        throw const FormatException(
            '模块请求端口支持同进程请求，以及直连和 Kafka 异步请求。');
      }
      if (moduleIds.contains(module.ownerRef)) {
        throw const FormatException('请求端口模块需要由已声明的职责直接拥有。');
      }
      return module.ownerRef;
    }
    final sourceService = resolveOwner(source);
    final targetService = resolveOwner(target);
    if (sourceService == targetService) {
      throw const FormatException('请求两端必须由不同职责提供运行位置。');
    }
    return ServiceCallLink.boundRequest(link, source, target, contract,
        sourceService: sourceService, targetService: targetService);
  }

  static const stateRequestFields = {
    'action': OperationFieldType.text,
    'requestId': OperationFieldType.text,
    'expectedVersion': OperationFieldType.integer,
    'input': OperationFieldType.text,
  };
  static const stateResponseFields = {
    'status': OperationFieldType.text,
    'version': OperationFieldType.integer,
    'response': OperationFieldType.text,
  };

  static ServiceOperationSemantics stateSemantics(PortStateOperation operation) =>
      operation == PortStateOperation.commit
          ? ServiceOperationSemantics.idempotentWrite
          : ServiceOperationSemantics.readOnly;

  static void _requireStateContract(
      OperationContract contract, PortStateOperation operation) {
    bool matches(List<OperationField> fields, Map<String, OperationFieldType> schema) =>
        fields.length == schema.length &&
        fields.every((field) => schema[field.name] == field.type);
    if (contract.semantics != stateSemantics(operation) ||
        contract.errors.isNotEmpty ||
        !matches(contract.request, stateRequestFields) ||
        !matches(contract.response, stateResponseFields)) {
      throw const FormatException(
          '权威状态契约需要 action、requestId、expectedVersion、input 请求，'
          'status、version、response 响应，以及提交或查询对应的语义和既有状态错误。');
    }
  }

  static Iterable<Diagnostic> _directRouteConflicts(
      List<ServiceCallLink> calls, Map<String, ServiceDesign> roles) sync* {
    final targets = <(String, ServiceCallTransport), List<ServiceCallLink>>{};
    for (final call in calls.where((call) => call.direct != null)) {
      (targets[(call.target, call.transport)] ??= []).add(call);
    }
    for (final entry in targets.entries) {
      final (target, transport) = entry.key;
      final receiver = roles[target]?.name ?? target;
      final links = entry.value;
      if (links.length == 1) continue;
      final addresses = <String>{};
      final ports = <int>{};
      final destinations = <String>{};
      final routes = <(String, String), List<ServiceCallLink>>{};
      for (final call in links) {
        final route = call.direct!;
        addresses.add(route.listenAddress);
        ports.add(route.port);
        destinations.add(route.destination);
        (routes[(route.method, route.path)] ??= []).add(call);
      }
      final differences = [
        if (addresses.length > 1) _differingField('监听地址', addresses),
        if (ports.length > 1) _differingField('端口', ports),
        if (destinations.length > 1) _differingField('调用目标', destinations),
      ];
      if (differences.isNotEmpty) {
        yield _directConflict(links,
            '“$receiver”的${transport.label}共用监听，${differences.join('、')}不一致。请在关系属性中同步监听设置。');
      }
      for (final duplicate in routes.entries.where((e) => e.value.length > 1)) {
        final (method, path) = duplicate.key;
        final request = transport.httpFamily ? '$method $path' : path;
        yield _directConflict(duplicate.value,
            '“$receiver”的${transport.label}重复使用 $request。请为各条关系设置独立路由。');
      }
    }
  }

  static String _differingField(String field, Set<Object> values) {
    final preview = values.take(3).join(' / ');
    final more = values.length > 3 ? ' 等 ${values.length} 个值' : '';
    return '$field（$preview$more）';
  }

  static Diagnostic _directConflict(
      List<ServiceCallLink> links, String message) {
    final ids = links.map((call) => call.id).toSet().toList()..sort();
    return Diagnostic(
        code: ServiceCallLink.diagnosticCode,
        path: 'architecture.links.${ids.first}',
        relatedIds: ids,
        severity: DiagnosticSeverity.error,
        explanation: message,
        blocking: true);
  }

  /// 先移除可按拓扑顺序处理的节点，再标记剩余图中同属一个强连通分量的边。
  /// 循环的下游也会留在剩余图中，只靠入度无法将它与真正的循环区分开。
  static Iterable<ServiceCallLink> _cyclicCalls(
      Iterable<ServiceCallLink> calls) {
    final incoming = <String, int>{};
    final outgoing = <String, List<String>>{};
    for (final call in calls) {
      incoming.putIfAbsent(call.source, () => 0);
      incoming.update(call.target, (n) => n + 1, ifAbsent: () => 1);
      (outgoing[call.source] ??= []).add(call.target);
    }
    final ready = incoming.keys.where((id) => incoming[id] == 0).toList();
    for (var index = 0; index < ready.length; index++) {
      for (final target in outgoing[ready[index]] ?? const <String>[]) {
        incoming[target] = incoming[target]! - 1;
        if (incoming[target] == 0) ready.add(target);
      }
    }
    if (ready.length == incoming.length) return const [];

    final remaining = incoming.keys.where((id) => incoming[id]! > 0).toSet();
    final reverse = <String, List<String>>{};
    for (final call in calls) {
      if (remaining.contains(call.source) && remaining.contains(call.target)) {
        (reverse[call.target] ??= []).add(call.source);
      }
    }
    final finished = <String>[];
    final visited = <String>{};
    for (final id in remaining) {
      if (!visited.add(id)) continue;
      final stack = [(id, (outgoing[id] ?? const <String>[]).iterator)];
      while (stack.isNotEmpty) {
        final (node, neighbors) = stack.last;
        if (!neighbors.moveNext()) {
          finished.add(node);
          stack.removeLast();
        } else if (remaining.contains(neighbors.current) &&
            visited.add(neighbors.current)) {
          final next = neighbors.current;
          stack.add((next, (outgoing[next] ?? const <String>[]).iterator));
        }
      }
    }
    final component = <String, String>{};
    for (final id in finished.reversed) {
      if (component.containsKey(id)) continue;
      component[id] = id;
      final stack = [id];
      while (stack.isNotEmpty) {
        for (final next in reverse[stack.removeLast()] ?? const <String>[]) {
          if (component.containsKey(next)) continue;
          component[next] = id;
          stack.add(next);
        }
      }
    }
    return calls.where((call) =>
        component.containsKey(call.source) &&
        component[call.source] == component[call.target]);
  }
}
