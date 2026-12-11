import 'dart:convert';

import 'package:prototype_domain/prototype_domain.dart';
import 'generation_default_scheme.dart';

import 'account_access_example.dart';
import 'config_csv_schema.dart';
import 'identity_access_example.dart';
import 'monitor_schema.dart';
import 'project_generation.dart';
import 'room_lifecycle_example.dart';
import 'runtime_profile_support.dart';
import 'account_room_features.dart';

export 'account_room_features.dart';

/// 组合需求节点，标识整条 W5 组合而不是某一项能力。
const accountRoomCompositionRequirementId = 'account-room.runtime';

/// 无状态的组合根归属角色；不拥有业务状态。
const accountRoomRootRoleId = 'role.account-room-root';

/// 游戏进程内监控组件。
const accountRoomMonitorComponentId = 'account-room.jvm-monitor';

/// 唯一允许的启动配置表。
const accountRoomRulesTableId = 'config.room';

/// 组合根角色；只表达装配归属，不承担状态。
const accountRoomRootRole = BlueprintObject(
    id: accountRoomRootRoleId,
    kind: 'role',
    name: '账号/房间组合根',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'stateless'});

/// 唯一允许的启动配置表：模式主键、房间成员上限与断线保留窗口。
///
/// 两列都有真实读取方：`maxPlayers` 决定新房间容量，
/// `reconnectWindowMillis` 由 `RoomMember.reconnectable` 判定并驱动到期清扫。
const accountRoomRulesTable = ConfigCsvTable('room', 'roomrules.csv', 'mode', [
  ConfigCsvField('mode', ConfigCsvType.string),
  ConfigCsvField('maxPlayers', ConfigCsvType.int32),
  ConfigCsvField('reconnectWindowMillis', ConfigCsvType.int32),
]);

/// 非配置变体固定的断线保留窗口，与生成胶合层 `RoomRules.defaults()` 一致。
const accountRoomFixedReconnectWindowMillis = 30000;

/// 每次调用重建；只描述一张固定表，不接受自由字段。
ConfigCsvSchema accountRoomRulesSchema() => ConfigCsvSchema.parse(jsonEncode({
      'tables': [accountRoomRulesTable.toJson()]
    }));

/// 仅监控变体的固定契约。
const accountRoomMonitorRuntimeContract = {
  'inputs': ['AccountCredentials', 'RoomCommand', 'FixedJvmBeans'],
  'outputs': [
    'SessionToken',
    'RoomSnapshot',
    'MatchSettlement',
    'AuthenticatedPrometheus'
  ],
  'executionDomainRef': 'managed.account-room-roots',
  'resourceBudget': {
    'loginAuthThreads': 4,
    'loginDbThreads': 4,
    'gameAuthThreads': 4,
    'gameOwnerThreads': 1,
    'queuePerExecutor': 128,
    'connectionsPerEndpoint': 1024,
    'monitorSchedulerThreads': 1,
    'monitorHttpThreads': 2,
    'monitorHttpQueue': 16,
    'closeAwaitMillis': 18000
  },
  'failurePolicy': {
    'normal': 'account-login-then-session-derived-room',
    'failure': 'reject-without-state-change',
    'duplicate': 'exact-command-idempotency',
    'unknownResult': 'query-by-command-id-or-reauthenticate',
    'restart': 'account-recoverable; room-unavailable',
    'timeout': 'bounded-await-not-hard-io-deadline',
    'overload': 'bounded-reject-no-queue',
    'drain': 'stop-admission-before-network-close',
    'recovery': 'reauthenticate-after-restart',
    'close': 'endpoint-monitor-rooms-owner-auth-storage',
    'disconnect': 'seat-retained-until-window-expiry',
    'reconnect': 'resume-within-window-only',
    'settlementGate': 'reject-while-opponent-reconnectable',
    'settlementOutcome': 'finished-only-storage-accepted',
    'monitorFailure': 'exit-process-rollback-all',
    'credentials': 'monitor-bearer-distinct-from-storage-secrets'
  }
};

/// 含配置变体的固定契约；只增加配置输入、配置预算与配置失败语义。
const accountRoomConfigMonitorRuntimeContract = {
  'inputs': [
    'AccountCredentials',
    'RoomCommand',
    'CsvConfigPackage',
    'FixedJvmBeans'
  ],
  'outputs': [
    'SessionToken',
    'RoomSnapshot',
    'MatchSettlement',
    'ImmutableConfigView',
    'AuthenticatedPrometheus'
  ],
  'executionDomainRef': 'managed.account-room-roots',
  'resourceBudget': {
    'loginAuthThreads': 4,
    'loginDbThreads': 4,
    'gameAuthThreads': 4,
    'gameOwnerThreads': 1,
    'queuePerExecutor': 128,
    'connectionsPerEndpoint': 1024,
    'monitorSchedulerThreads': 1,
    'monitorHttpThreads': 2,
    'monitorHttpQueue': 16,
    'configTables': 1,
    'configRows': 10000,
    'configBytes': 4194304,
    'closeAwaitMillis': 18000
  },
  'failurePolicy': {
    'normal': 'config-then-account-login-then-session-derived-room',
    'failure': 'reject-without-state-change',
    'duplicate': 'exact-command-idempotency',
    'unknownResult': 'query-by-command-id-or-reauthenticate',
    'restart': 'account-and-config-recoverable; room-unavailable',
    'timeout': 'bounded-await-not-hard-io-deadline',
    'overload': 'bounded-reject-no-queue',
    'drain': 'stop-admission-before-network-close',
    'recovery': 'fix-config-or-reauthenticate-then-restart',
    'close': 'endpoint-monitor-rooms-owner-auth-storage',
    'configFailure': 'exit-no-partial-view',
    'disconnect': 'seat-retained-until-window-expiry',
    'reconnect': 'resume-within-window-only',
    'settlementGate': 'reject-while-opponent-reconnectable',
    'settlementOutcome': 'finished-only-storage-accepted',
    'monitorFailure': 'exit-process-rollback-all',
    'credentials': 'monitor-bearer-distinct-from-storage-secrets'
  }
};

/// 是否显式选择 W5 组合；只看需求节点，不从组件或配置反推。
bool usesAccountRoomComposition(BlueprintDocument blueprint) =>
    blueprint.requirements.nodes.any((node) =>
        node.id == accountRoomCompositionRequirementId ||
        accountRoomCompositionProfileIds
            .contains(node.attributes['runtimeProfile']));

/// 组合的固定验收；六种场景，顺序稳定。
List<AcceptanceCase> accountRoomCompositionAcceptance(
        {bool monitoring = true}) =>
    [
      for (final item in const [
        ('positive', '登录后按启动配置容量建房、双人开局结算并取得认证监控指标'),
        ('invalid', '错误密码、伪造或失效 token、非法监控凭据与越界房间上限都被拒绝'),
        ('duplicate', '同名注册不替换账号；重复房间命令返回原结果；重复房间不可重建'),
        ('recovery', '两个进程重启后账号可再次登录；房间状态仍不可恢复；掉线席位在窗口内恢复、超窗释放'),
        ('unknownResult', '注册、登录与结算结果未知时按原键查询，不换键重放'),
        ('cleanup', '端点、监控、房间、执行域与存储按固定顺序关闭，监控启动失败回滚全部已获取资源'),
        ('reconnect', '掉线后席位保留到窗口到期；窗口内同一账号恢复后可继续准备与开局，超窗后席位被释放')
      ])
        AcceptanceCase(
            id: '$accountRoomCompositionRequirementId.${item.$1}',
            requirementRef: accountRoomCompositionRequirementId,
            title: _acceptanceText(item.$1, item.$2, monitoring),
            kind: item.$1,
            steps: [_acceptanceText(item.$1, item.$2, monitoring)],
            assertions: [_acceptanceText(item.$1, item.$2, monitoring)])
    ];

/// 无监控组合只承诺实际启用的行为，仍保留七项验收及有序步骤。
String _acceptanceText(String kind, String original, bool monitoring) {
  if (monitoring) return original;
  return switch (kind) {
    'positive' => '登录后按已选择的房间规则建房、双人开局结算；无需监控凭据且不创建监控监听',
    'invalid' => '错误密码、伪造或失效 token 与越界房间规则都被拒绝',
    'cleanup' => '端点、房间、执行域与存储按固定顺序关闭，启动失败回滚全部已获取资源',
    _ => original,
  };
}

/// 复用既有业务契约并按能力裁剪资源声明；返回新的映射，不改动固定契约。
Map<String, Object> _compositionContract(bool config, bool monitoring) {
  final original = config
      ? accountRoomConfigMonitorRuntimeContract
      : accountRoomMonitorRuntimeContract;
  if (monitoring) return Map<String, Object>.from(original);
  final budget = Map<String, Object>.from(original['resourceBudget'] as Map)
    ..removeWhere((key, _) => key.startsWith('monitor'));
  final failure = Map<String, Object>.from(original['failurePolicy'] as Map)
    ..remove('monitorFailure')
    ..remove('credentials')
    ..['close'] = 'endpoint-rooms-owner-auth-storage';
  return {
    ...original,
    'inputs': (original['inputs'] as List)
        .where((v) => v != 'FixedJvmBeans')
        .toList(),
    'outputs': (original['outputs'] as List)
        .where((v) => v != 'AuthenticatedPrometheus')
        .toList(),
    'resourceBudget': budget,
    'failurePolicy': failure,
  };
}

/// 组合的监控组件；schema 完整内联，不接受自由字段。
BlueprintObject accountRoomMonitorComponent(
        String profileId, MonitorSchema schema) =>
    BlueprintObject(
        id: accountRoomMonitorComponentId,
        kind: 'observability',
        name: '游戏进程 JVM 监控',
        scope: ScopeKind.project,
        refs: const [accountRoomRootRoleId],
        attributes: {'profile': profileId, 'schema': schema.toJson()});

/// 组合需求节点；`configSetRefs` 只在含配置变体出现。
RequirementNode accountRoomCompositionRequirement(
    String profileId, MonitorSchema? schema, bool config) {
  final monitoring = schema != null;
  final cases = accountRoomCompositionAcceptance(monitoring: monitoring);
  final description = config
      ? '独立登录服通过账号密码认证并把 token 写入 Redis；游戏进程读取启动 CSV 的房间上限与断线保留窗口创建内存房间，'
      : '独立登录服通过账号密码认证并把 token 写入 Redis；游戏进程按 Redis 校验身份创建双人内存房间，';
  return RequirementNode(
      id: accountRoomCompositionRequirementId,
      description: description +
          (config ? '掉线席位在窗口内可恢复、超窗释放' : '掉线席位在固定窗口内可恢复、超窗释放') +
          (monitoring ? '，并在同一进程内提供强制 Bearer 的本机 JVM 监控端点。' : '，本组合不启用监控。'),
      decision: DecisionState.confirmed,
      ownerRef: accountRoomRootRoleId,
      acceptanceRefs: cases.map((item) => item.id).toList(),
      attributes: {
        'runtimeProfile': profileId,
        'contract': _compositionContract(config, monitoring),
        'componentRefs': [if (monitoring) accountRoomMonitorComponentId],
        if (config) 'configSetRefs': [accountRoomRulesTableId],
      });
}

/// 组合需求对应的仓库绑定；模块与生成文件随变体变化。
ProviderBinding accountRoomCompositionBinding(String profileId,
        {required bool config, bool monitoring = true}) =>
    ProviderBinding(
        contractRef: 'contract.$accountRoomCompositionRequirementId',
        providerId: monitoring
            ? 'repository.zero-monitor.account-room'
            : (config
                ? 'repository.zero-hot-update.account-room'
                : 'repository.zero-room.account-room'),
        moduleId: monitoring
            ? 'zero-monitor'
            : (config ? 'zero-hot-update' : 'zero-room'),
        artifactRef: 'repository.working-tree',
        templateRef: profileId,
        generatedFiles: [
          if (monitoring)
            'src/main/java/group/zn/zero/prototype/monitor/GameMonitor.java',
          if (!monitoring)
            'src/main/java/group/zn/zero/prototype/PrototypeServer.java',
          if (config)
            'src/main/java/group/zn/zero/prototype/config/GameConfig.java',
        ]);

/// 组合快照：profile、两种 schema 与阻断原因。
class AccountRoomCompositionPlan {
  /// 已确定的 profile；形状不合法时仍返回推导值，由 blockers 决定可用性。
  final String? profileId;

  /// 监控配置；解析失败时为空。
  final MonitorSchema? monitor;

  /// 配置表 schema；仅监控变体为空。
  final ConfigCsvSchema? config;

  /// 房间规则表；仅监控变体为空。
  final ConfigCsvTable? rules;

  final List<String> blockers;

  const AccountRoomCompositionPlan(
      this.profileId, this.monitor, this.config, this.rules, this.blockers);

  /// 是否含启动配置。
  bool get hasConfig => config != null;

  /// 是否包含有效监控配置；有阻断时不得用于生成。
  bool get hasMonitor => monitor != null;

  /// 所有下游共用的不可变能力选择；仅在 blockers 为空时使用。
  AccountRoomFeatures get features =>
      AccountRoomFeatures(config: hasConfig, monitoring: hasMonitor);

  /// 严格匹配固定形状；任何额外设计都在写入前阻断。
  factory AccountRoomCompositionPlan.resolve(BlueprintDocument b) {
    final issues = <String>[];
    final configSets = b.architecture.configSets;
    final config = configSets.isNotEmpty;
    final monitoring = b.architecture.components.isNotEmpty;
    final profileId =
        AccountRoomFeatures(config: config, monitoring: monitoring).profileId;
    MonitorSchema? monitor;
    ConfigCsvSchema? schema;
    ConfigCsvTable? rules;

    if (b.schema != 'zero.prototype.blueprint' || b.schemaVersion != '1.2.0') {
      issues.add('账号/房间组合蓝图 schema/version 不受支持。');
    }
    if (configSets.length > 1) {
      issues.add('账号/房间组合最多允许一张启动配置表。');
    }
    final components = b.architecture.components;
    try {
      if (components.length > 1) {
        throw const ProjectGenerationException('账号/房间组合最多允许一个监控组件。');
      }
      if (monitoring) {
        monitor = MonitorSchema.parse(
            jsonEncode(components.single.attributes['schema']));
        if (!configCsvSame(components.single.toJson(),
            accountRoomMonitorComponent(profileId, monitor).toJson())) {
          issues.add('监控组件包含未知属性、策略或引用。');
        }
      }
    } on ProjectGenerationException catch (error) {
      issues.add(error.message);
    }
    if (config) {
      try {
        schema = ConfigCsvSchema.fromObjects(configSets);
        rules = schema.tables.single;
        if (!configCsvSame(configSets.single.toJson(),
            accountRoomRulesTable.toObject().toJson())) {
          issues.add(
              '启动配置表必须精确为 mode/maxPlayers/reconnectWindowMillis 三列且主键为 mode。');
        }
      } on ProjectGenerationException catch (error) {
        issues.add(error.message);
      } on StateError {
        issues.add('启动配置只能包含一张表。');
      }
    }

    _checkCompositionRequirements(b, profileId, monitor, config, issues);
    _checkCompositionConfiguration(b, issues);
    _checkCompositionLayout(b, config, monitoring, issues);
    _checkCompositionBindings(b, profileId, config, monitoring, issues);
    return AccountRoomCompositionPlan(
        profileId, monitor, schema, rules, List.unmodifiable(issues));
  }
}

/// 检查三项需求、固定验收和状态 owner；集合顺序无关，案例内部内容必须一致。
void _checkCompositionRequirements(BlueprintDocument b, String profileId,
    MonitorSchema? monitor, bool config, List<String> issues) {
  final nodes = b.requirements.nodes;
  final identityNodes = nodes
      .where((node) =>
          node.attributes['verticalCapabilityRef'] ==
          identityAccessCapabilityId)
      .toList(growable: false);
  final roomNodes = nodes
      .where((node) =>
          node.attributes['verticalCapabilityRef'] == roomLifecycleCapabilityId)
      .toList(growable: false);
  final compositionNodes = nodes
      .where((node) => node.id == accountRoomCompositionRequirementId)
      .toList(growable: false);
  if (nodes.length != 3 ||
      identityNodes.length != 1 ||
      roomNodes.length != 1 ||
      compositionNodes.length != 1) {
    issues.add('账号/房间组合必须恰好是账号、房间与组合根三项需求。');
  } else {
    if (identityNodes.single.attributes['runtimeProfile'] !=
            accountRoomProfileId ||
        identityNodes.single.ownerRef == null ||
        roomNodes.single.ownerRef == null ||
        identityNodes.single.ownerRef == roomNodes.single.ownerRef) {
      issues.add('账号需求必须仍使用独立登录服配方，且账号与房间各有独立状态 owner。');
    }
    if (!configCsvSame(
        compositionNodes.single.toJson(),
        accountRoomCompositionRequirement(profileId, monitor, config)
            .toJson())) {
      issues.add('组合需求、确认状态、固定契约或组件/配置引用被改写。');
    }
  }
  // codec 按稳定 ID 排序对象集合；集合顺序不改变验收契约，步骤顺序仍须一致。
  final cases = [
    ...accountRoomCompositionAcceptance(monitoring: monitor != null)
  ]..sort((a, b) => a.id.compareTo(b.id));
  final actualCases = b.requirements.acceptanceCases
      .where(
          (item) => item.requirementRef == accountRoomCompositionRequirementId)
      .toList(growable: false)
    ..sort((a, b) => a.id.compareTo(b.id));
  if (!configCsvSame(actualCases.map((item) => item.toJson()).toList(),
          cases.map((item) => item.toJson()).toList()) ||
      b.requirements.acceptanceCases.length != 17) {
    issues.add('组合验收必须为固定七项，且不得增删账号/房间既有验收。');
  }

  final roles = b.architecture.roles;
  final rootRoles =
      roles.where((role) => role.id == accountRoomRootRoleId).toList();
  if (roles.length != 3 ||
      rootRoles.length != 1 ||
      !configCsvSame(rootRoles.single.toJson(), accountRoomRootRole.toJson())) {
    issues.add('账号/房间组合需要账号、房间与无状态组合根三个角色，且组合根不得附带额外属性。');
  }
}

/// 检查已接入的会话配置作用域和时长；不修改蓝图。
void _checkCompositionConfiguration(BlueprintDocument b, List<String> issues) {
  try {
    const RuntimeProfileSupport().sessionTtlMillis(b);
  } on FormatException catch (error) {
    issues.add(error.message);
  }
  for (final value in b.configuration) {
    if (value.path != 'auth.sessions[].ttl' ||
        value.scope != ScopeKind.project ||
        (value.scopeRef != null && value.scopeRef != b.project.id) ||
        value.changeMode != 'startup' ||
        value.sensitive) {
      issues.add('配置 ${value.path} 的作用域或生效方式尚未接入账号/房间组合。');
    }
  }
}

/// 拒绝固定组合尚未接入的架构对象和设计字段。
void _checkCompositionLayout(
    BlueprintDocument b, bool config, bool monitoring, List<String> issues) {
  if (b.architecture.regions.isNotEmpty ||
      b.architecture.deployments.isNotEmpty ||
      b.architecture.instanceGroups.isNotEmpty ||
      b.architecture.endpoints.isNotEmpty ||
      b.architecture.links.isNotEmpty ||
      b.architecture.protocols.isNotEmpty ||
      b.architecture.dataDomains.isNotEmpty ||
      b.architecture.executionDomains.isNotEmpty ||
      b.architecture.pools.isNotEmpty ||
      b.architecture.tasks.isNotEmpty ||
      b.architecture.integrations.isNotEmpty ||
      b.architecture.environments.isNotEmpty ||
      b.architecture.placements.isNotEmpty ||
      b.architecture.messageContracts.isNotEmpty ||
      b.architecture.allObjects.length !=
          (3 + (config ? 1 : 0) + (monitoring ? 1 : 0)) ||
      b.architecture.diagnostics.isNotEmpty ||
      b.selections.isNotEmpty ||
      b.contracts.isNotEmpty ||
      b.repositories.isNotEmpty ||
      !GenerationDefaultScheme.hasOnlyDefaultExtension(b) ||
      b.openQuestions.isNotEmpty ||
      b.requirements.edges.isNotEmpty ||
      b.requirements.openQuestionRefs.isNotEmpty) {
    issues.add('账号/房间组合不能忽略额外架构、选择、配置、来源或开放问题。');
  }
}

/// 校验三项绑定及唯一来源；与需求/验收检查分离，不放宽任何绑定字段。
void _checkCompositionBindings(BlueprintDocument b, String profileId,
    bool config, bool monitoring, List<String> issues) {
  final nodes = b.requirements.nodes;
  final identityNodes = nodes
      .where((node) =>
          node.attributes['verticalCapabilityRef'] ==
          identityAccessCapabilityId)
      .toList(growable: false);
  final roomNodes = nodes
      .where((node) =>
          node.attributes['verticalCapabilityRef'] == roomLifecycleCapabilityId)
      .toList(growable: false);
  final bindings = b.bindings;
  if (bindings.length == 3) {
    final expected = {
      'contract.${identityNodes.length == 1 ? identityNodes.single.id : ''}',
      'contract.${roomNodes.length == 1 ? roomNodes.single.id : ''}',
      'contract.$accountRoomCompositionRequirementId',
    };
    final compositionBindings = bindings
        .where((item) =>
            item.contractRef == 'contract.$accountRoomCompositionRequirementId')
        .toList(growable: false);
    if (!configCsvSame(
            bindings.map((item) => item.contractRef).toList()..sort(),
            expected.toList()..sort()) ||
        compositionBindings.length != 1 ||
        !configCsvSame(
            compositionBindings.single.toJson(),
            accountRoomCompositionBinding(profileId,
                    config: config, monitoring: monitoring)
                .toJson())) {
      issues.add('组合绑定必须精确覆盖账号、房间与组合根三项契约。');
    }
  } else if (bindings.isNotEmpty) {
    issues.add('账号/房间组合的绑定数量不合法。');
  }
  // 三项契约共用同一个工作树快照；多余来源意味着存在未审查的第二实现来源。
  if (b.artifacts.length != (bindings.isEmpty ? 0 : 1) ||
      b.artifacts.any((a) =>
          a.id != 'repository.working-tree' ||
          a.kind != SourceKind.local ||
          a.relativeRoot != 'vendor' ||
          a.repositoryId != null ||
          a.url != null ||
          a.ref != null ||
          a.credentialRef != null ||
          a.license != 'MIT' ||
          a.version.isEmpty ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(a.digest) ||
          !configCsvSame(
              a.metadata, {'manifest': 'reports/repository-source.json'}))) {
    issues.add('账号/房间组合来源必须是唯一的本地工作树快照。');
  }
}

/// 组合默认监控配置：1000 毫秒采样、heap 0.8、告警持续 30 秒。
MonitorSchema defaultAccountRoomMonitorSchema() => MonitorSchema.parse('{}');

/// 写入组合设计；只在已存在账号与房间需求时追加，不替换既有对象。
class AccountRoomCompositionRequirementUseCase {
  const AccountRoomCompositionRequirementUseCase();

  /// 显式调整已审查组合；不修改输入。仅移除本用例拥有的设计与过期来源绑定。
  /// 用户修改或非法设计必须先解决；变更后来源在生成时重新审查，不沿用旧授权。
  /// 无变化时返回原蓝图，保留已经固定的来源。冲突抛出生成异常。
  BlueprintDocument configure(BlueprintDocument b,
      {required bool config, required bool monitoring}) {
    if (!usesAccountRoomComposition(b)) {
      return apply(b, config: config, monitoring: monitoring);
    }
    final previous = AccountRoomCompositionPlan.resolve(b);
    if (previous.blockers.isNotEmpty) {
      throw ProjectGenerationException(previous.blockers.first);
    }
    if (previous.hasConfig == config && previous.hasMonitor == monitoring)
      return b;
    final json = b.toJson();
    final architecture = b.architecture.toJson();
    architecture['roles'] = b.architecture.roles
        .where((role) => role.id != accountRoomRootRoleId)
        .map((role) => role.toJson())
        .toList();
    architecture['components'] = <Object>[];
    architecture['configSets'] = <Object>[];
    json['architecture'] = architecture;
    final requirements = b.requirements.toJson();
    requirements['nodes'] = b.requirements.nodes
        .where((node) => node.id != accountRoomCompositionRequirementId)
        .map((node) => node.toJson())
        .toList();
    requirements['acceptanceCases'] = b.requirements.acceptanceCases
        .where((item) =>
            item.requirementRef != accountRoomCompositionRequirementId)
        .map((item) => item.toJson())
        .toList();
    json['requirements'] = requirements;
    json['bindings'] = <Object>[];
    json['artifacts'] = <Object>[];
    return apply(BlueprintDocument.fromJson(json),
        config: config,
        monitoring: monitoring,
        monitor: monitoring ? previous.monitor : null);
  }

  /// 返回新蓝图；形状冲突或缺少账号/房间需求时抛出生成异常。
  BlueprintDocument apply(BlueprintDocument b,
      {MonitorSchema? monitor, bool config = true, bool monitoring = true}) {
    if (!monitoring && monitor != null) {
      throw const ProjectGenerationException('监控已关闭，不能忽略传入的监控配置。');
    }
    final schema =
        monitoring ? (monitor ?? defaultAccountRoomMonitorSchema()) : null;
    final profileId =
        AccountRoomFeatures(config: config, monitoring: monitoring).profileId;
    if (!usesAccountAccess(b) ||
        !b.requirements.nodes.any((node) =>
            node.attributes['verticalCapabilityRef'] ==
            roomLifecycleCapabilityId)) {
      throw const ProjectGenerationException('账号/房间组合需要先添加账号登录与房间生命周期两项已确认需求。');
    }
    if (b.requirements.nodes
            .any((node) => node.id == accountRoomCompositionRequirementId) ||
        b.architecture.allObjects.any((object) =>
            object.id == accountRoomRootRoleId ||
            object.id == accountRoomMonitorComponentId) ||
        b.architecture.components.isNotEmpty ||
        b.architecture.configSets.isNotEmpty) {
      throw const ProjectGenerationException(
          '组合根、监控组件或配置表已存在，不能覆盖；请先审查并移除旧设计。');
    }
    if (b.requirements.nodes.length != 2 ||
        b.requirements.acceptanceCases.length != 10) {
      throw const ProjectGenerationException(
          '账号/房间组合只能附加到账号 + 房间的既有示例上，不能静默合并其他需求。');
    }
    final json = b.toJson();
    final architecture = b.architecture.toJson();
    architecture['roles'] = [
      ...b.architecture.roles.map((role) => role.toJson()),
      accountRoomRootRole.toJson()
    ];
    architecture['components'] = [
      if (schema != null)
        accountRoomMonitorComponent(profileId, schema).toJson()
    ];
    if (config) {
      architecture['configSets'] = [accountRoomRulesTable.toObject().toJson()];
    }
    json['architecture'] = architecture;
    json['requirements'] = RequirementGraph(
        rawDescription: b.requirements.rawDescription,
        nodes: [
          ...b.requirements.nodes,
          accountRoomCompositionRequirement(profileId, schema, config)
        ],
        edges: b.requirements.edges,
        openQuestionRefs: b.requirements.openQuestionRefs,
        acceptanceCases: [
          ...b.requirements.acceptanceCases,
          ...accountRoomCompositionAcceptance(monitoring: monitoring)
        ]).toJson();
    final result = BlueprintDocument.fromJson(json);
    final plan = AccountRoomCompositionPlan.resolve(result);
    if (plan.blockers.isNotEmpty) {
      throw ProjectGenerationException(plan.blockers.first);
    }
    return result;
  }
}
