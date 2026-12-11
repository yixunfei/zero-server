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
import 'config_csv_generation.dart';
import 'network_probe_generation.dart';
import 'rpc_query_generation.dart';
import 'owner_state_generation.dart';
import 'operations_generation.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'identity_access_example.dart';
import 'project_generation.dart';
import 'room_lifecycle_example.dart';
import 'account_access_example.dart';
import 'account_room_composition.dart';
import 'wallet_ledger_example.dart';
import 'service_assembly_plan.dart';

/// 将已审查的仓库实现绑定到精确契约；来源由基础设施读取，规则保持纯 Dart。
class RepositoryImplementationBinding {
  const RepositoryImplementationBinding();

  /// 绑定房间源码与可选身份配方，不覆盖用户已经声明的其他实现选择。
  /// 同步返回新蓝图，保留所有设计对象；冲突时抛出生成异常。
  BlueprintDocument bind(BlueprintDocument blueprint, ArtifactSource source) {
    final additions = <ProviderBinding>[];
    if (ServiceAssemblyPlan.applies(blueprint)) {
      final assembly = ServiceAssemblyPlan.resolve(blueprint);
      if (!assembly.valid || blueprint.bindings.isNotEmpty) {
        throw const ProjectGenerationException('职责装配或来源尚未通过审查，不能绑定实现。');
      }
      additions.addAll(assembly.bindings);
    }
    for (final requirement in blueprint.requirements.nodes) {
      final binding = _compositionBinding(blueprint, requirement, source) ??
          _operationsBinding(blueprint, requirement, source) ??
          _technicalBinding(blueprint, requirement, source) ??
          _businessBinding(blueprint, requirement, source);
      if (binding != null) additions.add(binding);
    }
    if (blueprint.artifacts.any((artifact) => artifact.id == source.id)) {
      throw const ProjectGenerationException('仓库快照来源 ID 已被占用，请先审查来源。');
    }
    return BlueprintDocument(
        schema: blueprint.schema,
        schemaVersion: blueprint.schemaVersion,
        catalogVersion: blueprint.catalogVersion,
        project: blueprint.project,
        requirements: blueprint.requirements,
        architecture: blueprint.architecture,
        selections: blueprint.selections,
        configuration: blueprint.configuration,
        contracts: blueprint.contracts,
        bindings: [...blueprint.bindings, ...additions],
        artifacts: [...blueprint.artifacts, source],
        repositories: blueprint.repositories,
        decisions: blueprint.decisions,
        openQuestions: blueprint.openQuestions,
        extensions: blueprint.extensions,
        editorView: blueprint.editorView);
  }

  /// 双玩家房间的精确绑定，由首次生成与显式来源重审共同识别。
  static ProviderBinding roomLifecycleBinding(
          String contractRef, String artifactRef) =>
      ProviderBinding(
          contractRef: contractRef,
          providerId: 'repository.zero-room.local',
          moduleId: 'zero-room',
          artifactRef: artifactRef,
          generatedFiles: const [
            'src/main/java/group/zn/zero/prototype/Room.java'
          ]);

  /// 组合绑定必须消费同一已验证能力计划。
  ProviderBinding? _compositionBinding(BlueprintDocument blueprint,
      RequirementNode requirement, ArtifactSource source) {
    final profile = requirement.attributes['runtimeProfile'];
    if (profile == networkPostgresqlMonitorProfileId) {
      if (NetworkPostgresqlMonitorPlan.resolve(blueprint).blockers.isNotEmpty ||
          blueprint.bindings.isNotEmpty) {
        throw const ProjectGenerationException('业务文档绑定冲突。');
      }
      return networkPostgresqlMonitorBinding;
    }
    if (profile == networkMongoDataProfileId) {
      if (NetworkMongoDataPlan.resolve(blueprint).blockers.isNotEmpty ||
          blueprint.bindings.isNotEmpty) {
        throw const ProjectGenerationException('业务文档绑定冲突。');
      }
      return networkMongoDataBinding;
    }
    if (profile == networkPostgresqlDataProfileId) {
      if (NetworkPostgresqlDataPlan.resolve(blueprint).blockers.isNotEmpty ||
          blueprint.bindings.isNotEmpty) {
        throw const ProjectGenerationException('业务文档绑定冲突。');
      }
      return networkPostgresqlDataBinding;
    }
    if (profile == networkRpcConfigMonitorProfileId) {
      if (NetworkRpcConfigMonitorPlan.resolve(blueprint).blockers.isNotEmpty ||
          blueprint.bindings.isNotEmpty) {
        throw const ProjectGenerationException('RPC启动配置绑定冲突。');
      }
      return networkRpcConfigMonitorBinding;
    }
    if (profile == networkRpcConfigProfileId) {
      if (NetworkRpcConfigPlan.resolve(blueprint).blockers.isNotEmpty ||
          blueprint.bindings.isNotEmpty) {
        throw const ProjectGenerationException('RPC启动配置绑定冲突。');
      }
      return networkRpcConfigBinding;
    }
    if (profile == networkRpcQueryProfileId) {
      if (NetworkRpcQueryPlan.resolve(blueprint).blockers.isNotEmpty ||
          blueprint.bindings.isNotEmpty) {
        throw const ProjectGenerationException('业务文档绑定冲突。');
      }
      return networkRpcQueryBinding;
    }
    if (profile == networkMemoryDataProfileId) {
      if (NetworkMemoryDataPlan.resolve(blueprint).blockers.isNotEmpty ||
          blueprint.bindings.isNotEmpty) {
        throw const ProjectGenerationException('业务文档绑定冲突。');
      }
      return networkMemoryDataBinding;
    }
    if (profile == networkPostgresqlConfigMonitorProfileId) {
      if (NetworkPostgresqlConfigMonitorPlan.resolve(blueprint)
              .blockers
              .isNotEmpty ||
          blueprint.bindings.isNotEmpty) {
        throw const ProjectGenerationException('业务配置绑定冲突。');
      }
      return networkPostgresqlConfigMonitorBinding;
    }
    if (profile == networkPostgresqlConfigProfileId) {
      if (NetworkPostgresqlConfigPlan.resolve(blueprint).blockers.isNotEmpty ||
          blueprint.bindings.isNotEmpty) {
        throw const ProjectGenerationException('业务配置绑定冲突。');
      }
      return networkPostgresqlConfigBinding;
    }
    if (profile == networkConfigProfileId) {
      if (NetworkConfigPlan.resolve(blueprint).blockers.isNotEmpty ||
          blueprint.bindings.isNotEmpty) {
        throw const ProjectGenerationException('业务配置绑定冲突。');
      }
      return networkConfigBinding;
    }
    if (profile == networkRpcMonitorProfileId) {
      if (NetworkRpcMonitorPlan.resolve(blueprint).blockers.isNotEmpty ||
          blueprint.bindings.isNotEmpty) {
        throw const ProjectGenerationException('网络RPC监控绑定冲突。');
      }
      return networkRpcMonitorBinding;
    }
    if (profile == networkMonitorProfileId) {
      if (NetworkMonitorPlan.resolve(blueprint).blockers.isNotEmpty ||
          blueprint.bindings.isNotEmpty) {
        throw const ProjectGenerationException('业务监控绑定冲突。');
      }
      return networkMonitorBinding;
    }
    if (profile == rpcMonitorProfileId) {
      if (RpcMonitorPlan.resolve(blueprint).blockers.isNotEmpty ||
          blueprint.bindings.isNotEmpty) {
        throw const ProjectGenerationException('认证查询监控绑定冲突。');
      }
      return rpcMonitorBinding;
    }
    if (profile == configMonitorProfileId) {
      if (ConfigMonitorPlan.resolve(blueprint).blockers.isNotEmpty ||
          blueprint.bindings.isNotEmpty) {
        throw const ProjectGenerationException('启动配置监控绑定冲突。');
      }
      return configMonitorBinding;
    }
    if (accountRoomCompositionProfileIds.contains(profile)) {
      if (blueprint.bindings
          .any((b) => b.contractRef == 'contract.${requirement.id}')) {
        throw const ProjectGenerationException('账号/房间组合契约已有绑定，不能自动替换。');
      }
      final composition = AccountRoomCompositionPlan.resolve(blueprint);
      if (composition.blockers.isNotEmpty) {
        throw ProjectGenerationException(composition.blockers.first);
      }
      return accountRoomCompositionBinding(profile as String,
          config: composition.hasConfig, monitoring: composition.hasMonitor);
    }
    return null;
  }

  /// 运维、GM绑定保留既有精确契约及冲突拒绝。
  ProviderBinding? _operationsBinding(BlueprintDocument blueprint,
      RequirementNode requirement, ArtifactSource source) {
    if (requirement.attributes['runtimeProfile'] == configOperationsProfileId) {
      if (blueprint.bindings
          .any((b) => b.contractRef == configOperationsBinding.contractRef)) {
        throw const ProjectGenerationException('配置运维已有绑定，不能自动替换。');
      }
      return configOperationsBinding;
    }
    if (requirement.attributes['runtimeProfile'] == localOperationsProfileId) {
      if (blueprint.bindings
          .any((b) => b.contractRef == 'contract.${requirement.id}')) {
        throw const ProjectGenerationException('本机运维契约已有绑定，不能自动替换。');
      }
      return const ProviderBinding(
        contractRef: 'contract.ops.local',
        providerId: 'repository.zero-ops.local',
        moduleId: 'zero-gm-rest',
        artifactRef: 'repository.working-tree',
        templateRef: localOperationsProfileId,
        generatedFiles: [
          'src/main/java/group/zn/zero/prototype/ops/LocalOperationsMain.java',
          'src/test/java/group/zn/zero/prototype/ops/LocalOperationsContractTest.java',
        ],
      );
    }
    if (requirement.attributes['runtimeProfile'] == gmMaintenanceProfileId) {
      if (blueprint.bindings
          .any((b) => b.contractRef == 'contract.${requirement.id}')) {
        throw const ProjectGenerationException('GM 契约已有绑定，不能自动替换。');
      }
      return ProviderBinding(
          contractRef: 'contract.${requirement.id}',
          providerId: 'repository.zero-gm.maintenance-local',
          moduleId: 'zero-gm-rest',
          artifactRef: source.id,
          templateRef: gmMaintenanceProfileId,
          generatedFiles: const [
            'src/main/java/group/zn/zero/prototype/gm/GmMain.java',
            'src/test/java/group/zn/zero/prototype/gm/GmContractTest.java'
          ]);
    }
    return null;
  }

  /// 独立技术能力绑定，不混入账号/房间的可选装配。
  ProviderBinding? _technicalBinding(BlueprintDocument blueprint,
      RequirementNode requirement, ArtifactSource source) {
    if (requirement.attributes['runtimeProfile'] == monitorProfileId) {
      if (blueprint.bindings
          .any((b) => b.contractRef == 'contract.${requirement.id}')) {
        throw const ProjectGenerationException('监控契约已有绑定，不能自动替换。');
      }
      return ProviderBinding(
          contractRef: 'contract.${requirement.id}',
          providerId: 'repository.zero-monitor.jvm-local',
          moduleId: 'zero-monitor',
          artifactRef: source.id,
          templateRef: monitorProfileId,
          generatedFiles: const [
            'src/main/java/group/zn/zero/prototype/monitor/MonitorMain.java'
          ]);
    }
    if (requirement.attributes['runtimeProfile'] == configCsvProfileId) {
      if (blueprint.bindings
          .any((b) => b.contractRef == 'contract.${requirement.id}')) {
        throw const ProjectGenerationException('配置契约已有绑定，不能自动替换。');
      }
      return ProviderBinding(
          contractRef: 'contract.${requirement.id}',
          providerId: 'repository.zero-hot-update.csv-startup',
          moduleId: 'zero-hot-update',
          artifactRef: source.id,
          templateRef: configCsvProfileId,
          generatedFiles: const [
            'src/main/java/group/zn/zero/prototype/config/GameConfig.java'
          ]);
    }
    if (ownerStateProfileIds
        .contains(requirement.attributes['runtimeProfile'])) {
      if (blueprint.bindings
          .any((b) => b.contractRef == 'contract.${requirement.id}')) {
        throw const ProjectGenerationException('有主资源契约已有绑定，不能自动替换。');
      }
      return ProviderBinding(
          contractRef: 'contract.${requirement.id}',
          providerId: 'repository.zero-ownership-prototype',
          moduleId: 'zero-ownership-prototype',
          artifactRef: source.id,
          templateRef: requirement.attributes['runtimeProfile'] as String,
          generatedFiles: const [
            'src/main/java/group/zn/zero/prototype/OwnerStateMain.java'
          ]);
    }
    if (requirement.attributes['runtimeProfile'] == rpcQueryProfileId) {
      if (blueprint.bindings
          .any((b) => b.contractRef == 'contract.${requirement.id}')) {
        throw const ProjectGenerationException('RPC 契约已有绑定，不能自动替换。');
      }
      return ProviderBinding(
          contractRef: 'contract.${requirement.id}',
          providerId: 'repository.zero-rpc-query',
          moduleId: 'zero-rpc-query',
          artifactRef: source.id,
          templateRef: rpcQueryProfileId,
          generatedFiles: const [
            'src/main/java/group/zn/zero/prototype/RpcQueryMain.java'
          ]);
    }
    if (requirement.attributes['runtimeProfile'] == networkProbeProfileId) {
      if (blueprint.bindings
          .any((b) => b.contractRef == 'contract.${requirement.id}')) {
        throw const ProjectGenerationException('诊断契约已有绑定，不能自动替换。');
      }
      return ProviderBinding(
          contractRef: 'contract.${requirement.id}',
          providerId: 'repository.zero-net-probe',
          moduleId: 'zero-net-probe',
          artifactRef: source.id,
          templateRef: networkProbeProfileId,
          generatedFiles: const [
            'src/main/java/group/zn/zero/prototype/NetworkProbeMain.java'
          ]);
    }
    return null;
  }

  /// 业务垂直能力绑定保留身份、房间和钱包的既有来源规则。
  ProviderBinding? _businessBinding(BlueprintDocument blueprint,
      RequirementNode requirement, ArtifactSource source) {
    final capability = requirement.attributes['verticalCapabilityRef'];
    final contract = 'contract.${requirement.id}';
    final room = capability == roomLifecycleCapabilityId
        ? roomLifecycleBinding(contract, source.id)
        : null;
    final provider = room?.providerId ??
        switch (capability) {
          walletLedgerCapabilityId =>
            'repository.zero-wallet.mongo-transaction',
          walletOutboxDeliveryCapabilityId =>
            'repository.zero-wallet.outbox-kafka',
          identityAccessCapabilityId => usesAccountAccess(blueprint)
              ? 'repository.zero-auth.redis'
              : 'recipe.identity.local-guest',
          _ => null,
        };
    if (provider == null) return null;
    if (blueprint.bindings.any((binding) => binding.contractRef == contract)) {
      throw ProjectGenerationException('契约 $contract 已声明实现；请先审查并移除旧绑定，不能自动替换。');
    }
    if (room != null) return room;
    return ProviderBinding(
        contractRef: contract,
        providerId: provider,
        moduleId: capability == walletOutboxDeliveryCapabilityId
            ? 'zero-outbox-kafka'
            : capability == walletLedgerCapabilityId
                ? 'zero-game-persistence-mongo'
                : usesAccountAccess(blueprint)
                    ? 'zero-auth-redis'
                    : null,
        artifactRef: capability == walletOutboxDeliveryCapabilityId ||
                capability == walletLedgerCapabilityId ||
                usesAccountAccess(blueprint)
            ? source.id
            : null,
        templateRef: capability == walletOutboxDeliveryCapabilityId
            ? walletOutboxDeliveryProfileId
            : capability == walletLedgerCapabilityId
                ? walletLedgerProfileId
                : capability == identityAccessCapabilityId
                    ? (usesAccountAccess(blueprint)
                        ? accountRoomProfileId
                        : identityRoomProfileId)
                    : null,
        generatedFiles: [
          capability == walletOutboxDeliveryCapabilityId
              ? 'vendor/zero-outbox-kafka/src/main/java/group/zn/zero/outbox/kafka/KafkaWalletChangedConsumer.java'
              : capability == walletLedgerCapabilityId
                  ? 'src/main/java/group/zn/zero/prototype/MongoGamePersistence.java'
                  : usesAccountAccess(blueprint)
                      ? 'src/main/java/group/zn/zero/prototype/LoginServer.java'
                      : 'src/main/java/group/zn/zero/prototype/SessionService.java'
        ]);
  }
}
