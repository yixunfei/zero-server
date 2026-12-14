import 'dart:convert';
import 'network_rpc_monitor_generation.dart';
import 'network_rpc_query_generation.dart';
import 'network_rpc_config_generation.dart';
import 'network_rpc_config_monitor_generation.dart';
import 'network_postgresql_config_monitor_generation.dart';
import 'network_postgresql_config_generation.dart';
import 'network_postgresql_monitor_generation.dart';
import 'network_postgresql_data_generation.dart';
import 'network_mongo_data_generation.dart';
import 'network_monitor_generation.dart';
import 'network_config_generation.dart';
import 'network_memory_data_generation.dart';
import 'config_monitor_generation.dart';
import 'rpc_monitor_generation.dart';
import 'monitor_generation.dart';
import 'config_operations_generation.dart';
import 'gm_generation.dart';
import 'operations_generation.dart';
import 'config_csv_generation.dart';
import 'network_probe_generation.dart';
import 'rpc_query_generation.dart';
import 'owner_state_generation.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'generation_default_scheme.dart';

import 'composition.dart';
import 'identity_access_example.dart';
import 'room_lifecycle_example.dart';
import 'runtime_profile_support.dart';
import 'account_access_example.dart';
import 'account_room_composition.dart';
import 'wallet_ledger_example.dart';
import 'data_domain_generation.dart';
import 'service_assembly_plan.dart';
import 'architecture_dependency.dart';

/// 生成前检查发现的缺口类别。
///
/// 界面据此把用户带到对应步骤；应用层不引用具体 UI 步骤。
enum GenerationReadinessArea {
  /// 蓝图或组合计划存在必须先修正的阻断诊断。
  architecture,

  /// 需求节点没有声明垂直能力，运行 profile 无法覆盖。
  requirementCoverage,

  /// 能力组合超出了已交付 profile。
  capability,

  /// 需求尚未确认或数量不符合 profile 约束。
  decision,

  /// 状态 owner 缺失或不唯一。
  owner,

  /// 验收案例没有覆盖所需场景类型。
  acceptance,

  /// 需求没有进入组合契约。
  contract,
}

/// 一条阻止运行工程生成的原因。
class GenerationReadinessIssue {
  final GenerationReadinessArea area;
  final String message;
  final String? requirementId;

  /// 原始诊断用于精确定位和技术详情；普通界面只显示 message。
  final Diagnostic? diagnostic;

  const GenerationReadinessIssue(
    this.area,
    this.message, {
    this.requirementId,
    this.diagnostic,
  });
}

/// 生成就绪度：唯一决定“当前蓝图能否生成运行工程”的应用层结果。
class GenerationReadiness {
  /// 可生成的 profile；未就绪时为 null。
  final String? profileId;

  /// 进入该 profile 的能力需求节点。
  final List<RequirementNode> requirements;

  final List<GenerationReadinessIssue> blockers;

  const GenerationReadiness({
    this.profileId,
    this.requirements = const [],
    this.blockers = const [],
  });

  bool get ready => profileId != null && blockers.isEmpty;

  /// 工作台须确认本次源码目录。已保存的绑定仍由写入前快照核对。
  ServiceSourceState sourceState(BlueprintDocument blueprint,
      {required bool? matchesReview}) {
    if (!ServiceAssemblyPlan.applies(blueprint)) return ServiceSourceState.unneeded;
    if (matchesReview == true) return ServiceSourceState.confirmed;
    if (matchesReview == false) return ServiceSourceState.outdated;
    return ServiceSourceState.hasSnapshot(blueprint)
        ? ServiceSourceState.reopen : ServiceSourceState.first;
  }

  bool get isIdentityRoom => profileId == identityRoomProfileId;

  /// 当前是否为账号/房间组合（含或不含启动配置）。
  bool get isAccountRoomComposition =>
      accountRoomCompositionProfileIds.contains(profileId);

  /// 当前是否为本机 GM 维护开关配方。
  bool get isGmMaintenance => profileId == gmMaintenanceProfileId;

  /// 当前是否为本机运维组合配方。
  bool get isLocalOperations => profileId == localOperationsProfileId;

  /// 面向用户的一句话结论。
  String get summary {
    if (ready) {
      if (profileId == serviceAssemblyProfileId)
        return '可以生成：按服务职责装配的本地模块或认证在线入口（无房间）';
      if (ownerStateProfileIds.contains(profileId)) {
        return '可以生成：有主资源、双层 fencing、PostgreSQL 原子提交与${profileId == ownerStateNacosProfileId ? 'Nacos 精确发现' : '静态精确端点'}';
      }
      if (profileId == accountRoomCoreProfileId) {
        return '可以生成：账号登录 + Redis token + 双人房间（不启用配置与监控）';
      }
      if (profileId == accountRoomConfigProfileId) {
        return '可以生成：账号登录 + Redis token + 房间 + 启动配置房间规则（不启用监控）';
      }
      if (profileId == accountRoomConfigMonitorProfileId) {
        return '可以生成：账号登录 + Redis token + 房间 + 启动配置房间上限 + 本机 JVM 监控';
      }
      if (profileId == accountRoomMonitorProfileId) {
        return '可以生成：账号登录 + Redis token + 双人房间 + 本机 JVM 监控';
      }
      if (profileId == networkPostgresqlMonitorProfileId)
        return '可以生成：持久文档业务与JVM监控';
      if (profileId == networkMongoDataProfileId)
        return '可以生成：TCP/WebSocket业务接入与MongoDB文档';
      if (profileId == networkPostgresqlDataProfileId)
        return '可以生成：TCP/WebSocket业务接入与PostgreSQL文档';
      if (profileId == networkRpcMonitorProfileId)
        return '可以生成：异步网络RPC与认证JVM监控';
      if (profileId == networkRpcConfigMonitorProfileId)
        return '可以生成：CSV配置、异步网络RPC与认证JVM监控';
      if (profileId == networkRpcConfigProfileId) return '可以生成：异步网络RPC与CSV启动配置';
      if (profileId == networkRpcQueryProfileId)
        return '可以生成：业务网络与认证Kafka只读RPC查询';
      if (profileId == networkMemoryDataProfileId)
        return '可以生成：TCP/WebSocket业务接入与有界内存JSON文档';
      if (profileId == networkPostgresqlConfigMonitorProfileId)
        return '可以生成：CSV配置、持久数据业务与认证JVM监控';
      if (profileId == networkPostgresqlConfigProfileId)
        return '可以生成：持久数据业务与CSV启动配置';
      if (profileId == networkConfigProfileId)
        return '可以生成：TCP/WebSocket业务接入与CSV启动配置';
      if (profileId == networkMonitorProfileId)
        return '可以生成：TCP/WebSocket业务接入与JVM监控';
      if (profileId == rpcMonitorProfileId) return '可以生成：认证 Kafka 查询与本机 JVM 监控';
      if (profileId == configMonitorProfileId) return '可以生成：CSV启动配置与JVM监控（无GM）';
      if (profileId == configOperationsProfileId)
        return '可以生成：配置在线重载、双人审批、维护开关与 JVM 监控';
      if (profileId == monitorProfileId) return '可以生成：本机 JVM 监控、认证端点与外部告警资产';
      if (profileId == gmMaintenanceProfileId) {
        return '可以生成：回环 GM 维护开关、双人审批、审计与接入探针';
      }
      if (profileId == localOperationsProfileId) {
        return '可以生成：同一 JVM 的维护开关、双人审批、审计与 JVM 监控';
      }
      if (profileId == configCsvProfileId) return '可以生成：CSV 游戏配置、启动完整校验与强类型快照';
      if (profileId == rpcQueryProfileId)
        return '可以生成：认证 Kafka 双进程只读查询与 Java 客户端';
      if (profileId == networkProbeProfileId)
        return '可以生成：本机 TCP/WebSocket/UDP/KCP 诊断与 Java 客户端';
      if (profileId == accountRoomProfileId)
        return '可以生成：独立登录服 + PostgreSQL 账号 + Redis token + 游戏房间';
      if (profileId == walletLedgerProfileId)
        return '可以生成：PostgreSQL 账号 + Redis token + Mongo 副本集货币账本';
      if (profileId == walletOutboxDeliveryProfileId)
        return '可以生成：Mongo 货币账本 + Kafka outbox 投递与幂等观察消费者';
      if (profileId == genericMongoDataProfileId)
        return '可以生成：MongoDB JSON 文档 CRUD（CAS/幂等/墓碑）';
      if (profileId == genericRedisDataProfileId)
        return '可以生成：Redis JSON 文档 CRUD（无 TTL/CAS/幂等/墓碑）';
      if (profileId == genericPostgresqlDataProfileId)
        return '可以生成：PostgreSQL JSON 文档 CRUD（CAS/幂等/墓碑）';
      if (profileId == genericJsonDataProfileId)
        return '可以生成：进程内 JSON 文档 CRUD（CAS/幂等/墓碑）';
      return isIdentityRoom ? '可以生成：本地 guest/session + 双玩家房间' : '可以生成：双玩家房间';
    }
    return blockers.isEmpty ? '暂不可生成' : blockers.first.message;
  }
}

/// 按当前已交付的受限 profile 检查蓝图。
///
/// 规则来源保持单一：生成器调用本用例，界面只展示结果，不再复制判断。
class GenerationReadinessUseCase {
  const GenerationReadinessUseCase();

  static const Set<String> _requiredAcceptanceKinds = {
    'positive',
    'invalid',
    'duplicate',
    'recovery',
    'unknownResult',
  };

  static const Map<String, String> _acceptanceKindLabels = {
    'positive': '正常流程',
    'invalid': '非法输入',
    'duplicate': '重复请求',
    'recovery': '恢复',
    'unknownResult': '结果未知',
  };

  GenerationReadiness check({
    required BlueprintDocument blueprint,
    required CompositionPlan plan,
  }) =>
      _check(blueprint, plan, null);

  /// 组合已解析其蓝图的服务装配，可在当前准入中复用。
  GenerationReadiness checkEvaluation(CompositionEvaluation evaluation) =>
      _check(evaluation.blueprint, evaluation.plan, evaluation.serviceAssembly);

  GenerationReadiness _check(BlueprintDocument blueprint, CompositionPlan plan,
      ServiceAssemblyPlan? serviceAssembly) {
    final issues = <GenerationReadinessIssue>[];
    final nodes = blueprint.requirements.nodes;

    // 新边界使用职责闭包，不能进入忽略边界的旧精确配方。
    if (ServiceAssemblyPlan.applies(blueprint)) {
      final assembly = serviceAssembly ?? ServiceAssemblyPlan.resolve(blueprint);
      _addDiagnostics(issues, assembly.diagnostics,
          GenerationReadinessArea.requirementCoverage);
      _addDiagnostics(
          issues, plan.diagnostics, GenerationReadinessArea.architecture);
      return GenerationReadiness(
          profileId: issues.isEmpty ? serviceAssemblyProfileId : null,
          requirements: nodes,
          blockers: List.unmodifiable(issues));
    }
    try {
      GenerationDefaultScheme.read(blueprint);
    } on FormatException catch (failure) {
      _addDiagnostics(issues, [GenerationDefaultScheme.diagnostic(failure)],
          GenerationReadinessArea.architecture);
    }
    _addDiagnostics(
        issues, plan.diagnostics, GenerationReadinessArea.architecture);
    for (final object in blueprint.architecture.allObjects
        .where(ArchitectureDependency.isDraft)) {
      final type = ArchitectureInterface.read(object);
      final message = type?.pendingMessage(object) ??
          '“${object.name}”仍是规划对象。请完成实际装配或移除该规划项。';
      issues.add(GenerationReadinessIssue(
        GenerationReadinessArea.architecture,
        message,
        diagnostic: Diagnostic(
          code: type == null
              ? 'ARCH-DRAFT-01'
              : ArchitectureInterface.diagnosticCode,
          severity: DiagnosticSeverity.error,
          path: 'architecture.${object.kind}.${object.id}',
          explanation: message,
          relatedIds: [object.id],
          blocking: true,
        ),
      ));
    }
    if (_isBlankDesign(blueprint)) {
      issues.add(const GenerationReadinessIssue(
        GenerationReadinessArea.requirementCoverage,
        '请从快速开局或空白画板添加服务职责或本地模块，再确认接入与进程边界。',
      ));
      return GenerationReadiness(blockers: List.unmodifiable(issues));
    }

    if (usesNetworkPostgresqlMonitor(blueprint)) {
      issues.addAll(NetworkPostgresqlMonitorPlan.resolve(blueprint)
          .blockers
          .map((message) => GenerationReadinessIssue(
              GenerationReadinessArea.capability, message)));
      return GenerationReadiness(
          profileId: issues.isEmpty ? networkPostgresqlMonitorProfileId : null,
          requirements: nodes,
          blockers: List.unmodifiable(issues));
    }
    if (usesNetworkMongoData(blueprint)) {
      issues.addAll(NetworkMongoDataPlan.resolve(blueprint).blockers.map(
          (message) => GenerationReadinessIssue(
              GenerationReadinessArea.capability, message)));
      return GenerationReadiness(
          profileId: issues.isEmpty ? networkMongoDataProfileId : null,
          requirements: nodes,
          blockers: List.unmodifiable(issues));
    }
    if (usesNetworkPostgresqlData(blueprint)) {
      issues.addAll(NetworkPostgresqlDataPlan.resolve(blueprint).blockers.map(
          (message) => GenerationReadinessIssue(
              GenerationReadinessArea.capability, message)));
      return GenerationReadiness(
          profileId: issues.isEmpty ? networkPostgresqlDataProfileId : null,
          requirements: nodes,
          blockers: List.unmodifiable(issues));
    }
    if (usesNetworkRpcConfigMonitor(blueprint)) {
      final resolved = NetworkRpcConfigMonitorPlan.resolve(blueprint);
      return _configuredReadiness(
          issues,
          nodes,
          networkRpcConfigMonitorProfileId,
          resolved.contractBlockers,
          resolved.configurationDiagnostics);
    }
    if (usesNetworkRpcConfig(blueprint)) {
      final resolved = NetworkRpcConfigPlan.resolve(blueprint);
      return _configuredReadiness(issues, nodes, networkRpcConfigProfileId,
          resolved.contractBlockers, resolved.configurationDiagnostics);
    }
    if (usesNetworkRpcQuery(blueprint)) {
      final resolved = NetworkRpcQueryPlan.resolve(blueprint);
      return _configuredReadiness(issues, nodes, networkRpcQueryProfileId,
          resolved.contractBlockers, resolved.configurationDiagnostics);
    }
    if (usesNetworkMemoryData(blueprint)) {
      issues.addAll(NetworkMemoryDataPlan.resolve(blueprint).blockers.map(
          (message) => GenerationReadinessIssue(
              GenerationReadinessArea.capability, message)));
      return GenerationReadiness(
          profileId: issues.isEmpty ? networkMemoryDataProfileId : null,
          requirements: nodes,
          blockers: List.unmodifiable(issues));
    }
    if (usesNetworkPostgresqlConfigMonitor(blueprint)) {
      issues.addAll(NetworkPostgresqlConfigMonitorPlan.resolve(blueprint)
          .blockers
          .map((message) => GenerationReadinessIssue(
              GenerationReadinessArea.capability, message)));
      return GenerationReadiness(
          profileId:
              issues.isEmpty ? networkPostgresqlConfigMonitorProfileId : null,
          requirements: nodes,
          blockers: List.unmodifiable(issues));
    }
    if (usesNetworkPostgresqlConfig(blueprint)) {
      issues.addAll(NetworkPostgresqlConfigPlan.resolve(blueprint).blockers.map(
          (message) => GenerationReadinessIssue(
              GenerationReadinessArea.capability, message)));
      return GenerationReadiness(
          profileId: issues.isEmpty ? networkPostgresqlConfigProfileId : null,
          requirements: nodes,
          blockers: List.unmodifiable(issues));
    }
    if (usesNetworkConfig(blueprint)) {
      issues.addAll(NetworkConfigPlan.resolve(blueprint).blockers.map(
          (message) => GenerationReadinessIssue(
              GenerationReadinessArea.capability, message)));
      return GenerationReadiness(
          profileId: issues.isEmpty ? networkConfigProfileId : null,
          requirements: nodes,
          blockers: List.unmodifiable(issues));
    }
    if (usesNetworkRpcMonitor(blueprint)) {
      final resolved = NetworkRpcMonitorPlan.resolve(blueprint);
      return _configuredReadiness(issues, nodes, networkRpcMonitorProfileId,
          resolved.contractBlockers, resolved.configurationDiagnostics);
    }
    if (usesNetworkMonitor(blueprint)) {
      issues.addAll(NetworkMonitorPlan.resolve(blueprint).blockers.map(
          (message) => GenerationReadinessIssue(
              GenerationReadinessArea.capability, message)));
      return GenerationReadiness(
          profileId: issues.isEmpty ? networkMonitorProfileId : null,
          requirements: nodes,
          blockers: List.unmodifiable(issues));
    }
    if (usesRpcMonitor(blueprint)) {
      final resolved = RpcMonitorPlan.resolve(blueprint);
      return _configuredReadiness(issues, nodes, rpcMonitorProfileId,
          resolved.contractBlockers, resolved.configurationDiagnostics);
    }
    if (usesConfigMonitor(blueprint)) {
      issues.addAll(ConfigMonitorPlan.resolve(blueprint).blockers.map(
          (message) => GenerationReadinessIssue(
              GenerationReadinessArea.capability, message)));
      return GenerationReadiness(
          profileId: issues.isEmpty ? configMonitorProfileId : null,
          requirements: nodes,
          blockers: List.unmodifiable(issues));
    }
    if (usesConfigOperations(blueprint)) {
      issues.addAll(ConfigOperationsPlan.resolve(blueprint).blockers.map(
          (message) => GenerationReadinessIssue(
              GenerationReadinessArea.capability, message)));
      return GenerationReadiness(
          profileId: issues.isEmpty ? configOperationsProfileId : null,
          requirements: nodes,
          blockers: List.unmodifiable(issues));
    }
    if (usesLocalOperations(blueprint)) {
      issues.addAll(LocalOperationsPlan.resolve(blueprint).blockers.map(
          (message) => GenerationReadinessIssue(
              GenerationReadinessArea.capability, message)));
      return GenerationReadiness(
          profileId: issues.isEmpty ? localOperationsProfileId : null,
          requirements: nodes,
          blockers: List.unmodifiable(issues));
    }
    if (usesMonitor(blueprint)) {
      issues.addAll(MonitorPlan.resolve(blueprint).blockers.map((message) =>
          GenerationReadinessIssue(
              GenerationReadinessArea.capability, message)));
      return GenerationReadiness(
          profileId: issues.isEmpty ? monitorProfileId : null,
          requirements: nodes,
          blockers: List.unmodifiable(issues));
    }
    if (usesConfigCsv(blueprint)) {
      issues.addAll(ConfigCsvPlan.resolve(blueprint).blockers.map((message) =>
          GenerationReadinessIssue(
              GenerationReadinessArea.capability, message)));
      return GenerationReadiness(
          profileId: issues.isEmpty ? configCsvProfileId : null,
          requirements: nodes,
          blockers: List.unmodifiable(issues));
    }
    if (usesOwnerState(blueprint)) {
      final owner = OwnerStatePlan.resolve(blueprint);
      return _configuredReadiness(issues, nodes, owner.profileId,
          owner.contractBlockers, owner.configurationDiagnostics);
    }
    if (usesRpcQuery(blueprint)) {
      final resolved = RpcQueryPlan.resolve(blueprint);
      return _configuredReadiness(issues, nodes, rpcQueryProfileId,
          resolved.contractBlockers, resolved.configurationDiagnostics);
    }

    if (usesNetworkProbe(blueprint)) {
      final network = NetworkProbePlan.resolve(blueprint);
      issues.addAll(network.blockers.map((message) => GenerationReadinessIssue(
          GenerationReadinessArea.capability, message)));
      return GenerationReadiness(
          profileId: issues.isEmpty ? networkProbeProfileId : null,
          requirements: nodes,
          blockers: List.unmodifiable(issues));
    }
    if (usesGmMaintenance(blueprint)) {
      issues.addAll(GmMaintenancePlan.resolve(blueprint).blockers.map(
          (message) => GenerationReadinessIssue(
              GenerationReadinessArea.capability, message)));
      return GenerationReadiness(
          profileId: issues.isEmpty ? gmMaintenanceProfileId : null,
          requirements: nodes,
          blockers: List.unmodifiable(issues));
    }
    if (usesAccountRoomComposition(blueprint)) {
      return _checkAccountRoomComposition(blueprint, plan, issues);
    }

    final dataDomains = const DataDomainGenerationResolver().resolve(blueprint);
    final hasBusinessProfile = nodes.any(
      (node) => node.attributes['verticalCapabilityRef'] != null,
    );
    if (dataDomains.httpEnabled && hasBusinessProfile) {
      issues.add(const GenerationReadinessIssue(
          GenerationReadinessArea.capability,
          '服务身份 HTTP 当前仅绑定通用数据域 profile；账号、房间和钱包配方不能静默忽略此选择。'));
    }
    if (!hasBusinessProfile && dataDomains.hasRuntimeData) {
      return _checkDataProfile(blueprint, dataDomains, issues);
    }

    return _checkBusinessProfile(blueprint, plan, issues);
  }

  GenerationReadiness _configuredReadiness(
      List<GenerationReadinessIssue> issues,
      List<RequirementNode> nodes,
      String profileId,
      List<String> contractBlockers,
      List<Diagnostic> configurationDiagnostics) {
    _addDiagnostics(
        issues, configurationDiagnostics, GenerationReadinessArea.architecture);
    issues.addAll(contractBlockers.map((message) =>
        GenerationReadinessIssue(GenerationReadinessArea.capability, message)));
    return GenerationReadiness(
        profileId: issues.isEmpty ? profileId : null,
        requirements: nodes,
        blockers: List.unmodifiable(issues));
  }

  /// 作用服务属于诊断身份；项目参数在两个服务上失败不能被文案合并。
  Object _diagnosticIdentity(Diagnostic diagnostic) => (
        diagnostic.code,
        diagnostic.path,
        diagnostic.explanation,
        jsonEncode(diagnostic.relatedIds.toList()..sort())
      );

  /// 同一诊断可经装配和组合计划到达；稳定位置和原因相同才合并，不能只按文案丢掉不同对象。
  void _addDiagnostics(List<GenerationReadinessIssue> issues,
      Iterable<Diagnostic> diagnostics, GenerationReadinessArea area) {
    final seen = {
      for (final issue in issues)
        if (issue.diagnostic case final diagnostic?)
          _diagnosticIdentity(diagnostic),
    };
    for (final diagnostic in diagnostics.where((item) => item.blocking)) {
      if (seen.add(_diagnosticIdentity(diagnostic))) {
        issues.add(GenerationReadinessIssue(area, diagnostic.explanation,
            diagnostic: diagnostic));
      }
    }
  }

  /// 仅对真正尚未开始的设计给出起点提示；既有非空 profile 仍执行原有准入。
  bool _isBlankDesign(BlueprintDocument blueprint) =>
      blueprint.requirements.nodes.isEmpty &&
      blueprint.requirements.rawDescription.trim().isEmpty &&
      blueprint.requirements.edges.isEmpty &&
      blueprint.requirements.acceptanceCases.isEmpty &&
      blueprint.architecture.allObjects.isEmpty &&
      blueprint.selections.isEmpty &&
      blueprint.configuration.isEmpty &&
      blueprint.contracts.isEmpty &&
      blueprint.bindings.isEmpty &&
      blueprint.artifacts.isEmpty &&
      blueprint.repositories.isEmpty &&
      blueprint.decisions.isEmpty &&
      blueprint.openQuestions.isEmpty &&
      GenerationDefaultScheme.hasOnlyDefaultExtension(blueprint);

  /// 通用 CRUD 只消费显式运行数据域，不能代替未接入的业务、配置或架构。
  GenerationReadiness _checkDataProfile(
      BlueprintDocument blueprint,
      DataDomainGenerationPlan dataDomains,
      List<GenerationReadinessIssue> issues) {
    _checkCoverage(blueprint.requirements.nodes, issues);
    final architecture = blueprint.architecture;
    final consumedIds = {
      ...architecture.dataDomains.map((item) => item.id),
      ...architecture.regions.map((item) => item.id),
      ...architecture.components.map((item) => item.id),
    };
    final unconsumed =
        architecture.allObjects.where((item) => !consumedIds.contains(item.id));
    for (final object in unconsumed) {
      issues.add(GenerationReadinessIssue(GenerationReadinessArea.architecture,
          '架构对象 ${object.id} 尚未接入独立数据域运行方案；请保留设计并导出计划资料包。'));
    }
    for (final selection in blueprint.selections) {
      issues.add(GenerationReadinessIssue(GenerationReadinessArea.capability,
          '选项 ${selection.optionId} 尚未接入独立数据域运行方案；当前仅消费数据域声明。'));
    }
    for (final value in blueprint.configuration) {
      if (dataDomains.httpEnabled &&
          value.path.startsWith('runtime.documentHttp.')) continue;
      issues.add(GenerationReadinessIssue(GenerationReadinessArea.capability,
          '配置 ${value.path} 尚未接入独立数据域运行方案，不能静默忽略。'));
    }
    if (blueprint.contracts.isNotEmpty || blueprint.bindings.isNotEmpty) {
      issues.add(const GenerationReadinessIssue(
          GenerationReadinessArea.contract,
          '独立数据域运行方案尚未接入自定义业务契约或 provider 绑定。'));
    }
    final supported = dataDomains.supportsJsonCrud ||
        dataDomains.supportsPostgresqlJsonCrud ||
        dataDomains.supportsMongoJsonCrud ||
        dataDomains.supportsRedisJsonCrud;
    issues.addAll(dataDomains.blockers.map((message) =>
        GenerationReadinessIssue(GenerationReadinessArea.capability, message)));
    if (!supported && dataDomains.blockers.isEmpty) {
      issues.add(const GenerationReadinessIssue(
          GenerationReadinessArea.capability, '数据域组合未绑定可生成的单一 provider。'));
    }
    if (issues.isEmpty) {
      return GenerationReadiness(
        profileId: dataDomains.supportsPostgresqlJsonCrud
            ? genericPostgresqlDataProfileId
            : dataDomains.supportsMongoJsonCrud
                ? genericMongoDataProfileId
                : dataDomains.supportsRedisJsonCrud
                    ? genericRedisDataProfileId
                    : genericJsonDataProfileId,
        blockers: const [],
      );
    }
    return GenerationReadiness(blockers: List.unmodifiable(issues));
  }

  /// 账号/房间组合：独立精确形状检查，不经过单 profile 的宽松映射闸门。
  ///
  /// 组合节点没有垂直能力，因此覆盖率检查排除它；其余需求仍必须声明能力。
  GenerationReadiness _checkAccountRoomComposition(
    BlueprintDocument blueprint,
    CompositionPlan plan,
    List<GenerationReadinessIssue> issues,
  ) {
    final composition = AccountRoomCompositionPlan.resolve(blueprint);
    issues.addAll(composition.blockers.map((message) =>
        GenerationReadinessIssue(GenerationReadinessArea.capability, message)));
    final nodes = blueprint.requirements.nodes;
    _checkCoverage(
        nodes
            .where((node) => node.id != accountRoomCompositionRequirementId)
            .toList(growable: false),
        issues);
    final capabilityNodes = nodes
        .where((node) => node.attributes['verticalCapabilityRef'] != null)
        .toList(growable: false);
    final capabilities = capabilityNodes
        .map((node) => node.attributes['verticalCapabilityRef'])
        .whereType<String>()
        .toSet();
    if (capabilities.length != 2 ||
        !capabilities.contains(identityAccessCapabilityId) ||
        !capabilities.contains(roomLifecycleCapabilityId)) {
      issues.add(const GenerationReadinessIssue(
          GenerationReadinessArea.capability,
          '账号/房间组合只覆盖账号登录与房间生命周期两项业务能力；其他能力需要单独配方。'));
    }
    final selected = <RequirementNode>[
      ...capabilityNodes.where((node) =>
          node.attributes['verticalCapabilityRef'] ==
              roomLifecycleCapabilityId ||
          node.attributes['verticalCapabilityRef'] ==
              identityAccessCapabilityId),
      ...nodes.where((node) => node.id == accountRoomCompositionRequirementId),
    ];
    _checkRequirements(blueprint, plan, selected, issues);
    return GenerationReadiness(
      profileId: issues.isEmpty ? composition.profileId : null,
      requirements: List<RequirementNode>.unmodifiable(selected),
      blockers: List<GenerationReadinessIssue>.unmodifiable(issues),
    );
  }

  GenerationReadiness _checkBusinessProfile(BlueprintDocument blueprint,
      CompositionPlan plan, List<GenerationReadinessIssue> issues) {
    final nodes = blueprint.requirements.nodes;
    _checkCoverage(nodes, issues);

    final capabilityNodes = nodes
        .where((node) => node.attributes['verticalCapabilityRef'] != null)
        .toList(growable: false);
    final capabilities = capabilityNodes
        .map((node) => node.attributes['verticalCapabilityRef'])
        .whereType<String>()
        .toSet();

    if (capabilities.difference({
      roomLifecycleCapabilityId,
      identityAccessCapabilityId,
      walletLedgerCapabilityId,
      walletOutboxDeliveryCapabilityId,
    }).isNotEmpty) {
      issues.add(
        const GenerationReadinessIssue(
          GenerationReadinessArea.capability,
          '当前可生成双玩家房间，或本地 guest/session 与房间的组合；'
          '其他功能会保留在待实现清单中。',
        ),
      );
      return GenerationReadiness(blockers: issues);
    }

    final hasIdentity = capabilities.contains(identityAccessCapabilityId);
    final hasWallet = capabilities.contains(walletLedgerCapabilityId);
    final hasWalletDelivery =
        capabilities.contains(walletOutboxDeliveryCapabilityId);
    if (hasWalletDelivery && !hasWallet) {
      issues.add(const GenerationReadinessIssue(
          GenerationReadinessArea.capability, '外部钱包投递必须绑定钱包账本能力。'));
      return GenerationReadiness(blockers: issues);
    }
    final hasRoom = capabilities.contains(roomLifecycleCapabilityId);

    if (hasWallet && !usesAccountAccess(blueprint)) {
      issues.add(const GenerationReadinessIssue(
        GenerationReadinessArea.capability,
        'Mongo 货币账本 profile 需要 B2a/B2b 账号身份与稳定玩家 UID。',
      ));
      return GenerationReadiness(blockers: issues);
    }

    if (hasIdentity && !hasRoom) {
      issues.add(
        const GenerationReadinessIssue(
          GenerationReadinessArea.capability,
          '身份与房间组合需要同时包含“双玩家房间生命周期”和“本地 guest/session”两项需求。',
        ),
      );
      return GenerationReadiness(blockers: issues);
    }
    if (!hasRoom) {
      issues.add(
        const GenerationReadinessIssue(
          GenerationReadinessArea.capability,
          '还没有“双玩家房间生命周期”需求。请先在项目与需求页添加该需求，'
          '或直接使用页面上的已确认示例。',
        ),
      );
      return GenerationReadiness(blockers: issues);
    }

    issues.addAll(const RuntimeProfileSupport()
        .issues(blueprint, identity: hasIdentity)
        .map((message) => GenerationReadinessIssue(
            GenerationReadinessArea.capability, message)));
    final selected = _selectRequirements(
        capabilityNodes, hasIdentity, hasWallet, hasWalletDelivery, issues);
    _checkRequirements(blueprint, plan, selected, issues);

    final selectedProfile = usesWalletOutboxDelivery(blueprint)
        ? walletOutboxDeliveryProfileId
        : usesWalletLedger(blueprint)
            ? walletLedgerProfileId
            : usesAccountAccess(blueprint)
                ? accountRoomProfileId
                : hasIdentity
                    ? identityRoomProfileId
                    : roomLifecycleProfileId;
    return GenerationReadiness(
      profileId: issues.isEmpty ? selectedProfile : null,
      requirements: List<RequirementNode>.unmodifiable(selected),
      blockers: List<GenerationReadinessIssue>.unmodifiable(issues),
    );
  }

  /// 选择配方需求并拒绝重复声明，保持生成与界面使用同一规则。
  List<RequirementNode> _selectRequirements(
      List<RequirementNode> capabilityNodes,
      bool hasIdentity,
      bool hasWallet,
      bool hasWalletDelivery,
      List<GenerationReadinessIssue> issues) {
    final roomNodes = capabilityNodes
        .where(
          (node) =>
              node.attributes['verticalCapabilityRef'] ==
              roomLifecycleCapabilityId,
        )
        .toList(growable: false);
    final identityNodes = capabilityNodes
        .where(
          (node) =>
              node.attributes['verticalCapabilityRef'] ==
              identityAccessCapabilityId,
        )
        .toList(growable: false);
    final walletNodes = capabilityNodes
        .where((node) =>
            node.attributes['verticalCapabilityRef'] ==
            walletLedgerCapabilityId)
        .toList(growable: false);
    final deliveryNodes = capabilityNodes
        .where((node) =>
            node.attributes['verticalCapabilityRef'] ==
            walletOutboxDeliveryCapabilityId)
        .toList(growable: false);
    if (roomNodes.length != 1 ||
        (hasIdentity && identityNodes.length != 1) ||
        (hasWallet && walletNodes.length != 1) ||
        (hasWalletDelivery && deliveryNodes.length != 1)) {
      issues.add(
        const GenerationReadinessIssue(
          GenerationReadinessArea.decision,
          '当前生成方案要求每项业务功能对应一个需求节点；请合并重复需求。',
        ),
      );
    }

    return [
      ...roomNodes,
      if (hasIdentity) ...identityNodes,
      if (hasWallet) ...walletNodes,
      if (hasWalletDelivery) ...deliveryNodes,
    ];
  }

  /// 校验已选需求的确认、状态归属、场景与契约覆盖；同步追加诊断。
  void _checkRequirements(
    BlueprintDocument blueprint,
    CompositionPlan plan,
    List<RequirementNode> selected,
    List<GenerationReadinessIssue> issues,
  ) {
    for (final node in selected) {
      if (node.decision != DecisionState.confirmed) {
        issues.add(
          GenerationReadinessIssue(
            GenerationReadinessArea.decision,
            '需求“${node.description}”尚未标记为“已确认”。',
            requirementId: node.id,
          ),
        );
      }
      final ownerRef = node.ownerRef;
      if (ownerRef == null || ownerRef.trim().isEmpty) {
        issues.add(
          GenerationReadinessIssue(
            GenerationReadinessArea.owner,
            '需求“${node.description}”还没有指定由哪个角色负责维护状态。',
            requirementId: node.id,
          ),
        );
      } else {
        final ownerCount = blueprint.architecture.allObjects
            .where((object) => object.id == ownerRef)
            .length;
        if (ownerCount != 1) {
          issues.add(
            GenerationReadinessIssue(
              GenerationReadinessArea.owner,
              '需求 ${node.id} 引用的 owner $ownerRef 不在架构对象中，或不是唯一对象。',
              requirementId: node.id,
            ),
          );
        }
      }
      final acceptanceKinds = blueprint.requirements.acceptanceCases
          .where(
            (item) =>
                node.acceptanceRefs.contains(item.id) &&
                item.requirementRef == node.id,
          )
          .map((item) => item.kind)
          .toSet();
      final missingKinds = _requiredAcceptanceKinds.difference(acceptanceKinds);
      if (missingKinds.isNotEmpty) {
        final labels = missingKinds
            .map((kind) => _acceptanceKindLabels[kind] ?? kind)
            .join('、');
        issues.add(
          GenerationReadinessIssue(
            GenerationReadinessArea.acceptance,
            '需求 ${node.id} 的验收还缺少：$labels。',
            requirementId: node.id,
          ),
        );
      }
      if (!plan.contracts.any(
        (contract) => contract.requirementRef == node.id,
      )) {
        issues.add(
          GenerationReadinessIssue(
            GenerationReadinessArea.contract,
            '需求 ${node.id} 尚未映射到组合契约，无法生成可追踪的业务代码。',
            requirementId: node.id,
          ),
        );
      }
    }
  }

  /// 未声明垂直能力的需求也必须保留为阻断，不能静默忽略。
  void _checkCoverage(
    List<RequirementNode> nodes,
    List<GenerationReadinessIssue> issues,
  ) {
    for (final node in nodes.where(
      (node) => node.attributes['verticalCapabilityRef'] == null,
    )) {
      issues.add(GenerationReadinessIssue(
        GenerationReadinessArea.requirementCoverage,
        '需求“${node.description}”（${node.id}）尚未关联具体业务功能，'
        '需要补齐关联后，才能检查当前生成方案是否覆盖这项需求。',
        requirementId: node.id,
      ));
    }
  }
}

/// 来源审查和装配准入相互独立，视图及导航历史不参与判断。
enum ServiceSourceState {
  unneeded, first, reopen, outdated, confirmed;

  static const repositoryId = 'repository.working-tree';
  static bool hasSnapshot(BlueprintDocument blueprint) =>
      blueprint.artifacts.any((a) => a.id == repositoryId);
  bool get requiresReview => this != unneeded && this != confirmed;
}
