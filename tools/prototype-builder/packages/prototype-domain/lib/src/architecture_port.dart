import 'models.dart';
import 'module_instance.dart';
import 'port_clickhouse_view.dart';
import 'port_nacos_csv_snapshot.dart';
import 'port_read_retry_policy.dart';
import 'port_request_governance.dart';
import 'port_state_owner_binding.dart';
import 'port_log_collection.dart';
import 'port_log_archive.dart';
import 'port_log_query.dart';
import 'service_call_link.dart';
import 'service_endpoint_security.dart';

enum PortDirection { consume, provide }

/// 关系方向表示发起方使用提供方的能力，响应不另存为反向关系。
enum PortInteraction {
  requestResponse('请求 / 响应'),
  oneWay('单向消息'),
  publishSubscribe('发布 / 订阅'),
  serverPush('推送'),
  pollWatch('轮询 / 监听'),
  resourceAccess('资源访问');

  const PortInteraction(this.label);
  final String label;
}

/// 执行方式由调用方声明，与传输及部署独立保存。
enum PortRequestExecution {
  asynchronous('async', '异步'),
  synchronous('sync', '同步等待');

  const PortRequestExecution(this.wireName, this.label);
  final String wireName;
  final String label;
}

enum PortRequestRouting { fixed, staticDirectory, nacosDirectory, leaseDirectory }

/// 明确启用的请求响应绑定。传输、执行方式和预算分别保存。
class PortRequestBinding {
  static const field = 'requestBinding';
  final int deadlineMillis;
  final PortHttpPostRoute? http;
  final PortGrpcUnaryRoute? grpc;
  final PortTcpFrameRoute? tcp;
  final PortWebSocketFrameRoute? websocket;
  final PortRequestExecution execution;
  final PortRequestRouting routing;
  final String? discoveryRef;
  final PortRequestGovernance? governance;
  final PortReadRetryPolicy? readRetry;
  final PortStateOwnerBinding? stateOwner;
  final ServiceCallTransport transport;
  final bool discoverTarget;
  final bool retryReadOnly;
  final bool returnsDirectly;

  PortRequestBinding(this.deadlineMillis,
      {this.http,
      this.grpc,
      this.tcp,
      this.websocket,
      this.routing = PortRequestRouting.fixed,
      this.discoveryRef,
      this.governance,
      this.readRetry,
      this.stateOwner,
      this.returnsDirectly = false,
      this.execution = PortRequestExecution.asynchronous})
      : discoverTarget = false,
        retryReadOnly = false,
        transport = http?.transport ??
            grpc?.transport ??
            tcp?.transport ??
            websocket?.transport ??
            ServiceCallTransport.inProcess {
    _validateDeadline(deadlineMillis);
    if ([http, grpc, tcp, websocket].whereType<PortDirectRoute>().length > 1) {
      throw const FormatException('请求绑定只能选择一种传输。');
    }
    if (returnsDirectly && (!transport.httpFamily ||
        execution != PortRequestExecution.asynchronous)) {
      throw const FormatException('类型化直接返回要求异步 HTTP 或 HTTPS POST 请求。');
    }
    if (routing != PortRequestRouting.fixed &&
        (tcp == null || execution != PortRequestExecution.asynchronous)) {
      throw const FormatException('目录选路需要异步回环 TCP 请求。');
    }
    if (governance != null &&
        (tcp == null || execution != PortRequestExecution.asynchronous)) {
      throw const FormatException('关系治理需要异步回环 TCP 请求。');
    }
    if (readRetry != null) {
      if (tcp == null ||
          execution != PortRequestExecution.asynchronous ||
          (routing != PortRequestRouting.fixed &&
              routing != PortRequestRouting.staticDirectory)) {
        throw const FormatException('显式只读重试需要固定或静态目录的异步回环 TCP 请求。');
      }
      readRetry!.validateDeadline(deadlineMillis);
    }
    if (stateOwner != null &&
        (transport != ServiceCallTransport.inProcess ||
            execution != PortRequestExecution.asynchronous)) {
      throw const FormatException('类型化权威状态绑定需要异步同进程或 Kafka 请求。');
    }
    if (routing == PortRequestRouting.nacosDirectory ||
        routing == PortRequestRouting.leaseDirectory
        ? discoveryRef == null || !ModuleInstanceSpec.isValidId(discoveryRef!)
        : discoveryRef != null) {
      throw const FormatException('动态目录需要独立的节点引用。');
    }
  }

  PortRequestBinding.kafka(this.deadlineMillis,
      {this.execution = PortRequestExecution.asynchronous, this.stateOwner,
      this.discoverTarget = false, this.retryReadOnly = false})
      : transport = ServiceCallTransport.kafka,
        returnsDirectly = false,
        routing = PortRequestRouting.fixed,
        discoveryRef = null,
        governance = null,
        readRetry = null,
        http = null,
        grpc = null,
        tcp = null,
        websocket = null {
    _validateDeadline(deadlineMillis);
    if (stateOwner != null && execution != PortRequestExecution.asynchronous) {
      throw const FormatException('类型化权威状态绑定需要异步 Kafka 请求。');
    }
    if ((discoverTarget || retryReadOnly) &&
        (stateOwner != null || execution != PortRequestExecution.asynchronous)) {
      throw const FormatException('Kafka 发现和安全重试只适用于异步无状态只读请求。');
    }
  }

  static void _validateDeadline(int deadlineMillis) {
    if (deadlineMillis < 1 || deadlineMillis > 300000) {
      throw const FormatException('请求期限需要 1–300000 毫秒。');
    }
  }

  factory PortRequestBinding.fromJson(Object? value) {
    if (value is! Map || value['deadlineMillis'] is! int) {
      throw const FormatException('运行绑定需要明确的执行方式和毫秒期限。');
    }
    final execution = switch (value['execution']) {
      'async' => PortRequestExecution.asynchronous,
      'sync' => PortRequestExecution.synchronous,
      _ => throw const FormatException('执行方式须为异步或同步等待。'),
    };
    if (value['transport'] == 'kafka') return _readKafka(value, execution);
    final directReturn = value[ServiceCallLink.returnDirectlyField];
    if (value.containsKey(ServiceCallLink.returnDirectlyField) &&
        ((value['transport'] != 'http' && value['transport'] != 'https') ||
            directReturn is! bool)) {
      throw const FormatException('HTTP 或 HTTPS POST 的直接返回需要布尔声明。');
    }
    final routing = switch (value['routing']) {
      null when !value.containsKey('routing') => PortRequestRouting.fixed,
      'staticDirectory' => PortRequestRouting.staticDirectory,
      'nacosDirectory' => PortRequestRouting.nacosDirectory,
      'leaseDirectory' => PortRequestRouting.leaseDirectory,
      _ => throw const FormatException('未知的请求选路方式。'),
    };
    final discovery = value['discoveryRef'];
    final governance = value.containsKey('governance')
        ? PortRequestGovernance.fromJson(value['governance'])
        : null;
    final readRetry = value.containsKey('readRetry')
        ? PortReadRetryPolicy.fromJson(value['readRetry'])
        : null;
    final stateOwner = value.containsKey('stateOwner')
        ? PortStateOwnerBinding.fromJson(value['stateOwner'])
        : null;
    final fieldCount = value.length -
        (governance == null ? 0 : 1) -
        (readRetry == null ? 0 : 1) -
        (stateOwner == null ? 0 : 1) -
        (directReturn == null ? 0 : 1);
    final dynamicDirectory = routing == PortRequestRouting.nacosDirectory ||
        routing == PortRequestRouting.leaseDirectory;
    if (routing != PortRequestRouting.fixed &&
        (value['transport'] != 'tcp' || !value.keys.every({
          'transport', 'execution', 'deadlineMillis', 'routing', 'route',
          if (dynamicDirectory) 'discoveryRef',
          if (governance != null) 'governance',
          if (readRetry != null) 'readRetry',
        }.contains) || (dynamicDirectory && discovery is! String))) {
      throw const FormatException('目录选路需要明确的回环 TCP 路由和对应节点。');
    }
    final route = switch (value['transport']) {
      'inProcess' when fieldCount == 3 => null,
      'http' when fieldCount == 4 =>
        PortHttpPostRoute.fromJson(value['route']),
      'https' when fieldCount == 4 =>
        PortHttpPostRoute.fromJson(value['route'], encrypted: true),
      'grpc' when fieldCount == 4 =>
        PortGrpcUnaryRoute.fromJson(value['route']),
      'grpcTls' when fieldCount == 4 =>
        PortGrpcUnaryRoute.fromJson(value['route'], encrypted: true),
      'tcp' when fieldCount == switch (routing) {
        PortRequestRouting.fixed => 4,
        PortRequestRouting.staticDirectory => 5,
        PortRequestRouting.nacosDirectory || PortRequestRouting.leaseDirectory => 6,
      } =>
        PortTcpFrameRoute.fromJson(value['route']),
      'websocket' when fieldCount == 4 =>
        PortWebSocketFrameRoute.fromJson(value['route']),
      _ => throw const FormatException(
          '请求绑定需要与同进程、HTTP/HTTPS POST、一元 gRPC、TCP、WebSocket 或 Kafka 匹配的字段。'),
    };
    return PortRequestBinding(value['deadlineMillis'] as int,
        http: route is PortHttpPostRoute ? route : null,
        grpc: route is PortGrpcUnaryRoute ? route : null,
        tcp: route is PortTcpFrameRoute ? route : null,
        websocket: route is PortWebSocketFrameRoute ? route : null,
        routing: routing,
        discoveryRef: discovery is String ? discovery : null,
        governance: governance,
        readRetry: readRetry,
        stateOwner: stateOwner,
        returnsDirectly: directReturn == true,
        execution: execution);
  }

  static PortRequestBinding _readKafka(Map value, PortRequestExecution execution) {
    if (!value.keys.every(const {
      'transport', 'execution', 'deadlineMillis', 'stateOwner',
      'discoverTarget', 'retryReadOnly',
    }.contains) ||
        ['discoverTarget', 'retryReadOnly'].any(
            (field) => value.containsKey(field) && value[field] is! bool)) {
      throw const FormatException('Kafka 请求绑定包含未知字段或无效的发现、重试声明。');
    }
    return PortRequestBinding.kafka(value['deadlineMillis'] as int,
        execution: execution,
        stateOwner: value.containsKey('stateOwner')
            ? PortStateOwnerBinding.fromJson(value['stateOwner']) : null,
        discoverTarget: value['discoverTarget'] == true,
        retryReadOnly: value['retryReadOnly'] == true);
  }

  PortFrameRoute? get frame => tcp ?? websocket;

  PortDirectRoute? get direct => http ?? grpc ?? frame;

  String get label => switch (transport) {
        ServiceCallTransport.https => 'HTTPS POST ${execution.label}',
        ServiceCallTransport.http => 'HTTP POST ${execution.label}',
        ServiceCallTransport.grpc => 'gRPC h2c ${execution.label}',
        ServiceCallTransport.grpcTls => 'gRPC TLS ${execution.label}',
        ServiceCallTransport.tcp => '回环 TCP ${execution.label}',
        ServiceCallTransport.websocket => '回环 WebSocket ${execution.label}',
        ServiceCallTransport.kafka => 'Kafka RPC ${execution.label}',
        ServiceCallTransport.inProcess => '同进程${execution.label}',
      };

  Map<String, Object> toJson() => {
        'transport': transport.name,
        'execution': execution.wireName,
        'deadlineMillis': deadlineMillis,
        if (routing != PortRequestRouting.fixed) 'routing': routing.name,
        if (discoveryRef != null) 'discoveryRef': discoveryRef!,
        if (governance case final policy?) 'governance': policy.toJson(),
        if (readRetry case final policy?) 'readRetry': policy.toJson(),
        if (stateOwner case final owner?) 'stateOwner': owner.toJson(),
        if (discoverTarget) 'discoverTarget': true,
        if (retryReadOnly) 'retryReadOnly': true,
        if (returnsDirectly) ServiceCallLink.returnDirectlyField: true,
        if (direct case final route?) 'route': route.toJson(),
      };
}

/// 直连部署约束与载荷类型独立。TLS 明确选择监听和证书覆盖的目标。
sealed class PortDirectRoute {
  final ServiceCallTransport transport;
  final int port;
  final String? outboundMaterial;
  final String? inboundMaterial;
  final String listenAddress;
  final String destination;

  PortDirectRoute._(
      this.transport, this.port, this.outboundMaterial, this.inboundMaterial,
      {String? listenAddress, String? destination})
      : listenAddress = _listen(listenAddress),
        destination = _target(destination) {
    if (port < 1 || port > 65535) {
      throw const FormatException('直连需要固定接收端端口（1–65535）。');
    }
    if ([outboundMaterial, inboundMaterial]
        .whereType<String>()
        .any((alias) => !ServiceDirectRoute.validMaterialAlias(alias))) {
      throw const FormatException('直连需要有效的部署材料别名。');
    }
  }

  static String _listen(String? value) {
    if (value == null) return ServiceDirectRoute.loopback;
    if (!ServiceEndpointSecurity.tls.acceptsAddress(value)) {
      throw const FormatException('接收端监听地址需要 IPv4、IPv6 或 localhost。');
    }
    return ServiceEndpointSecurity.canonicalHost(value);
  }

  static String _target(String? value) {
    if (value == null) return ServiceDirectRoute.loopback;
    if (!ServiceDirectRoute.acceptsDestination(value)) {
      throw const FormatException('调用目标需要证书覆盖的主机名或具体 IP。');
    }
    return ServiceEndpointSecurity.canonicalHost(value);
  }

  String get method;
  String get path;
  Map<String, Object> toJson();

  static Map<dynamic, dynamic> _read(Object? value, Set<String> fields,
      {required bool encrypted}) {
    final keys = {
      ...fields,
      'port',
      'outboundMaterial',
      'inboundMaterial',
      if (encrypted) ...['listenAddress', 'destination']
    };
    if (value is! Map ||
        !value.keys.every(keys.contains) ||
        value['port'] is! int ||
        fields.any((key) => value[key] is! String) ||
        (value.containsKey('outboundMaterial') &&
            value['outboundMaterial'] is! String) ||
        (value.containsKey('inboundMaterial') &&
            value['inboundMaterial'] is! String)) {
      throw const FormatException('直连路由需要与传输匹配的地址、端口和可选材料别名。');
    }
    if (encrypted &&
        (value['listenAddress'] is! String ||
            value['destination'] is! String)) {
      throw const FormatException('TLS 直连需要明确监听地址及调用目标。');
    }
    return value;
  }

  Map<String, Object> get _settings => {
        'port': port,
        if (transport.encrypted) ...{
          'listenAddress': listenAddress,
          'destination': destination
        },
        if (outboundMaterial case final alias?) 'outboundMaterial': alias,
        if (inboundMaterial case final alias?) 'inboundMaterial': alias,
      };
}

/// 受限的 HTTP POST 路由。
final class PortHttpPostRoute extends PortDirectRoute {
  @override
  final String path;

  PortHttpPostRoute(String path, int port,
      {String? outboundMaterial, String? inboundMaterial})
      : this._(ServiceCallTransport.http, path, port, outboundMaterial,
            inboundMaterial);

  PortHttpPostRoute.https(String path, int port,
      {required String listenAddress,
      required String destination,
      String? outboundMaterial,
      String? inboundMaterial})
      : this._(ServiceCallTransport.https, path, port, outboundMaterial,
            inboundMaterial,
            listenAddress: listenAddress, destination: destination);

  PortHttpPostRoute._(super.transport, this.path, super.port,
      super.outboundMaterial, super.inboundMaterial,
      {super.listenAddress, super.destination})
      : super._() {
    if (ServiceDirectRoute.httpPathIssue(path) case final issue?) {
      throw FormatException(issue);
    }
  }

  factory PortHttpPostRoute.fromJson(Object? value, {bool encrypted = false}) {
    final data = PortDirectRoute._read(value, {'path'}, encrypted: encrypted);
    return PortHttpPostRoute._(
        encrypted ? ServiceCallTransport.https : ServiceCallTransport.http,
        data['path'] as String,
        data['port'] as int,
        data['outboundMaterial'] as String?,
        data['inboundMaterial'] as String?,
        listenAddress: data['listenAddress'] as String?,
        destination: data['destination'] as String?);
  }

  @override
  String get method => 'POST';

  @override
  Map<String, Object> toJson() => {'path': path, ..._settings};
}

/// 服务名和方法独立于操作契约标识，传输使用一元 BytesValue。
final class PortGrpcUnaryRoute extends PortDirectRoute {
  final String service;
  @override
  final String method;
  @override
  final String path;

  PortGrpcUnaryRoute._(super.transport, this.service, this.method, super.port,
      super.outboundMaterial, super.inboundMaterial,
      {super.listenAddress, super.destination})
      : path = ServiceDirectRoute.grpcUnaryPath(service, method),
        super._();

  factory PortGrpcUnaryRoute.fromJson(Object? value, {bool encrypted = false}) {
    final data = PortDirectRoute._read(value, {'service', 'method'},
        encrypted: encrypted);
    return PortGrpcUnaryRoute._(
        encrypted ? ServiceCallTransport.grpcTls : ServiceCallTransport.grpc,
        data['service'] as String,
        data['method'] as String,
        data['port'] as int,
        data['outboundMaterial'] as String?,
        data['inboundMaterial'] as String?,
        listenAddress: data['listenAddress'] as String?,
        destination: data['destination'] as String?);
  }

  @override
  Map<String, Object> toJson() =>
      {'service': service, 'method': method, ..._settings};
}

/// 同机服务间签名帧的固定通道。
sealed class PortFrameRoute extends PortDirectRoute {
  static final _channel = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,95}$');
  final String channel;

  PortFrameRoute._(ServiceCallTransport transport, this.channel, int port,
      String? outboundMaterial, String? inboundMaterial)
      : super._(transport, port, outboundMaterial, inboundMaterial) {
    if (_channel.stringMatch(channel) != channel) {
      throw const FormatException('帧通道需要 1–96 位稳定 ASCII 标识。');
    }
  }

  static Map<dynamic, dynamic> _readFrame(Object? value) =>
      PortDirectRoute._read(value, {'channel'}, encrypted: false);

  @override
  String get method => 'FRAME';

  @override
  String get path => '/$channel';

  @override
  Map<String, Object> toJson() => {'channel': channel, ..._settings};
}

/// 同机 TCP 服务间直连。
final class PortTcpFrameRoute extends PortFrameRoute {
  PortTcpFrameRoute(String channel, int port,
      {String? outboundMaterial, String? inboundMaterial})
      : super._(ServiceCallTransport.tcp, channel, port, outboundMaterial,
            inboundMaterial);

  factory PortTcpFrameRoute.fromJson(Object? value) {
    final data = PortFrameRoute._readFrame(value);
    return PortTcpFrameRoute(data['channel'] as String, data['port'] as int,
        outboundMaterial: data['outboundMaterial'] as String?,
        inboundMaterial: data['inboundMaterial'] as String?);
  }
}

/// 同机 WebSocket 服务间直连。
final class PortWebSocketFrameRoute extends PortFrameRoute {
  PortWebSocketFrameRoute(String channel, int port,
      {String? outboundMaterial, String? inboundMaterial})
      : super._(ServiceCallTransport.websocket, channel, port, outboundMaterial,
            inboundMaterial);

  factory PortWebSocketFrameRoute.fromJson(Object? value) {
    final data = PortFrameRoute._readFrame(value);
    return PortWebSocketFrameRoute(
        data['channel'] as String, data['port'] as int,
        outboundMaterial: data['outboundMaterial'] as String?,
        inboundMaterial: data['inboundMaterial'] as String?);
  }
}

/// 设计端口可以属于服务、内部模块或外部组件。
class ArchitecturePort {
  final String id;
  final String name;
  final String ownerRef;
  final PortDirection direction;
  final String? contractRef;
  final String? transportBindingRef;

  const ArchitecturePort({
    required this.id,
    required this.name,
    required this.ownerRef,
    required this.direction,
    this.contractRef,
    this.transportBindingRef,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'ownerRef': ownerRef,
        'direction': direction.name,
        if (contractRef != null) 'contractRef': contractRef,
        if (transportBindingRef != null)
          'transportBindingRef': transportBindingRef,
      };

  factory ArchitecturePort.fromJson(Object? value) {
    const fields = {
      'id',
      'name',
      'ownerRef',
      'direction',
      'contractRef',
      'transportBindingRef',
    };
    if (value is! Map || !value.keys.every(fields.contains)) {
      throw const FormatException('端口声明存在未知字段。');
    }
    String readRef(String field) {
      final ref = value[field];
      if (ref is! String || !ModuleInstanceSpec.isValidId(ref)) {
        throw FormatException('端口的 $field 需要有效的稳定标识。');
      }
      return ref;
    }

    final name = value['name'];
    final direction = PortDirection.values
        .where((direction) => direction.name == value['direction'])
        .firstOrNull;
    if (name is! String || name.trim().isEmpty || direction == null) {
      throw const FormatException('端口需要非空名称和明确的提供或消费方向。');
    }
    return ArchitecturePort(
      id: readRef('id'),
      name: name,
      ownerRef: readRef('ownerRef'),
      direction: direction,
      contractRef:
          value.containsKey('contractRef') ? readRef('contractRef') : null,
      transportBindingRef: value.containsKey('transportBindingRef')
          ? readRef('transportBindingRef')
          : null,
    );
  }
}

typedef PortResourceSelection = ({
  PortResourceBinding binding,
  String? postgresqlTable,
  ClickHouseViewSelection? clickHouseView,
  NacosCsvSnapshotSelection? nacosCsvSnapshot,
});

/// 显式选择资源访问的实际消费接口。
enum PortResourceBinding {
  localCache('本地缓存借用'),
  redisCacheBackend('Redis 缓存后端'),
  postgresqlRepositoryBackend('PostgreSQL Repository 后端'),
  nacosPublication('Nacos 发布节点'),
  mongoRepositoryBackend('MongoDB Repository 后端'),
  clickHouseView('ClickHouse 只读视图'),
  nacosCsvSnapshot('Nacos CSV 配置来源');

  const PortResourceBinding(this.label);
  final String label;
  static const field = 'resourceBinding';
  static final _postgresqlTable = RegExp(r'^[a-z_][a-z0-9_]{0,62}$');
  static const _invalidTable = FormatException(
    'PostgreSQL 表名需要 1–63 位小写字母、数字或下划线，并以字母或下划线开头。',
  );

  static PortResourceBinding fromJson(Object? value) =>
      readSelection(value).binding;

  static PortResourceSelection readSelection(Object? value) {
    if (value is Map) {
      final binding = values.where((item) => item.name == value['kind']).firstOrNull;
      if (binding == clickHouseView && value.length == 2) {
        return (binding: clickHouseView, postgresqlTable: null, nacosCsvSnapshot: null,
          clickHouseView: ClickHouseViewSelection.fromJson(value['view']));
      }
      if (binding == nacosCsvSnapshot && value.length == 2) {
        return (binding: nacosCsvSnapshot, postgresqlTable: null, clickHouseView: null,
          nacosCsvSnapshot: NacosCsvSnapshotSelection.fromJson(value['snapshot']));
      }
      if (binding != null && binding != clickHouseView &&
          binding != nacosCsvSnapshot && value.length == 1) {
        return (binding: binding, postgresqlTable: null, clickHouseView: null, nacosCsvSnapshot: null);
      }
      if (binding == postgresqlRepositoryBackend && value.length == 2 &&
          value.containsKey('table')) {
        final table = value['table'];
        if (table is! String || _postgresqlTable.stringMatch(table) != table) {
          throw _invalidTable;
        }
        return (binding: postgresqlRepositoryBackend, postgresqlTable: table,
          clickHouseView: null, nacosCsvSnapshot: null);
      }
    }
    throw const FormatException('资源绑定需要已支持的类型。');
  }

  Map<String, Object> toJson({String? postgresqlTable, ClickHouseViewSelection? view,
      NacosCsvSnapshotSelection? snapshot}) {
    if ((this == clickHouseView) != (view != null)) {
      throw const FormatException('ClickHouse 视图配置需要明确选择只读资源绑定。');
    }
    if ((this == nacosCsvSnapshot) != (snapshot != null)) {
      throw const FormatException('Nacos CSV 配置来源需要明确选择资源绑定。');
    }
    if (postgresqlTable != null) {
      if (this != postgresqlRepositoryBackend) {
        throw const FormatException('只有 PostgreSQL 资源关系可选择表。');
      }
      if (_postgresqlTable.stringMatch(postgresqlTable) != postgresqlTable) {
        throw _invalidTable;
      }
    }
    return {'kind': name, if (postgresqlTable != null) 'table': postgresqlTable,
      if (view != null) 'view': view.toJson(),
      if (snapshot != null) 'snapshot': snapshot.toJson()};
  }
}

/// HTTP 入站方法和精确路径；只作用于当前已选监听和类型化操作。
final class PortHttpIngressRoute {
  final String method;
  final String path;

  PortHttpIngressRoute(this.method, this.path) {
    if (method != 'GET' && method != 'POST') {
      throw const FormatException('HTTP 入口方法需要 GET 或 POST。');
    }
    if (ServiceDirectRoute.httpPathIssue(path) case final issue?) {
      throw FormatException(issue);
    }
  }

  factory PortHttpIngressRoute.fromJson(Object? value) {
    if (value case {'method': final String method, 'path': final String path}
        when value.length == 2) {
      return PortHttpIngressRoute(method, path);
    }
    throw const FormatException('HTTP 入口需要明确的方法和固定路径。');
  }

  Map<String, Object> toJson() => {'method': method, 'path': path};
}

typedef PortIngressSelection = ({
  PortIngressBinding binding,
  PortHttpIngressRoute? http,
});

/// 由提供端口选择监听，继承入口的认证、执行和期限。
enum PortIngressBinding {
  listener('监听入口 · 异步');

  const PortIngressBinding(this.label);
  final String label;
  static const field = 'ingressBinding';

  static PortIngressBinding fromJson(Object? value) => readSelection(value).binding;

  static PortIngressSelection readSelection(Object? value) {
    if (value is Map && value['kind'] == listener.name &&
        value.keys.every(const {'kind', 'http'}.contains)) {
      return (binding: listener,
          http: value.containsKey('http') ? PortHttpIngressRoute.fromJson(value['http']) : null);
    }
    throw const FormatException('入口绑定需要明确选择监听。');
  }

  Map<String, Object> toJson({PortHttpIngressRoute? http}) => {
        'kind': name,
        if (http != null) 'http': http.toJson(),
      };
}

/// 由观察关系明确发布一个模块的只读指标快照。
final class PortObservationBinding {
  static const field = 'observationBinding';
  static const kind = 'prometheusHttp';
  final int port;

  String get label => 'Prometheus HTTP';

  PortObservationBinding(this.port) {
    if (port < 0 || port > 65535) {
      throw const FormatException('观察监听端口需要 0–65535。');
    }
  }

  factory PortObservationBinding.fromJson(Object? input) {
    if (input case {'kind': kind, 'port': final int port}
        when input.length == 2) {
      return PortObservationBinding(port);
    }
    throw const FormatException('观察绑定需要明确选择 Prometheus HTTP 和监听端口。');
  }

  Map<String, Object> toJson() => {'kind': kind, 'port': port};
}

/// 将安全管线处理后的日志单向发送到一个显式 Kafka 主题。
final class PortLogExportBinding {
  static const field = 'logExportBinding';
  static const kind = 'kafkaLog';
  static final _topic = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,248}$');

  final String topic;
  final int queueCapacity;
  final int deliveryTimeoutMillis;
  final int closeTimeoutMillis;

  PortLogExportBinding({
    required this.topic,
    required this.queueCapacity,
    required this.deliveryTimeoutMillis,
    required this.closeTimeoutMillis,
  }) {
    if (_topic.stringMatch(topic) != topic) {
      throw const FormatException('Kafka 日志主题需要 1–249 个字母、数字、点、下划线或连字符，以字母或数字开头。');
    }
    if (queueCapacity < 1 || queueCapacity > 1024) {
      throw const FormatException('日志发送队列需要 1–1024 条容量。');
    }
    if (deliveryTimeoutMillis < 1000 || deliveryTimeoutMillis > 60000 ||
        closeTimeoutMillis < 1 || closeTimeoutMillis > 60000) {
      throw const FormatException('日志发送期限需要 1000–60000 毫秒，关闭期限需要 1–60000 毫秒。');
    }
  }

  String get label => 'Kafka 日志出口';

  factory PortLogExportBinding.fromJson(Object? input) {
    if (input case {
      'kind': kind,
      'topic': final String topic,
      'queueCapacity': final int queue,
      'deliveryTimeoutMillis': final int delivery,
      'closeTimeoutMillis': final int close,
    } when input.length == 5) {
      return PortLogExportBinding(
        topic: topic,
        queueCapacity: queue,
        deliveryTimeoutMillis: delivery,
        closeTimeoutMillis: close,
      );
    }
    throw const FormatException('日志出口需要 Kafka 主题、队列容量、发送期限及关闭期限。');
  }

  Map<String, Object> toJson() => {
        'kind': kind,
        'topic': topic,
        'queueCapacity': queueCapacity,
        'deliveryTimeoutMillis': deliveryTimeoutMillis,
        'closeTimeoutMillis': closeTimeoutMillis,
      };
}

/// 单向消息与发布订阅的投递策略。
class PortMessageBinding {
  static const field = 'messageBinding';
  final int deadlineMillis;
  final bool viaKafka;

  PortMessageBinding(int deadlineMillis) : this._(deadlineMillis, false);

  PortMessageBinding.kafka(int deadlineMillis) : this._(deadlineMillis, true);

  PortMessageBinding._(this.deadlineMillis, this.viaKafka) {
    if (deadlineMillis < 1 || deadlineMillis > 300000) {
      throw const FormatException('消息期限需要 1–300000 毫秒。');
    }
  }

  factory PortMessageBinding.fromJson(Object? value) {
    if (value is! Map ||
        value.length != 4 ||
        value['execution'] != 'async' ||
        value['deadlineMillis'] is! int) {
      throw const FormatException('消息绑定需要传输、异步执行、投递语义和毫秒期限。');
    }
    final deadline = value['deadlineMillis'] as int;
    return switch ((value['transport'], value['delivery'])) {
      ('inProcess', 'at-most-once') => PortMessageBinding(deadline),
      ('kafka', 'broker-redelivery') => PortMessageBinding.kafka(deadline),
      _ => throw const FormatException('消息绑定的传输与投递语义不匹配。'),
    };
  }

  String get label => viaKafka ? 'Kafka 异步消息 · 可重新交付' : '同进程异步消息 · 至多一次';

  Map<String, Object> toJson() => {
        'transport': viaKafka ? 'kafka' : 'inProcess',
        'execution': 'async',
        'delivery': viaKafka ? 'broker-redelivery' : 'at-most-once',
        'deadlineMillis': deadlineMillis,
      };
}

/// 对 architecture.links 中设计端口关系的强类型读取与构造。
class ArchitecturePortLink {
  static const kind = 'portConnection';
  final BlueprintObject object;
  final String sourcePortRef;
  final String targetPortRef;
  final PortInteraction interaction;
  final String? viaRef;
  final PortRequestBinding? requestBinding;
  final PortResourceBinding? resourceBinding;
  final String? postgresqlTable;
  final ClickHouseViewSelection? clickHouseView;
  final NacosCsvSnapshotSelection? nacosCsvSnapshot;
  final PortIngressBinding? ingressBinding;
  final PortHttpIngressRoute? ingressHttp;
  final PortMessageBinding? messageBinding;
  final PortObservationBinding? observationBinding;
  final PortLogExportBinding? logExportBinding;
  final PortLogCollectionBinding? logCollectionBinding;
  final PortLogStorageBinding? logStorageBinding;
  final PortLogArchiveBinding? logArchiveBinding;
  final PortLogQueryBinding? logQueryBinding;

  const ArchitecturePortLink._(
    this.object,
    this.sourcePortRef,
    this.targetPortRef,
    this.interaction,
    this.viaRef,
    this.requestBinding,
    this.resourceBinding,
    this.postgresqlTable,
    this.clickHouseView,
    this.nacosCsvSnapshot,
    this.ingressBinding,
    this.ingressHttp,
    this.messageBinding,
    this.observationBinding,
    this.logExportBinding,
    this.logCollectionBinding,
    this.logStorageBinding,
    this.logArchiveBinding,
    this.logQueryBinding,
  );

  static bool isDeclared(BlueprintObject object) =>
      object.attributes['kind'] == kind;

  static ArchitecturePortLink? read(BlueprintObject object) {
    if (!isDeclared(object) ||
        object.kind != 'link' ||
        !ModuleInstanceSpec.isValidId(object.id) ||
        object.name.trim().isEmpty) {
      return null;
    }
    final source = object.attributes['sourcePortRef'];
    final target = object.attributes['targetPortRef'];
    final rawVia = object.attributes['viaRef'];
    final via = rawVia is String && ModuleInstanceSpec.isValidId(rawVia)
        ? rawVia
        : null;
    final interaction = PortInteraction.values
        .where((item) => item.name == object.attributes['interaction'])
        .firstOrNull;
    if (source is! String ||
        target is! String ||
        source == target ||
        interaction == null ||
        (object.attributes.containsKey('viaRef') && via == null) ||
        (via != null &&
            (via == source || via == target || !object.refs.contains(via))) ||
        !object.refs.contains(source) ||
        !object.refs.contains(target)) {
      return null;
    }
    PortRequestBinding? request;
    PortResourceBinding? resource;
    String? postgresqlTable;
    ClickHouseViewSelection? clickHouseView;
    NacosCsvSnapshotSelection? nacosCsvSnapshot;
    PortIngressBinding? ingress;
    PortHttpIngressRoute? ingressHttp;
    PortMessageBinding? message;
    PortObservationBinding? observation;
    PortLogExportBinding? logExport;
    PortLogCollectionBinding? logCollection;
    PortLogStorageBinding? logStorage;
    PortLogArchiveBinding? logArchive;
    PortLogQueryBinding? logQuery;
    final attributes = object.attributes;
    const bindingFields = {
      PortRequestBinding.field, PortResourceBinding.field,
      PortIngressBinding.field, PortMessageBinding.field,
      PortObservationBinding.field,
      PortLogExportBinding.field,
      PortLogCollectionBinding.field, PortLogStorageBinding.field,
      PortLogArchiveBinding.field,
      PortLogQueryBinding.field,
    };
    final bindingField = attributes.keys.where(bindingFields.contains).firstOrNull;
    if (bindingField != null) {
      const boundFields = {
        'kind',
        'sourcePortRef',
        'targetPortRef',
        'interaction',
      };
      final matchesInteraction = switch (bindingField) {
        PortResourceBinding.field =>
          interaction == PortInteraction.resourceAccess,
        PortMessageBinding.field => interaction == PortInteraction.oneWay ||
            interaction == PortInteraction.publishSubscribe,
        PortObservationBinding.field || PortLogCollectionBinding.field =>
          interaction == PortInteraction.pollWatch,
        PortLogStorageBinding.field || PortLogArchiveBinding.field =>
          interaction == PortInteraction.resourceAccess,
        PortLogExportBinding.field => interaction == PortInteraction.oneWay,
        _ => interaction == PortInteraction.requestResponse,
      };
      if (!matchesInteraction ||
          object.scope != ScopeKind.project ||
          object.scopeRef != null ||
          !attributes.keys.every((key) =>
              key == bindingField ||
              key == 'viaRef' ||
              boundFields.contains(key))) {
        return null;
      }
      try {
        final value = attributes[bindingField];
        switch (bindingField) {
          case PortRequestBinding.field:
            request = PortRequestBinding.fromJson(value);
          case PortResourceBinding.field:
            final selection = PortResourceBinding.readSelection(value);
            resource = selection.binding;
            postgresqlTable = selection.postgresqlTable;
            clickHouseView = selection.clickHouseView;
            nacosCsvSnapshot = selection.nacosCsvSnapshot;
          case PortIngressBinding.field:
            final selection = PortIngressBinding.readSelection(value);
            ingress = selection.binding;
            ingressHttp = selection.http;
          case PortMessageBinding.field:
            message = PortMessageBinding.fromJson(value);
          case PortObservationBinding.field:
            observation = PortObservationBinding.fromJson(value);
          case PortLogExportBinding.field:
            logExport = PortLogExportBinding.fromJson(value);
          case PortLogCollectionBinding.field:
            logCollection = PortLogCollectionBinding.fromJson(value);
          case PortLogStorageBinding.field:
            logStorage = PortLogStorageBinding.fromJson(value);
          case PortLogArchiveBinding.field:
            logArchive = PortLogArchiveBinding.fromJson(value);
          case PortLogQueryBinding.field:
            logQuery = PortLogQueryBinding.fromJson(value);
        }
      } on FormatException {
        return null;
      }
      final kafkaMessage = message?.viaKafka == true;
      if ((kafkaMessage && via == null) ||
          (via != null && !kafkaMessage && request?.transport != ServiceCallTransport.kafka)) {
        return null;
      }
    }
    final discovery = request?.discoveryRef;
    if (object.refs.length != 2 + (via == null ? 0 : 1) + (discovery == null ? 0 : 1) ||
        (discovery != null &&
            (discovery == source || discovery == target || !object.refs.contains(discovery)))) {
      return null;
    }
    return ArchitecturePortLink._(object, source, target, interaction, via,
        request, resource, postgresqlTable, clickHouseView, nacosCsvSnapshot, ingress, ingressHttp, message, observation, logExport,
        logCollection, logStorage, logArchive, logQuery);
  }

  static BlueprintObject create({
    required String id,
    required String name,
    required String sourcePortRef,
    required String targetPortRef,
    required PortInteraction interaction,
    String? viaRef,
  }) =>
      BlueprintObject(
        id: id,
        kind: 'link',
        name: name,
        scope: ScopeKind.project,
        refs: List.unmodifiable(
            [sourcePortRef, targetPortRef, if (viaRef != null) viaRef]),
        attributes: Map.unmodifiable({
          'kind': kind,
          'sourcePortRef': sourcePortRef,
          'targetPortRef': targetPortRef,
          'interaction': interaction.name,
          if (viaRef != null) 'viaRef': viaRef,
        }),
        status: const ObjectStatus(tool: ToolCapabilityState.plannable),
      );
}
