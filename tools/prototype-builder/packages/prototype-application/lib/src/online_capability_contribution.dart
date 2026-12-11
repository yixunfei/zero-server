import 'package:prototype_domain/prototype_domain.dart';

/// 职责装配中的能力贡献；来源、契约和依赖读取同一声明。
///
/// 不代表预设或整份工程配方。runtimeGap 非空时仅能审查契约，不能取得资源
/// 或生成运行入口；补齐实现和运行证据后才可解除该能力的准入阻断。
class OnlineCapabilityContribution {
  final String module;
  final Set<String> requiredModules;
  final List<String> inputs;
  final List<String> outputs;
  final Map<String, String> operationPolicies;
  final String? runtimeGap;

  const OnlineCapabilityContribution({
    required this.module,
    required this.requiredModules,
    required this.inputs,
    required this.outputs,
    required this.operationPolicies,
    this.runtimeGap,
  });

  /// 按真实模块贡献推导共享主题资源，不强迫聊天/Boss再选择私人状态推送。
  bool get usesTopicSnapshots => requiredModules.contains('zero-state-sync');

  /// 仅共同的资源生命周期共用；重复、超时及恢复由具体操作定义。
  Map<String, String> get failurePolicy => Map.unmodifiable({
        'failure': 'explicit-error-no-provider-fallback',
        'drain': 'stop-admission-and-await-actual-completion',
        'close': 'owner-closes-owned-resources-reverse-order',
        ...operationPolicies,
      });
}

/// 穷尽稳定能力ID；新增能力必须补明确贡献，不能落入其他能力的默认模板。
OnlineCapabilityContribution onlineCapabilityContribution(
        OnlineCapability capability) =>
    switch (capability) {
      OnlineCapability.userData => const OnlineCapabilityContribution(
            module: 'zero-data-json',
            requiredModules: {
              'zero-data-json'
            },
            inputs: [
              'authenticated-subject-and-private-document-request'
            ],
            outputs: [
              'private-document-or-stable-error'
            ],
            operationPolicies: {
              'normal': 'authorized-private-document-cas',
              'timeout': 'read-unavailable-or-write-unknown-no-automatic-retry',
              'duplicate': 'last-document-operation-only',
              'overload': 'bounded-store-rejection-may-require-write-query',
              'restart': 'empty-volatile-documents-no-durable-receipts',
              'recovery': 'query-private-document-and-last-operation',
              'unknownResult':
                  'query-before-new-intent-absence-is-not-durable-proof',
            }),
      OnlineCapability.statePush => const OnlineCapabilityContribution(
            module: 'zero-state-sync',
            requiredModules: {
              'zero-state-sync'
            },
            inputs: [
              'authenticated-private-topic-subscription'
            ],
            outputs: [
              'versioned-snapshot-or-disconnection'
            ],
            operationPolicies: {
              'normal': 'authorized-snapshot-read-and-subscription',
              'timeout': 'subscription-delivery-unconfirmed-resnapshot',
              'duplicate': 'snapshot-version-not-business-write-idempotency',
              'overload': 'bounded-reject-or-slow-subscriber-disconnect',
              'restart': 'empty-volatile-snapshots',
              'recovery': 'reauthenticate-and-resnapshot',
              'unknownResult':
                  'no-client-write-endpoint-reconnect-current-snapshot',
            }),
      OnlineCapability.chat => const OnlineCapabilityContribution(
            module: 'zero-social',
            requiredModules: {
              'zero-social',
              'zero-state-sync'
            },
            inputs: [
              'authenticated-channel-message-history-or-receipt-query'
            ],
            outputs: [
              'accepted-message-receipt-or-bounded-window-with-gap'
            ],
            operationPolicies: {
              'normal': 'channel-acl-server-sequence-accepted-not-delivered',
              'timeout': 'send-unknown-query-original-key-no-automatic-retry',
              'duplicate':
                  'same-subject-channel-key-and-content-replays-receipt',
              'overload':
                  'reject-before-commit-receipts-never-silently-evicted',
              'restart': 'new-owner-epoch-old-submission-result-unknown',
              'recovery': 'reauthenticate-read-window-gap-and-subscribe',
              'unknownResult': 'query-original-key-and-owner-epoch',
            }),
      OnlineCapability.friends => const OnlineCapabilityContribution(
            module: 'zero-social',
            requiredModules: {
              'zero-social'
            },
            inputs: [
              'authenticated-pair-transition-list-or-receipt-query'
            ],
            outputs: [
              'versioned-bilateral-relation-or-operation-receipt'
            ],
            operationPolicies: {
              'normal':
                  'canonical-pair-authorized-transition-and-atomic-indexes',
              'timeout':
                  'transition-unknown-query-original-key-no-automatic-retry',
              'duplicate': 'same-subject-key-and-intent-replays-receipt',
              'overload': 'reject-before-commit-retain-tombstones-and-receipts',
              'restart': 'new-owner-epoch-volatile-relations-not-restored',
              'recovery': 'query-relation-version-and-original-receipt',
              'unknownResult': 'query-original-key-and-owner-epoch',
            }),
      OnlineCapability.ranking => const OnlineCapabilityContribution(
            module: 'zero-ranking',
            requiredModules: {
              'zero-ranking'
            },
            inputs: [
              'authenticated-ranking-read-or-trusted-server-score'
            ],
            outputs: [
              'bounded-top-player-rank-or-score-submission-receipt'
            ],
            operationPolicies: {
              'normal': 'player-read-only-trusted-business-score-update',
              'timeout': 'read-unavailable-trusted-write-unknown-query-receipt',
              'duplicate': 'exact-submission-replay-retired-sequence-rejected',
              'overload':
                  'reject-before-index-mutation-with-finite-total-budgets',
              'restart': 'new-owner-epoch-old-submission-result-unknown',
              'recovery': 'query-original-submission-not-current-score-alone',
              'unknownResult': 'query-receipt-retirement-and-owner-epoch',
            }),
      OnlineCapability.worldBoss => const OnlineCapabilityContribution(
            module: 'zero-boss',
            requiredModules: {
              'zero-boss',
              'zero-state-sync'
            },
            inputs: [
              'authenticated-boss-permit-bounded-action-evidence-or-query'
            ],
            outputs: [
              'authoritative-boss-snapshot-or-validated-submission-receipt'
            ],
            operationPolicies: {
              'normal':
                  'server-validation-permit-cas-atomic-health-and-receipt',
              'timeout':
                  'submission-unknown-query-original-key-no-automatic-retry',
              'duplicate':
                  'replay-original-intent-before-version-check-consume-once',
              'overload':
                  'reject-before-commit-bounded-permits-validation-receipts',
              'restart': 'new-owner-epoch-old-submission-result-unknown',
              'recovery': 'query-original-receipt-and-current-boss-snapshot',
              'unknownResult':
                  'in-progress-is-not-unexecuted-old-epoch-is-unknown',
            }),
    };

/// 编辑与修复使用实际运行位置的说明。在线需求仍使用目录的原说明。
String serviceCapabilityDescription(
        OnlineCapability capability, ServiceRuntimeLocation location) =>
    location == ServiceRuntimeLocation.local
        ? _localCapability(capability).description
        : capability.description;

/// 按职责的实际入口描述契约，模块贡献及装配缺口共用原声明。
OnlineCapabilityContribution serviceCapabilityContribution(
    OnlineCapability capability, ServiceRuntimeLocation location) {
  final online = onlineCapabilityContribution(capability);
  if (location == ServiceRuntimeLocation.server) return online;
  final local = _localCapability(capability);
  return OnlineCapabilityContribution(
    module: online.module,
    requiredModules: online.requiredModules,
    inputs: local.inputs,
    outputs: local.outputs ?? online.outputs,
    operationPolicies: Map.unmodifiable({
      ...online.operationPolicies,
      'timeout': 'caller-owned;no-background-timeout',
      ...local.policies,
    }),
    runtimeGap: online.runtimeGap,
  );
}

typedef _LocalCapability = ({
  String description,
  List<String> inputs,
  List<String>? outputs,
  Map<String, String> policies,
});

_LocalCapability _localCapability(OnlineCapability capability) =>
    switch (capability) {
      OnlineCapability.statePush => const (
          description: '在当前模块读取版本化快照。业务可以在本地发布更新。',
          inputs: ['local-subject-snapshot-request'],
          outputs: ['versioned-local-snapshot-or-stable-error'],
          policies: {
            'normal': 'local-snapshot-read-and-business-publication',
            'overload': 'bounded-snapshot-rejection',
            'recovery': 'read-current-local-snapshot',
            'unknownResult': 'read-current-version-no-business-write-replay',
          },
        ),
      OnlineCapability.userData => const (
          description: '以本地主体读写负责模块的私有内存数据，支持版本校验。',
          inputs: ['local-subject-and-private-document-request'],
          outputs: null,
          policies: {
            'normal': 'local-subject-private-document-cas',
            'overload': 'bounded-store-rejection',
          },
        ),
      OnlineCapability.chat => const (
          description: '在当前模块发送频道消息、读取历史与查询收据，访问由本地规则约束。',
          inputs: ['local-channel-message-history-or-receipt-query'],
          outputs: null,
          policies: {
            'normal': 'local-channel-acl-and-sequence',
            'recovery': 'read-local-window-gap-and-original-receipt',
          },
        ),
      OnlineCapability.friends => const (
          description: '按本地主体读取关系。双边关系变更需要两个已知主体。',
          inputs: ['local-relationship-list-or-receipt-query'],
          outputs: ['local-relationship-page-receipt-or-stable-error'],
          policies: {
            'normal': 'local-read-pair-change-needs-two-known-subjects',
            'duplicate': 'pair-change-unavailable-for-single-local-subject',
            'overload': 'bounded-query-rejection',
            'recovery': 'query-local-relations-and-original-receipt',
            'unknownResult': 'local-read-failure-propagates',
          },
        ),
      OnlineCapability.ranking => const (
          description: '查询当前模块的榜单。分数更新由受信业务入口处理。',
          inputs: ['local-ranking-query-or-trusted-business-score'],
          outputs: null,
          policies: {},
        ),
      OnlineCapability.worldBoss => const (
          description: '在当前模块读取 Boss 状态、申请凭证和验证提交。业务可以替换验证规则。',
          inputs: ['local-boss-permit-bounded-action-evidence-or-query'],
          outputs: ['local-boss-snapshot-or-validated-submission-receipt'],
          policies: {
            'normal': 'local-validation-permit-cas-health-and-receipt',
          },
        ),
    };
