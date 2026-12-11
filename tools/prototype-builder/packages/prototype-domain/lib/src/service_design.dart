import 'models.dart';
import 'runtime_boundary.dart';

/// 服务职责的位置，与物理部署和玩家是否彼此可见无关。
enum ServiceRuntimeLocation {
  local('用户本地', '随本地程序执行，不因此创建远端监听或登录服务。'),
  server('服务器', '由远端服务进程执行，入口必须验证调用者身份。');

  const ServiceRuntimeLocation(this.label, this.description);
  final String label;
  final String description;
}

/// 可运行进程可声明稳定的节点标识，同一标识表示同一部署机器。
const serviceProcessNodeField = 'nodeId';
const serviceProcessEnvironmentField = 'environmentRef';
final _serviceNodeId = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$');

/// 校验节点标识并归一大小写，避免同一机器被分成两个监听空间。
String parseServiceProcessNodeId(Object? raw) {
  if (raw is! String || _serviceNodeId.stringMatch(raw) != raw) {
    throw const FormatException('部署节点标识须为 1–64 位字母、数字、点、横线或下划线，首位为字母或数字。');
  }
  return raw.toLowerCase();
}

/// 缺字段表示未分配。无效的显式值由调用方定位到原部署对象。
String? serviceProcessNodeId(BlueprintObject process) =>
    process.attributes.containsKey(serviceProcessNodeField)
        ? parseServiceProcessNodeId(process.attributes[serviceProcessNodeField])
        : null;

/// 可由职责编辑器放置服务的进程，记录承载职责和可选的部署节点、环境。
bool isSimpleServiceProcess(BlueprintObject deployment) =>
    deployment.kind == 'deployment' &&
    deployment.scope == ScopeKind.deployment &&
    deployment.scopeRef == null &&
    deployment.attributes.keys
        .every(const {
          'roleRefs',
          serviceProcessNodeField,
          serviceProcessEnvironmentField,
        }.contains);

/// 两份既有引用都供审查使用，实际装配会核对它们的一致性。
bool deploymentReferencesRole(BlueprintObject deployment, String roleId) {
  final roles = deployment.attributes['roleRefs'];
  return deployment.refs.contains(roleId) ||
      (roles is List && roles.contains(roleId));
}

/// 既有 architecture.roles 的类型化视图，不维护第二份服务列表。
///
/// 稳定 role.id 用于所有引用，name 只用于显示。serviceFeatures 是服务实际
/// 承担的职责，运行边界中的 onlineCapabilities 是需求，装配层核对二者覆盖。
/// 本地也可复用 userData/statePush；枚举 ID 不代表必须取得网络资源。
class ServiceDesign {
  static const localCacheAttribute = 'localCache';
  static const discoveryAttribute = 'nacosDiscovery';
  static const otlpTraceAttribute = 'otlpTrace';

  final BlueprintObject role;
  final ServiceRuntimeLocation location;
  final Set<OnlineCapability> features;
  final bool _hasNacosModule;

  ServiceDesign({
    required this.role,
    required this.location,
    required Iterable<OnlineCapability> features,
    bool hasNacosModule = false,
  }) : features = Set.unmodifiable(features),
       _hasNacosModule = hasNacosModule;

  String get id => role.id;
  String get name => role.name;
  bool get remote => location == ServiceRuntimeLocation.server;
  bool get localCache => role.attributes[localCacheAttribute] == true;
  bool get nacosDiscovery => _hasNacosModule || role.attributes[discoveryAttribute] == true;
  bool get otlpTrace => role.attributes[otlpTraceAttribute] == true;

  BlueprintObject toRole() => role.copyWith(attributes: {
        ...role.attributes,
        'runtimeLocation': location.name,
        'serviceFeatures': [
          for (final feature in OnlineCapability.values)
            if (features.contains(feature)) feature.name,
        ],
      });

  /// 旧角色缺少两项新字段时返回 null；部分声明或未知值明确拒绝。
  static ServiceDesign? read(BlueprintObject role, {bool hasNacosModule = false}) {
    final attrs = role.attributes;
    if (!attrs.containsKey('runtimeLocation') &&
        !attrs.containsKey('serviceFeatures')) return null;
    final locations = ServiceRuntimeLocation.values
        .where((value) => value.name == attrs['runtimeLocation']);
    final raw = attrs['serviceFeatures'];
    if (locations.length != 1 ||
        raw is! List ||
        raw.toSet().length != raw.length) {
      throw const FormatException('服务需要明确的运行位置和不重复的职责列表。');
    }
    if (attrs.containsKey(localCacheAttribute) &&
        attrs[localCacheAttribute] is! bool) {
      throw const FormatException('本地缓存开关需要布尔值。', localCacheAttribute);
    }
    if (attrs.containsKey(discoveryAttribute) &&
        attrs[discoveryAttribute] is! bool) {
      throw const FormatException('Nacos 发现开关需要布尔值。', discoveryAttribute);
    }
    if (attrs.containsKey(otlpTraceAttribute) &&
        attrs[otlpTraceAttribute] is! bool) {
      throw const FormatException('本机 OTLP 出口开关需要布尔值。', otlpTraceAttribute);
    }
    final features = <OnlineCapability>[];
    for (final item in raw) {
      final matches = OnlineCapability.values.where((v) => v.name == item);
      if (matches.length != 1) {
        throw const FormatException('服务包含未知职责，请核对设计版本。');
      }
      features.add(matches.single);
    }
    return ServiceDesign(role: role, location: locations.single,
        features: features, hasNacosModule: hasNacosModule);
  }
}
