/// 模块实例拥有稳定 ID 和显式服务归属。名称、视图位置不参与引用。
class ModuleInstanceSpec {
  static const schemaVersion = '2.0.0';
  static const planningDefinitionRef = 'design.module';
  static const planningProviderRef = 'unbound';
  static const requestPortDefinitionRef = 'communication.request';
  static const requestPortProviderRef = 'typed.operation';
  static const messagePortDefinitionRef = 'communication.message';
  static const messagePortProviderRef = 'typed.message';
  static const otlpTraceDefinitionRef = 'observability.traceExport';
  static const otlpTraceProviderRef = 'otlp.http-loopback';
  static const nacosDiscoveryDefinitionRef = 'service.discovery';
  static const nacosDiscoveryProviderRef = 'nacos.service-publication';
  static const logCollectorDefinitionRef = 'observability.logCollector';
  static const logCollectorProviderRef = 'kafka.clickhouse-log';
  static const clickHouseViewDefinitionRef = 'data.viewQuery';
  static const clickHouseViewProviderRef = 'clickhouse.read-only-view';
  static final _idFormat = RegExp(r'^[a-zA-Z][a-zA-Z0-9_.-]{0,127}$');

  final String id;
  final String name;
  final String definitionRef;
  final String providerRef;
  final String ownerRef;
  final List<String> portRefs;

  /// R1 已接线字段为启动整数。缺少键表示继承目录或上级配置。
  final Map<String, int> configuration;

  ModuleInstanceSpec({
    required this.id,
    required this.name,
    required this.definitionRef,
    required this.providerRef,
    required this.ownerRef,
    Iterable<String> portRefs = const [],
    Map<String, int> configuration = const {},
  })  : portRefs = List.unmodifiable(portRefs),
        configuration = Map.unmodifiable(configuration);

  static bool isValidId(String id) => _idFormat.stringMatch(id) == id;

  /// 规划模块有显式类型和归属，可连设计端口，等待绑定运行实现。
  bool get isPlanningOnly =>
      definitionRef == planningDefinitionRef &&
      providerRef == planningProviderRef;

  bool get isRequestPortModule =>
      definitionRef == requestPortDefinitionRef &&
      providerRef == requestPortProviderRef;

  bool get isMessagePortModule =>
      definitionRef == messagePortDefinitionRef &&
      providerRef == messagePortProviderRef;

  bool get isPortModule => isRequestPortModule || isMessagePortModule;

  bool get isOtlpTrace => definitionRef == otlpTraceDefinitionRef &&
      providerRef == otlpTraceProviderRef;

  bool get isNacosDiscovery => definitionRef == nacosDiscoveryDefinitionRef &&
      providerRef == nacosDiscoveryProviderRef;

  bool get isLogCollector => definitionRef == logCollectorDefinitionRef &&
      providerRef == logCollectorProviderRef;

  bool get isClickHouseView => definitionRef == clickHouseViewDefinitionRef &&
      providerRef == clickHouseViewProviderRef;

  /// 显式绑定规划模块，保留现有端口及对稳定 ID 的引用。
  ModuleInstanceSpec bindRequestPorts() =>
      _bindPorts(requestPortDefinitionRef, requestPortProviderRef);

  ModuleInstanceSpec bindMessagePorts() =>
      _bindPorts(messagePortDefinitionRef, messagePortProviderRef);

  ModuleInstanceSpec _bindPorts(String definition, String provider) {
    if (!isPlanningOnly || configuration.isNotEmpty) {
      throw const FormatException('只能绑定没有启动参数的规划模块。');
    }
    return ModuleInstanceSpec(
      id: id,
      name: name,
      definitionRef: definition,
      providerRef: provider,
      ownerRef: ownerRef,
      portRefs: portRefs,
    );
  }

  ModuleInstanceSpec withName(String name) => ModuleInstanceSpec(
        id: id,
        name: name,
        definitionRef: definitionRef,
        providerRef: providerRef,
        ownerRef: ownerRef,
        portRefs: portRefs,
        configuration: configuration,
      );

  ModuleInstanceSpec withConfiguration(Map<String, int> overrides) =>
      ModuleInstanceSpec(
        id: id,
        name: name,
        definitionRef: definitionRef,
        providerRef: providerRef,
        ownerRef: ownerRef,
        portRefs: portRefs,
        configuration: overrides,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'definitionRef': definitionRef,
        'providerRef': providerRef,
        'ownerRef': ownerRef,
        'portRefs': portRefs,
        'configuration': configuration,
      };

  factory ModuleInstanceSpec.fromJson(Object? value) {
    const fields = {
      'id',
      'name',
      'definitionRef',
      'providerRef',
      'ownerRef',
      'portRefs',
      'configuration',
    };
    if (value is! Map ||
        value.length != fields.length ||
        !value.keys.every(fields.contains)) {
      throw const FormatException('模块实例存在缺失或未知字段。');
    }
    String readRef(String key) {
      final field = value[key];
      if (field is! String || !isValidId(field)) {
        throw FormatException('模块实例的 $key 需要有效的稳定标识。');
      }
      return field;
    }

    final name = value['name'];
    final ports = value['portRefs'];
    final config = value['configuration'];
    if (name is! String ||
        name.trim().isEmpty ||
        ports is! List ||
        ports.any((port) => port is! String || !isValidId(port)) ||
        ports.toSet().length != ports.length ||
        config is! Map ||
        config.entries
            .any((entry) => entry.key is! String || entry.value is! int)) {
      throw const FormatException('模块实例需要名称、唯一端口引用和整数配置。');
    }
    return ModuleInstanceSpec(
      id: readRef('id'),
      name: name,
      definitionRef: readRef('definitionRef'),
      providerRef: readRef('providerRef'),
      ownerRef: readRef('ownerRef'),
      portRefs: ports.cast<String>(),
      configuration: Map<String, int>.from(config),
    );
  }
}
