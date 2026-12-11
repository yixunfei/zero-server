import 'models.dart';
import 'architecture_port.dart';
import 'operation_contract.dart';
import 'port_read_retry_policy.dart';
import 'port_request_governance.dart';
import 'port_state_owner_binding.dart';
import 'service_endpoint_security.dart';

/// 稳定传输标识与用户名称分开；可表达不等于当前输出已完成接线。
enum ServiceCallTransport {
  inProcess('同进程调用'),
  kafka('跨进程调用（Kafka）'),
  http('HTTP 直连'),
  https('HTTPS 直连'),
  grpc('gRPC 直连'),
  grpcTls('gRPC TLS 直连'),
  tcp('TCP 直连'),
  websocket('WebSocket 直连');

  final String label;
  const ServiceCallTransport(this.label);
  bool get direct => httpFamily || grpcFamily || frameFamily;
  bool get frameFamily => this == tcp || this == websocket;
  bool get httpFamily => this == http || this == https;
  bool get grpcFamily => this == grpc || this == grpcTls;
  bool get encrypted => this == https || this == grpcTls;
  String get listenerKind => frameFamily ? '${name}Rpc' : name;
}

/// 由开发者明确声明的操作契约，不能从read/submit等操作名称猜测。
enum ServiceOperationSemantics {
  unspecified('尚未声明', '保留既有同进程行为；远程调用前必须明确操作行为。'),
  readOnly('只读查询', '操作不修改业务状态。是否允许自动重试取决于传输方式及关系设置。'),
  idempotentWrite('幂等写入', '操作修改状态。重复请求须携带同一业务幂等键，并查询已持久保存的原结果。当前类型化写入需要显式绑定权威状态域。'),
  singleAttemptWrite('不可安全重发的写入', '操作修改状态，禁止自动重发。超时或断线后结果可能未知，须查询原操作结果。当前可保存契约以供规划。');

  final String label;
  final String description;
  const ServiceOperationSemantics(this.label, this.description);
}

/// 既有links集合中的服务调用声明；运行位置从服务/进程推导，不复制部署引用。
class ServiceCallLink {
  final BlueprintObject object;
  final String source;
  final String target;
  final Set<String> operations;
  final ServiceCallTransport transport;
  final ServiceOperationSemantics semantics;
  final bool retryReadOnly;
  final bool discoverTarget;
  final bool returnsDirectly;
  final String? brokerRef;
  final ServiceDirectRoute? direct;
  final OperationContract? operationContract;
  final ArchitecturePortLink? portLink;
  final String? sourceModuleRef;
  final String? targetModuleRef;

  /// 显式绑定既有状态域；空表示没有状态路由声明，不推导为任意实例可处理。
  final String? stateDomainRef;
  const ServiceCallLink._(
      this.object,
      this.source,
      this.target,
      this.operations,
      this.transport,
      this.semantics,
      this.stateDomainRef,
      this.retryReadOnly,
      this.discoverTarget,
      this.returnsDirectly,
      this.brokerRef,
      [this.direct,
      this.operationContract,
      this.portLink,
      this.sourceModuleRef,
      this.targetModuleRef]);
  String get id => object.id;
  String get name => object.name;
  bool get waitsSynchronously =>
      portLink?.requestBinding?.execution == PortRequestExecution.synchronous;
  PortRequestGovernance? get governance => portLink?.requestBinding?.governance;
  PortReadRetryPolicy? get directReadRetry => portLink?.requestBinding?.readRetry;
  PortStateOwnerBinding? get typedStateOwner => portLink?.requestBinding?.stateOwner;
  bool get needsUserPortHandler =>
      targetModuleRef != null && typedStateOwner == null;
  bool get commitsState =>
      typedStateOwner?.operation == PortStateOperation.commit ||
      (stateDomainRef != null && operations.contains('commit'));
  String? get staticDirectoryKey =>
      portLink?.requestBinding?.routing == PortRequestRouting.staticDirectory
          ? '$source.discovery.staticFile'
          : null;
  String? get nacosDirectoryRef =>
      portLink?.requestBinding?.routing == PortRequestRouting.nacosDirectory
          ? portLink?.requestBinding?.discoveryRef
          : null;
  String? get leaseDirectoryRef =>
      portLink?.requestBinding?.routing == PortRequestRouting.leaseDirectory
          ? portLink?.requestBinding?.discoveryRef
          : null;

  /// 直连只映射一个未绑定状态域的只读操作。进程和目标准入另行检查。
  bool get canConvertToDirect =>
      !transport.direct &&
      operationContract == null &&
      semantics == ServiceOperationSemantics.readOnly &&
      stateDomainRef == null &&
      operations.length == 1;

  String get routingLabel => stateDomainRef != null
      ? '调用负责所选状态的实例'
      : discoverTarget
          ? discoveryRoutingLabel
          : staticDirectoryKey != null
              ? '按静态目录查找目标'
              : nacosDirectoryRef != null
                  ? '按 Nacos 目录查找目标'
                  : leaseDirectoryRef != null
                      ? '按自定义租约目录查找目标'
                      : '调用目标服务';
  String get responsibility => stateDomainRef != null
      ? stateResponsibility
      : discoverTarget
          ? discoveryResponsibility
          : ordinaryResponsibility;

  /// 仅检查连线的语义；目标是否持有权威状态另由装配计划检查。
  static bool allowsReadRetry(ServiceCallTransport transport,
          ServiceOperationSemantics semantics, String? stateDomainRef) =>
      transport == ServiceCallTransport.kafka &&
      semantics == ServiceOperationSemantics.readOnly &&
      stateDomainRef == null;

  static const returnDirectlyField = 'returnDirectly';
  static const returnDirectlyLabel = '接收方处理后直接返回';
  static const returnDirectlyDescription = '框架会拒绝在本次请求中继续调用其他服务。两端仍可各自独立发起请求。';

  static bool allowsReturnDirectly(
          ServiceOperationSemantics semantics, String? stateDomainRef) =>
      semantics == ServiceOperationSemantics.readOnly && stateDomainRef == null;

  /// 只有明确绑定状态的固定协议使用这些名称；不推测用户自定义业务操作。
  static const stateOperationLabels = {
    'commit': '提交变更',
    'receipt': '查询原结果',
  };
  static String operationSummary(Object? operations,
      {required bool stateBound}) {
    if (operations is! List ||
        operations.isEmpty ||
        operations.any((value) => value is! String || value.isEmpty) ||
        operations.toSet().length != operations.length) {
      return '声明无效，请在详情修正';
    }
    return operations
        .map((value) => stateBound
            ? stateOperationLabels[value] ?? '未识别的状态操作，请在详情修正'
            : value)
        .join('、');
  }

  static const remoteDescription = '需要两个独立进程和Kafka部署材料；'
      '绑定目标负责的状态域后可提交幂等变更或查询原结果；未绑定状态时仅允许无权威状态的只读目标。';
  static const stateRoutingDescription = '绑定已有状态域及其负责服务，不复制状态或自动接管；'
      '同进程直接调用固定域；跨进程按权威租约定位实例，不能轮询其他实例。'
      '业务注册纯变更规则；可提交变更或查询原结果，不自动重试。';
  static const diagnosticCode = 'SERVICE-CALL-01';
  static const diagnosticLabel = '服务调用需要修正';
  static const description =
      '调用明确的目标服务，只允许列出的业务操作。可显式为无状态 Kafka 只读查询启用有界重试，写入按原操作查询结果。';
  static const readRetryDescription =
      '默认单次调用。仅对无状态 Kafka 只读查询生效，超时或明确的暂时运输失败按调用方预算重试。';
  static const discoveryRoutingLabel = '按发现轮询可用实例';
  static const discoveryRoutingDescription =
      '从 Nacos 当前健康实例选择。两端启用 Nacos，目标启用 TCP 并独占部署进程。每次逻辑调用使用所选实例，写入继续按原状态归属。';
  static const assemblyDescription = '同进程调用直接使用目标执行器；跨进程使用Kafka和外部身份材料。'
      '持久状态调用须绑定目标负责的状态域，并声明幂等提交或原结果查询；其他远程调用仅允许无权威状态的只读服务。具体缺口见审查。';
  static const ordinaryResponsibility =
      '状态由目标服务持有；共享目标的业务在途预算、原请求期限与进程关闭生命周期。身份须同时被两端允许。';
  static const discoveryResponsibility =
      '所选实例处理只读操作。调用方名额覆盖发现和运输，目标使用自己的业务名额及关闭生命周期。身份须同时被两端允许。';
  static const stateResponsibility =
      '写入按原租约提交，身份须被调用方和目标允许。原结果查询核对调用方可信主体与完整原意图；'
      '跨进程查询直接读取只读收据，不依赖在线目标，也不代表重新执行目标当前的业务权限规则。资源与原期限由所选服务管理。';

  /// 由装配解析器验证端口、角色和放置后构造，不写回蓝图。
  factory ServiceCallLink.boundRequest(
    ArchitecturePortLink link,
    ArchitecturePort source,
    ArchitecturePort target,
    OperationContract contract, {
    required String sourceService,
    required String targetService,
  }) {
    final binding = link.requestBinding!;
    final route = binding.direct;
    return ServiceCallLink._(
      link.object,
      sourceService,
      targetService,
      Set.unmodifiable([contract.wireOperation]),
      binding.transport,
      contract.semantics,
      binding.stateOwner?.domainRef,
      binding.retryReadOnly,
      binding.discoverTarget,
      binding.returnsDirectly,
      binding.transport == ServiceCallTransport.kafka ? link.viaRef : null,
      route == null
          ? null
          : ServiceDirectRoute._operationRoute(
              route, binding.deadlineMillis, contract,
              returnsDirectly: binding.returnsDirectly),
      contract,
      link,
      source.ownerRef == sourceService ? null : source.ownerRef,
      target.ownerRef == targetService ? null : target.ownerRef,
    );
  }

  /// 非本类链路返回null；部分声明或未知字段拒绝，不把旧RPC边默认为本地调用。
  static ServiceCallLink? read(BlueprintObject object) {
    final a = object.attributes;
    if (ServiceDirectRoute.isDeclared(object)) {
      final route = ServiceDirectRoute.read(object);
      return ServiceCallLink._(
          object,
          a['sourceRef'] as String,
          a['targetRef'] as String,
          Set.unmodifiable([route.operation]),
          route.transport,
          ServiceOperationSemantics.readOnly,
          null,
          false,
          false,
          route.returnsDirectly,
          null,
          route);
    }
    if (a['kind'] != 'serviceCall') return null;
    const keys = {
      'kind',
      'sourceRef',
      'targetRef',
      'transport',
      'operations',
      'semantics',
      'stateDomainRef',
      'retryReadOnly',
      'discoverTarget',
      'brokerRef',
      returnDirectlyField,
    };
    final source = a['sourceRef'];
    final target = a['targetRef'];
    final operations = a['operations'];
    final stateDomain = a['stateDomainRef'];
    final retryReadOnly = a['retryReadOnly'];
    final discoverTarget = a['discoverTarget'];
    final broker = a['brokerRef'];
    if (a.containsKey('retryReadOnly') && retryReadOnly is! bool) {
      throw const FormatException('连线安全重试需要布尔值 true 或 false。');
    }
    if (a.containsKey('discoverTarget') && discoverTarget is! bool) {
      throw const FormatException('连线发现选路需要布尔值 true 或 false。');
    }
    final transports = ServiceCallTransport.values
        .where((value) => !value.direct && value.name == a['transport']);
    final behaviors = ServiceOperationSemantics.values.where((value) =>
        value.name ==
        (a.containsKey('semantics') ? a['semantics'] : 'unspecified'));
    final validId = _callId;
    if (object.kind != 'link' ||
        !validId.hasMatch(object.id) ||
        a.keys.toSet().difference(keys).isNotEmpty ||
        source is! String ||
        target is! String ||
        source == target ||
        transports.length != 1 ||
        behaviors.length != 1 ||
        object.scope != ScopeKind.role ||
        object.scopeRef != source ||
        (a.containsKey('stateDomainRef') &&
            (stateDomain is! String ||
                !validId.hasMatch(stateDomain) ||
                stateDomain == source ||
                stateDomain == target)) ||
        (a.containsKey('brokerRef') &&
            (broker is! String ||
                !validId.hasMatch(broker) ||
                a['transport'] != 'kafka' ||
                broker == source ||
                broker == target ||
                broker == stateDomain)) ||
        object.refs.length !=
            2 + (stateDomain == null ? 0 : 1) + (broker == null ? 0 : 1) ||
        object.refs.toSet().length != object.refs.length ||
        !object.refs.contains(source) ||
        !object.refs.contains(target) ||
        (stateDomain != null && !object.refs.contains(stateDomain)) ||
        (broker != null && !object.refs.contains(broker)) ||
        operations is! List ||
        operations.isEmpty ||
        operations.length > 64 ||
        operations.toSet().length != operations.length ||
        operations
            .any((value) => value is! String || !validId.hasMatch(value))) {
      throw const FormatException(
          '服务调用需要两个不同的服务、明确的传输及操作行为和1–64个不重复的业务操作标识；可选状态域必须明确，引用、范围和已有字段必须一致。');
    }
    final returnsDirectly = _readReturnDirectly(a);
    if (returnsDirectly &&
        !allowsReturnDirectly(behaviors.single, stateDomain as String?)) {
      throw const FormatException('仅未绑定状态域的只读调用可选择接收方处理后直接返回。');
    }
    return ServiceCallLink._(
        object,
        source,
        target,
        Set.unmodifiable(operations.cast<String>()),
        transports.single,
        behaviors.single,
        stateDomain as String?,
        retryReadOnly == true,
        discoverTarget == true,
        returnsDirectly,
        broker as String?);
  }
}

final _callId = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,95}$');

bool _readReturnDirectly(Map<String, Object?> attributes) {
  if (!attributes.containsKey(ServiceCallLink.returnDirectlyField))
    return false;
  final value = attributes[ServiceCallLink.returnDirectlyField];
  if (value is bool) return value;
  throw const FormatException('接收方处理后直接返回需要布尔值 true 或 false。');
}

/// 显式选择的只读直连装配。原来的接口规划没有 runtime 字段。
class ServiceDirectRoute {
  static const linkKind = 'architectureDraftConnection';
  static const httpType = 'httpRequest';
  static const grpcType = 'grpcRequest';
  static const httpRuntime = 'loopbackHttpReadOnly';
  static const httpsRuntime = 'tlsHttpReadOnly';
  static const grpcRuntime = 'loopbackGrpcUnaryReadOnly';
  static const grpcTlsRuntime = 'tlsGrpcUnaryReadOnly';
  static const loopback = '127.0.0.1';
  static const httpMethods = ['GET', 'POST'];
  static const grpcUnaryMode = 'unary';
  static const httpMethodRequirement =
      'HTTP/HTTPS 只读运行支持 GET 或 POST。其他方法可保留为规划。';
  static const grpcModeRequirement = 'gRPC 只读运行使用一元调用。流式接口可保留为规划。';
  static const defaultTimeoutMillis = 1500;
  static final _path = RegExp(r'^/(?:[A-Za-z0-9_-]+(?:/[A-Za-z0-9_-]+)*)?$');
  static final _alias = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,79}$');
  static final _service = RegExp(r'^[A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*$');
  static final _rpcMethod = RegExp(r'^[A-Za-z_]\w*$');
  static final _dnsLabel =
      RegExp(r'^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$');
  static final _numericName = RegExp(r'^[0-9.]+$');

  final ServiceCallTransport transport;
  final String method;
  final String path;
  final int port;
  final int timeoutMillis;
  final String operation;
  final String? outboundAlias;
  final String? inboundAlias;
  final String listenAddress;
  final String destination;
  final bool returnsDirectly;

  const ServiceDirectRoute._(
      this.transport,
      this.method,
      this.path,
      this.port,
      this.timeoutMillis,
      this.operation,
      this.outboundAlias,
      this.inboundAlias,
      this.listenAddress,
      this.destination,
      this.returnsDirectly);

  factory ServiceDirectRoute._operationRoute(
    PortDirectRoute route,
    int deadlineMillis,
    OperationContract contract, {
    required bool returnsDirectly,
  }) =>
      ServiceDirectRoute._(
        route.transport,
        route.method,
        route.path,
        route.port,
        deadlineMillis,
        contract.wireOperation,
        route.outboundMaterial,
        route.inboundMaterial,
        route.listenAddress,
        route.destination,
        returnsDirectly,
      );

  static bool validMaterialAlias(String value) =>
      _alias.stringMatch(value) == value;

  static bool isDeclared(BlueprintObject object) =>
      object.attributes['kind'] == linkKind &&
      const {httpType, grpcType}
          .contains(object.attributes['connectionType']) &&
      object.attributes.containsKey('runtime');

  static String? runtimeFor(Object? type, Object? protocol) =>
      switch ((type, protocol)) {
        (httpType, 'HTTP') => httpRuntime,
        (httpType, 'HTTPS') => httpsRuntime,
        (grpcType, 'h2c') => grpcRuntime,
        (grpcType, 'TLS') => grpcTlsRuntime,
        _ => null,
      };

  static bool isEnabled(BlueprintObject object) =>
      isDeclared(object) &&
      object.attributes['runtime'] != null &&
      object.attributes['runtime'] ==
          runtimeFor(object.attributes['connectionType'],
              object.attributes['protocol']);

  static bool acceptsDestination(String value) {
    if (ServiceEndpointSecurity.tls.acceptsAddress(value)) {
      return value == 'localhost' ||
          ServiceEndpointSecurity.discoverableAddress(value);
    }
    return value.length <= 253 &&
        !_numericName.hasMatch(value) &&
        value.split('.').every((part) => _dnsLabel.stringMatch(part) == part);
  }

  /// 地址和传输能用于跨节点，实际节点归属由装配计划确定。
  bool get crossNode =>
      transport.encrypted &&
      !ServiceEndpointSecurity.isLoopbackAddress(listenAddress) &&
      !ServiceEndpointSecurity.isLoopbackAddress(destination);

  /// 供业务契约和装配报告共用的直连路由标识。
  String get routing => transport.encrypted
      ? 'fixed-tls-${transport.name}-route'
      : 'fixed-loopback-${transport.name}-route';

  /// 返回固定运行路径的修复说明，或在路径有效时返回 null。
  static String? httpPathIssue(Object? path) =>
      path is String && path.length <= 256 && _path.stringMatch(path) == path
          ? null
          : '运行接口需要固定路径，例如 /v1/resources；路径段使用字母、数字、下划线或连字符。';

  ({int port, String listenAddress, String destination}) get listenerSettings =>
      (port: port, listenAddress: listenAddress, destination: destination);

  Map<String, String> addressProperties(String target) => transport.encrypted
      ? {
          '$target.${transport.name}.listenAddress': listenAddress,
          '$target.${transport.name}.destination': destination,
        }
      : const {};

  String materialField(String linkId, {required bool outbound}) =>
      '${transport.name}.$linkId.${outbound ? 'outbound' : 'inbound'}.credentialsFile';

  static ServiceDirectRoute read(BlueprintObject object) {
    final a = object.attributes;
    final grpc = a['connectionType'] == grpcType;
    final protocol = a['protocol'];
    final encrypted = protocol == 'TLS' || protocol == 'HTTPS';
    final keys = {
      'kind',
      'connectionType',
      'runtime',
      'sourceRef',
      'targetRef',
      'protocol',
      'method',
      if (grpc) ...['service', 'rpcMode'] else 'path',
      'port',
      'timeoutMillis',
      'operation',
      ServiceCallLink.returnDirectlyField,
      'outboundMaterial',
      'inboundMaterial',
      if (encrypted) ...['listenAddress', 'destination'],
      'setting',
    };
    final source = a['sourceRef'], target = a['targetRef'];
    if (!isDeclared(object) ||
        !isEnabled(object) ||
        object.kind != 'link' ||
        object.scope != ScopeKind.project ||
        object.scopeRef != null ||
        !_callId.hasMatch(object.id) ||
        a.keys.any((key) => !keys.contains(key)) ||
        source is! String ||
        target is! String ||
        source == target ||
        !_callId.hasMatch(source) ||
        !_callId.hasMatch(target) ||
        object.refs.length != 2 ||
        !object.refs.contains(source) ||
        !object.refs.contains(target)) {
      throw const FormatException('直连装配需要明确的运行方式和两个不同的服务器，关系字段与引用必须一致。');
    }
    final method = a['method'], port = a['port'];
    final timeout = a.containsKey('timeoutMillis')
        ? a['timeoutMillis']
        : defaultTimeoutMillis;
    final operation = a['operation'];
    final path = grpc ? _grpcPath(a, method) : _httpPath(a, method);
    final listen =
        a.containsKey('listenAddress') ? a['listenAddress'] : loopback;
    final destination =
        a.containsKey('destination') ? a['destination'] : loopback;
    if (listen is! String ||
        !ServiceEndpointSecurity.tls.acceptsAddress(listen)) {
      throw const FormatException('接收端监听地址需要 IPv4、IPv6 或 localhost。');
    }
    if (destination is! String || !acceptsDestination(destination)) {
      throw const FormatException('调用目标需要证书覆盖的主机名或具体 IP。');
    }
    if (port is! int ||
        port < 1 ||
        port > 65535 ||
        timeout is! int ||
        timeout < 1 ||
        timeout > 300000) {
      throw const FormatException(
          '运行接口需要固定接收端端口（1–65535），可指定 1–300000 毫秒的请求期限。');
    }
    if (operation is! String || _callId.stringMatch(operation) != operation) {
      throw const FormatException('请填写接收方只读业务操作标识，例如 inspect。');
    }
    String? alias(String key) {
      final value = a[key];
      if (!a.containsKey(key) || value == '') return null;
      if (value is String && validMaterialAlias(value)) return value;
      throw const FormatException('直连需要有效的部署材料别名。');
    }

    return ServiceDirectRoute._(
        switch (protocol) {
          'HTTPS' => ServiceCallTransport.https,
          'TLS' => ServiceCallTransport.grpcTls,
          'h2c' => ServiceCallTransport.grpc,
          _ => ServiceCallTransport.http,
        },
        method as String,
        path,
        port,
        timeout,
        operation,
        alias('outboundMaterial'),
        alias('inboundMaterial'),
        ServiceEndpointSecurity.canonicalHost(listen),
        ServiceEndpointSecurity.canonicalHost(destination),
        _readReturnDirectly(a));
  }

  static String _httpPath(Map<String, Object?> a, Object? method) {
    if (!httpMethods.contains(method)) {
      throw const FormatException(httpMethodRequirement);
    }
    final path = a['path'];
    final issue = httpPathIssue(path);
    if (issue != null) throw FormatException(issue);
    return path as String;
  }

  static String _grpcPath(Map<String, Object?> a, Object? method) {
    if (a['rpcMode'] != grpcUnaryMode) {
      throw const FormatException(grpcModeRequirement);
    }
    return grpcUnaryPath(a['service'], method);
  }

  /// 服务和方法按既有一元路由约束转换为 gRPC 全路径。
  static String grpcUnaryPath(Object? service, Object? method) {
    if (service is! String ||
        _service.stringMatch(service) != service ||
        method is! String ||
        _rpcMethod.stringMatch(method) != method ||
        service.length + method.length > 240) {
      throw const FormatException('gRPC 运行需要一元调用和明确的服务全名及方法。');
    }
    return '/$service/$method';
  }
}
