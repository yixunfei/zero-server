import 'models.dart';

/// 外部 Kafka 的逻辑身份。连接材料由服务持有，画板只保存公开的连接约束。
class ServiceKafkaBroker {
  static const purpose = 'serviceKafkaRpc';
  static const diagnosticCode = 'SERVICE-BROKER-01';
  static final _endpoint =
      RegExp(r'^[A-Za-z0-9][A-Za-z0-9.-]{0,252}:[0-9]{1,5}$');
  static final _clusterId = RegExp(r'^[A-Za-z0-9_-]{22}$');

  final BlueprintObject object;
  final String? bootstrap;
  final bool automatic;
  final Map<String, String> environmentBootstrap;
  final String? environmentRef;

  const ServiceKafkaBroker._(
      this.object, this.bootstrap, this.automatic, this.environmentBootstrap,
      [this.environmentRef]);

  String get id => object.id;
  String get name => object.name;
  String? get expectedClusterId => object.attributes['expectedClusterId'] as String?;
  static bool acceptsClusterId(String value) => _clusterId.stringMatch(value) == value;
  bool get hasEnvironmentOverride =>
      environmentBootstrap.containsKey(environmentRef);

  ServiceKafkaBroker forEnvironment(String? environment) =>
      ServiceKafkaBroker._(
          object,
          environmentBootstrap[environment] ??
              object.attributes['bootstrap'] as String?,
          automatic,
          environmentBootstrap,
          environment);

  static bool isBroker(BlueprintObject object) =>
      object.kind == 'component' && object.attributes['purpose'] == purpose;

  /// 与部署材料格式一致，避免生成运行时不会接受的地址。
  static bool acceptsBootstrap(String value) {
    if (value.length > 2048) return false;
    final entries = value.split(',');
    return entries.length <= 16 &&
        entries.every((entry) {
          if (_endpoint.stringMatch(entry) != entry) return false;
          final port = int.parse(entry.substring(entry.lastIndexOf(':') + 1));
          return port > 0 && port <= 65535;
        });
  }

  static ServiceKafkaBroker? read(BlueprintObject object) {
    if (!isBroker(object)) return null;
    final attributes = object.attributes;
    final bootstrap = attributes['bootstrap'];
    final automatic = attributes['automatic'];
    final environments = attributes['environmentBootstrap'];
    final clusterId = attributes['expectedClusterId'];
    if (object.name.trim().isEmpty ||
        object.scope != ScopeKind.project ||
        object.scopeRef != null ||
        object.refs.isNotEmpty ||
        attributes['runtime'] != 'external' ||
        attributes['provider'] != 'kafka' ||
        attributes['health'] != 'rpc-topic-readiness' ||
        attributes.keys.any((key) => !const {
              'purpose',
              'runtime',
              'provider',
              'health',
              'bootstrap',
              'environmentBootstrap',
              'expectedClusterId',
              'automatic',
            }.contains(key)) ||
        (attributes.containsKey('bootstrap') &&
            (bootstrap is! String || !acceptsBootstrap(bootstrap))) ||
        (attributes.containsKey('automatic') && automatic != true) ||
        (attributes.containsKey('expectedClusterId') &&
            (clusterId is! String || !acceptsClusterId(clusterId))) ||
        (attributes.containsKey('environmentBootstrap') &&
            (environments is! Map ||
                environments.entries.any((entry) =>
                    entry.key is! String ||
                    entry.key.toString().isEmpty ||
                    entry.value is! String ||
                    !acceptsBootstrap(entry.value as String))))) {
      throw const FormatException(
          'Kafka 节点需要独立的外部组件声明，地址使用 host:port 逗号列表，集群 ID 使用 Kafka 返回的 22 位标识。');
    }
    return ServiceKafkaBroker._(
        object,
        bootstrap as String?,
        automatic == true,
        environments == null
            ? const {}
            : Map.unmodifiable((environments as Map).cast<String, String>()));
  }
}
