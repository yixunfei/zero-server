import 'package:prototype_domain/prototype_domain.dart';
import 'account_access_example.dart';
import 'wallet_ledger_example.dart';

/// 首批运行配方实际消费的候选，未知候选保留在设计中但阻止运行生成。
const runtimeProfileCandidates = <String, Set<String>>{
  'AUTH.SOURCE': {'guest'},
  'AUTH.SERVER': {'同进程'},
  'AUTH.SESSION': {'内存 opaque'},
  'NET.TRANSPORT': {'WebSocket'},
  'NET.FRAMEWORK': {'Netty'},
  'PROTO.SERIALIZATION': {'JSON'},
  'PROTO.GEN': {'手写映射'},
  'PROTO.GEN.TARGET': {'Java'},
  'PROTO.SYNC': {'请求响应', '状态快照'},
  'DATA.STORE': {'内存'},
  'BUILD.SYSTEM': {'Maven'},
  'BUILD.CONTAINER': {'原生 Java 显式组合'},
  'BUILD.MODULE': {'单模块分包'},
  'BUILD.PROCESS': {'单 main'},
  'BUILD.QUALITY': {'JUnit'},
};

/// 一组配方支持规则；不是完整目录的实现声明。
class RuntimeProfileSupport {
  const RuntimeProfileSupport();

  /// 返回尚不能落地的设计项，纯计算、有序、可为空，不改变输入。
  List<String> issues(BlueprintDocument blueprint, {required bool identity}) {
    final result = <String>[];
    final candidates = usesWalletLedger(blueprint)
        ? {
            ...runtimeProfileCandidates,
            'AUTH.SOURCE': {'账号密码'},
            'AUTH.SERVER': {'独立 Login'},
            'AUTH.SESSION': {'Redis opaque'},
            'AUTH.ACCOUNT': {'单身份账户'},
            'DATA.STORE': {'PostgreSQL', 'Redis', 'MongoDB'},
            'BUILD.PROCESS': {'多入口', '每职责进程'}
          }
        : usesAccountAccess(blueprint)
            ? {
                ...runtimeProfileCandidates,
                'AUTH.SOURCE': {'账号密码'},
                'AUTH.SERVER': {'独立 Login'},
                'AUTH.SESSION': {'Redis opaque'},
                'AUTH.ACCOUNT': {'单身份账户'},
                'DATA.STORE': {'PostgreSQL', 'Redis'},
                'BUILD.PROCESS': {'多入口', '每职责进程'}
              }
            : runtimeProfileCandidates;
    for (final selection in blueprint.selections) {
      if (selection.scope != ScopeKind.project ||
          (selection.scopeRef != blueprint.project.id &&
              selection.scopeRef != 'project')) {
        result.add('选项 ${selection.optionId} 的局部作用域尚未映射到当前固定运行方案。');
      }
      final allowed = candidates[selection.optionId] ?? const <String>{};
      final unsupported =
          selection.values.where((value) => !allowed.contains(value));
      if (unsupported.isNotEmpty ||
          (selection.optionId.startsWith('AUTH.') && !identity)) {
        result.add(
            '选项 ${selection.optionId} 的选择尚未接入当前运行方案：${selection.values.join('、')}。');
      }
    }
    // 首批固定为单进程；不能把显式部署、网络或组件图静默压缩成模板。
    final architecture = blueprint.architecture;
    final owners =
        blueprint.requirements.nodes.map((node) => node.ownerRef).toSet();
    final extraRoles =
        architecture.roles.where((role) => !owners.contains(role.id));
    if (extraRoles.isNotEmpty) {
      result.add(
          '以下职责尚无已接入的需求契约：${extraRoles.map((role) => role.id).join('、')}。');
    }
    for (final requirement in blueprint.requirements.nodes) {
      final profile = requirement.attributes['runtimeProfile'];
      if (profile != null &&
          profile != accountRoomProfileId &&
          profile != walletLedgerProfileId &&
          profile != walletOutboxDeliveryProfileId) {
        result.add('需求 ${requirement.id} 的运行方案 $profile 尚未实现。');
      }
      final contract = requirement.attributes['contract'];
      if (contract is Map && contract.isNotEmpty) {
        result.add('需求 ${requirement.id} 声明了自定义契约，必须完成实现适配后才能替代固定房间配方。');
      }
    }
    final modeled = [
      ...architecture.regions,
      ...architecture.deployments,
      ...architecture.instanceGroups,
      ...architecture.endpoints,
      ...architecture.links,
      ...architecture.protocols,
      ...architecture.dataDomains,
      ...architecture.configSets,
      ...architecture.executionDomains,
      ...architecture.pools,
      ...architecture.tasks,
      ...architecture.integrations,
      ...architecture.environments,
      ...architecture.placements,
      ...architecture.messageContracts,
      ...architecture.components,
    ];
    if (modeled.isNotEmpty) {
      result.add(
          '显式架构对象尚未映射到当前运行方案：${modeled.map((item) => item.id).take(5).join('、')}。'
          '请保留设计并导出计划资料包，不能以固定单进程方案代替这些对象。');
    }
    for (final value in blueprint.configuration) {
      if (!identity ||
          value.path != 'auth.sessions[].ttl' ||
          value.scope != ScopeKind.project ||
          (value.scopeRef != null && value.scopeRef != blueprint.project.id) ||
          value.changeMode != 'startup' ||
          value.sensitive) {
        result.add('配置 ${value.path} 的作用域或生效方式尚未接入运行生成。');
      }
    }
    if (identity) {
      try {
        sessionTtlMillis(blueprint);
      } on FormatException catch (error) {
        result.add(error.message);
      }
    }
    return List.unmodifiable(result);
  }

  /// 读取明确的工程级会话 TTL；支持整数单位或 15min 等时长，不接受模糊单位。
  /// 默认 15 分钟；原型限定 1 毫秒至 24 小时，非法值抛出 FormatException。
  int sessionTtlMillis(BlueprintDocument blueprint) {
    final values = blueprint.configuration
        .where((value) => value.path == 'auth.sessions[].ttl')
        .toList();
    if (values.isEmpty) return 900000;
    if (values.length != 1) throw const FormatException('会话 TTL 只能有一个工程级生效值。');
    final config = values.single;
    num? amount;
    String? unit = config.unit;
    if (config.value is int) {
      amount = config.value as int;
    } else if (config.value is String) {
      final match =
          RegExp(r'^(\d+)(ms|s|min|h)$').firstMatch(config.value as String);
      if (match != null && (unit == null || unit == match.group(2))) {
        amount = int.tryParse(match.group(1)!);
        unit = match.group(2);
      }
    }
    const multipliers = {'ms': 1, 's': 1000, 'min': 60000, 'h': 3600000};
    final multiplier = multipliers[unit];
    if (amount == null || multiplier == null) {
      throw const FormatException('会话 TTL 必须是带 ms/s/min/h 单位的正整数时长。');
    }
    final millis = amount * multiplier;
    if (millis <= 0 || millis > 86400000)
      throw const FormatException('本地会话 TTL 必须在 1ms 到 24h 内。');
    return millis.toInt();
  }
}
