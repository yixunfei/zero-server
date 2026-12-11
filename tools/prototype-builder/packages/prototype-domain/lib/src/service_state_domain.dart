import 'data_scope.dart';
import 'models.dart';
import 'service_design.dart';

/// 通用服务的权威状态声明；是 dataDomains 的视图，不复制可编辑清单。
///
/// 与用户数据等业务能力无关。该类型只描述装配需求，不能据此声称 provider
/// 或远程写入已经接通；共享装配计划决定运行准入。
class ServiceStateDomain {
  static const purpose = 'serviceState';

  /// 分配游标随蓝图保存；移除后不复用旧持久资源ID，不是另一份状态域清单。
  static const allocationExtension = 'serviceStateNextId';
  static const maximumAllocationCursor = 1000000000;

  /// 旧蓝图未保存游标时从1开始并检查已有引用；显式非法值不能当作缺省。
  /// 上界表示标识空间耗尽，可保存但不再分配；不因此复用已移除标识。
  static int readAllocationCursor(Map<String, dynamic> extensions) {
    if (!extensions.containsKey(allocationExtension)) return 1;
    final value = extensions[allocationExtension];
    if (value is! int || value < 1 || value > maximumAllocationCursor) {
      throw const FormatException('状态标识分配记录无效，不能猜测或复用旧数据标识；原设计保留。');
    }
    return value;
  }

  static const provider = 'postgresql-fenced';
  static const implementation = 'zero-ownership-postgresql';
  static const resourceType = 'service-state';
  static const diagnosticCode = 'SERVICE-STATE-01';
  static const diagnosticLabel = '服务状态需要修正';
  static const label = '持久服务状态';
  static const providerLabel = 'PostgreSQL 原子提交';
  static const healthDescription = '启动时连接数据库、取得租约并恢复状态；'
      '续约失败即停止写入，不自动接管或回退内存。';
  static const description = '一个服务负责一份有版本的状态，状态变更与原响应一起持久化；'
      '不要求房间或跨进程消息通道。业务提供纯变更规则，框架负责连接、租约和关闭。'
      '$healthDescription';

  final BlueprintObject object;
  final String owner;
  final String component;

  /// 销毁后重建须显式改变代际，不能按启动次数或显示名称自动变化。
  final int generation;
  final String? dataScopeRef;

  const ServiceStateDomain._(
      this.object, this.owner, this.component, this.generation, this.dataScopeRef);

  String get id => object.id;
  String get name => object.name;

  /// 校验实际架构中的唯一身份、双向归属和来源；供准入与展示共同使用。
  /// 这里只确认声明符合已实现契约，不代表外部数据库当前可用。
  DataScope? requireBinding(ArchitectureBlueprint architecture) {
    final counts = <String, int>{};
    for (final candidate in architecture.allObjects) {
      counts.update(candidate.id, (count) => count + 1, ifAbsent: () => 1);
    }
    final owners = architecture.roles.where((role) => role.id == owner);
    if (counts[id] != 1 ||
        counts[owner] != 1 ||
        counts[component] != 1 ||
        owners.length != 1 ||
        ServiceDesign.read(owners.single)?.remote != true) {
      throw const FormatException('服务状态需要唯一的数据域、明确的服务器职责和存储来源；不能猜测失效或重复引用。');
    }
    final ownership = owners.single.attributes['stateOwnerFor'];
    final claimants = architecture.roles.where((role) {
      final claims = role.attributes['stateOwnerFor'];
      return claims == id || claims is List && claims.contains(id);
    });
    if (ownership is! List ||
        ownership.any((value) => value is! String) ||
        ownership.toSet().length != ownership.length ||
        !ownership.contains(id) ||
        claimants.length != 1 ||
        claimants.single.id != owner) {
      throw const FormatException('数据域与负责服务的状态归属不一致，请在服务职责中修正；不会自动接管或删除原状态。');
    }
    final components =
        architecture.components.where((source) => source.id == component);
    if (components.length != 1) {
      throw const FormatException('服务状态的存储来源不存在或存在歧义。');
    }
    requireComponent(components.single);
    return dataScopeRef == null
        ? null
        : DataScope.require(architecture, dataScopeRef!);
  }

  /// 非通用状态域返回 null；本类声明的未知字段、歧义引用或 provider 拒绝。
  /// 不将旧用户数据域升级成持久状态，也不回退为内存。
  static ServiceStateDomain? read(BlueprintObject object) {
    final attributes = object.attributes;
    if (attributes['purpose'] != purpose) return null;
    const allowed = {
      'purpose',
      'ownerRef',
      'componentRef',
      'generation',
      'dataScopeRef',
      'regionScope',
      'provider',
      'implementationRef',
      'generationMode',
    };
    final owner = attributes['ownerRef'];
    final component = attributes['componentRef'];
    final generation = attributes['generation'];
    final scope = attributes['dataScopeRef'];
    final identifier = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,95}$');
    if (object.kind != 'dataDomain' ||
        object.name.trim().isEmpty ||
        object.name.length > 128 ||
        !identifier.hasMatch(object.id) ||
        attributes.keys.toSet().difference(allowed).isNotEmpty ||
        owner is! String ||
        !identifier.hasMatch(owner) ||
        component is! String ||
        !identifier.hasMatch(component) ||
        {object.id, owner, component}.length != 3 ||
        generation is! int ||
        generation < 0 ||
        (attributes.containsKey('dataScopeRef') &&
            (scope is! String || !identifier.hasMatch(scope))) ||
        object.scope != ScopeKind.role ||
        object.scopeRef != owner ||
        object.refs.length != (scope == null ? 2 : 3) ||
        (scope != null && !object.refs.contains(scope)) ||
        object.refs.toSet().length != object.refs.length ||
        !object.refs.contains(owner) ||
        !object.refs.contains(component) ||
        attributes['regionScope'] != 'service' ||
        attributes['provider'] != provider ||
        attributes['implementationRef'] != implementation ||
        attributes['generationMode'] != 'runtime') {
      throw const FormatException('服务状态需要1至128字符的名称、明确且一致的负责服务、存储来源和非负整数代际；'
          '当前声明使用PostgreSQL原子提交，不允许未知字段或隐式内存回退。');
    }
    return ServiceStateDomain._(
        object, owner, component, generation, scope as String?);
  }

  /// 同一来源约束供准入和编辑使用，不覆盖未知的来源属性。
  void requireComponent(BlueprintObject source) {
    final attributes = source.attributes;
    if (source.id != component ||
        source.kind != 'component' ||
        source.scope != ScopeKind.role ||
        source.scopeRef != owner ||
        source.refs.length != 1 ||
        source.refs.single != owner ||
        attributes.keys
            .toSet()
            .difference({'runtime', 'provider', 'ownerRef'}).isNotEmpty ||
        attributes['runtime'] != 'external' ||
        attributes['provider'] != provider ||
        attributes['ownerRef'] != owner) {
      throw const FormatException(
          '状态存储必须明确绑定同一服务和PostgreSQL原子提交来源；未知参数或其他来源不会被忽略。');
    }
  }
}
