import 'package:prototype_domain/prototype_domain.dart';
import 'project_generation.dart';

import 'example_blueprint.dart';

/// 钱包账本的设计能力键与已登记生成 profile。
const walletLedgerCapabilityId = 'economy.wallet';
const walletLedgerProfileId = 'account-wallet-mongo-replica-set-v1';
const walletOutboxDeliveryCapabilityId = 'economy.wallet.delivery';
const walletOutboxDeliveryProfileId = 'account-wallet-outbox-kafka-v1';

/// 判断蓝图是否明确包含钱包业务需求，不根据 Mongo 选项推测业务语义。
bool usesWalletLedger(BlueprintDocument blueprint) =>
    blueprint.requirements.nodes.any((node) =>
        node.attributes['verticalCapabilityRef'] == walletLedgerCapabilityId);

/// 判断蓝图是否明确选择真实外部 outbox 投递；不从 Kafka/RPC 选项推测。
bool usesWalletOutboxDelivery(BlueprintDocument blueprint) =>
    blueprint.requirements.nodes.any((node) =>
        node.attributes['verticalCapabilityRef'] ==
        walletOutboxDeliveryCapabilityId);

/// 在已确认钱包需求上添加外部投递需求；必须显式调用，不改变原钱包 profile。
class WalletOutboxDeliveryRequirementUseCase {
  const WalletOutboxDeliveryRequirementUseCase();

  BlueprintDocument addTo(BlueprintDocument blueprint) {
    if (!usesWalletLedger(blueprint)) {
      throw const ProjectGenerationException('外部钱包投递需要先选择钱包账本能力。');
    }
    if (usesWalletOutboxDelivery(blueprint)) return blueprint;
    final ids = blueprint.requirements.nodes.map((node) => node.id).toSet();
    final ownerId = _unique(
        blueprint.architecture.allObjects.map((item) => item.id).toSet(),
        'role.wallet-outbox-owner');
    final requirementId = _unique(ids, 'wallet.outbox.delivery');
    final requirement = RequirementNode(
      id: requirementId,
      description: '将钱包 WalletChanged 事件至少一次投递到 Kafka，并由幂等观察消费者处理。',
      decision: DecisionState.confirmed,
      ownerRef: ownerId,
      stateRefs: const ['state.wallet.outbox', 'state.wallet.consumer-inbox'],
      constraintRefs: const [
        'constraint.wallet.delivery=at-least-once',
        'constraint.wallet.consumer=idempotent-inbox',
        'constraint.wallet.order=account-version-not-strict-order',
      ],
      acceptanceRefs: [
        '$requirementId.acceptance.positive',
        '$requirementId.acceptance.invalid',
        '$requirementId.acceptance.duplicate',
        '$requirementId.acceptance.recovery',
        '$requirementId.acceptance.unknown',
      ],
      attributes: const {
        'verticalCapabilityRef': walletOutboxDeliveryCapabilityId
      },
    );
    final owner = BlueprintObject(
      id: ownerId,
      kind: 'role',
      name: 'Wallet outbox delivery owner',
      scope: ScopeKind.role,
      attributes: const {
        'executionScope': 'independent-outbox-processes',
        'stateOwnerFor': walletOutboxDeliveryCapabilityId
      },
      status: const ObjectStatus(
        decision: DecisionState.confirmed,
        tool: ToolCapabilityState.editable,
        implementation: ImplementationState.absent,
        verification: VerificationState.generatable,
      ),
    );
    final acceptance = [
      AcceptanceCase(
        id: '$requirementId.acceptance.positive',
        requirementRef: requirementId,
        title: '提交钱包交易后产生可投递事件',
        kind: 'positive',
        steps: ['提交钱包交易', '运行 outbox dispatcher'],
        assertions: ['原事件 ID 和摘要保持不变', 'broker 收到 WalletChanged v1'],
      ),
      AcceptanceCase(
        id: '$requirementId.acceptance.invalid',
        requirementRef: requirementId,
        title: '非法或未知 schema 被隔离',
        kind: 'invalid',
        steps: ['投递非法事件', '检查 consumer failure 集合'],
        assertions: ['持久隔离后才推进 offset', '不产生观察副作用'],
      ),
      AcceptanceCase(
        id: '$requirementId.acceptance.duplicate',
        requirementRef: requirementId,
        title: '重复消费只更新一次观察投影',
        kind: 'duplicate',
        steps: ['提交钱包交易', '重复消费同一事件'],
        assertions: ['inbox 只保留一份', 'observedEventCount 不重复增加'],
      ),
      AcceptanceCase(
        id: '$requirementId.acceptance.recovery',
        requirementRef: requirementId,
        title: 'provider 或消费者重启后可恢复',
        kind: 'recovery',
        steps: ['暂停 provider', '恢复 dispatcher 和 consumer'],
        assertions: ['原事件按原 ID 重试', '投影最终幂等收敛'],
      ),
      AcceptanceCase(
        id: '$requirementId.acceptance.unknown',
        requirementRef: requirementId,
        title: '发送结果未知时保留原事件',
        kind: 'unknownResult',
        steps: ['模拟 broker ack 后本地确认丢失', '查询 outbox 状态'],
        assertions: ['记录 UNKNOWN 或 DEAD', '禁止换新 ID 重放资产'],
      ),
    ];
    return appendCapabilityExample(blueprint, requirement, owner, acceptance);
  }

  String _unique(Set<String> ids, String base) {
    var value = base;
    for (var suffix = 2; ids.contains(value); suffix++) value = '$base.$suffix';
    return value;
  }
}

/// 添加已确认的钱包账本场景；身份方案由调用方先明确选择。
class WalletLedgerRequirementUseCase {
  const WalletLedgerRequirementUseCase();

  BlueprintDocument addTo(BlueprintDocument blueprint) {
    if (usesWalletLedger(blueprint)) return blueprint;
    final ids =
        blueprint.architecture.allObjects.map((object) => object.id).toSet();
    final requirementIds =
        blueprint.requirements.nodes.map((node) => node.id).toSet();
    final ownerId = _unique(ids, 'role.wallet-owner');
    final requirementId = _unique(requirementIds, 'wallet.ledger');
    final acceptance = _acceptanceCases(requirementId);
    final requirement = RequirementNode(
      id: requirementId,
      description:
          '维护玩家货币余额、不可变账本、幂等收据和事务 outbox；变更按稳定玩家 UID 和 transactionId 对账。',
      decision: DecisionState.confirmed,
      ownerRef: ownerId,
      stateRefs: const ['state.wallet.account', 'state.wallet.ledger'],
      constraintRefs: const [
        'constraint.wallet.storage=mongodb-replica-set',
        'constraint.wallet.idempotency=realm-player-currency-transaction',
        'constraint.wallet.amount=positive-minor-unit',
        'constraint.wallet.restart=receipt-recoverable',
      ],
      acceptanceRefs: acceptance.map((item) => item.id).toList(),
      attributes: const {'verticalCapabilityRef': walletLedgerCapabilityId},
    );
    final owner = BlueprintObject(
      id: ownerId,
      kind: 'role',
      name: 'Wallet ledger state owner',
      scope: ScopeKind.role,
      attributes: const {
        'executionScope': 'game-process',
        'stateOwnerFor': walletLedgerCapabilityId,
      },
      status: const ObjectStatus(
        decision: DecisionState.confirmed,
        tool: ToolCapabilityState.editable,
        implementation: ImplementationState.absent,
        verification: VerificationState.generatable,
      ),
    );
    return appendCapabilityExample(blueprint, requirement, owner, acceptance);
  }

  List<AcceptanceCase> _acceptanceCases(String id) => [
        AcceptanceCase(
          id: '$id.acceptance.positive',
          requirementRef: id,
          title: '货币入账后余额、账本、收据和 outbox 一致',
          kind: 'positive',
          steps: const ['可信服务提交 CREDIT', '查询余额和交易结果'],
          assertions: const ['返回 APPLIED', '余额和账本只增加一次', 'outbox 状态为 PENDING'],
        ),
        AcceptanceCase(
          id: '$id.acceptance.invalid',
          requirementRef: id,
          title: '余额不足、金额非法或客户端发放被拒绝',
          kind: 'invalid',
          steps: const ['提交超余额 DEBIT', '客户端发送 wallet.grant'],
          assertions: const ['返回稳定拒绝', '不产生部分资产变更'],
        ),
        AcceptanceCase(
          id: '$id.acceptance.duplicate',
          requirementRef: id,
          title: '同一 transactionId 重复请求只生效一次',
          kind: 'duplicate',
          steps: const ['并发提交相同命令', '按相同键再次提交'],
          assertions: const ['返回同一收据', '账本只有一条记录'],
        ),
        AcceptanceCase(
          id: '$id.acceptance.recovery',
          requirementRef: id,
          title: '重启后可按交易键恢复余额和结果',
          kind: 'recovery',
          steps: const ['提交交易后重启游戏服', '查询余额和原交易结果'],
          assertions: const ['已确认交易保留', 'outbox 保留 PENDING；外部投递未绑定'],
        ),
        AcceptanceCase(
          id: '$id.acceptance.unknown-result',
          requirementRef: id,
          title: '提交结果未知时按原交易键查询',
          kind: 'unknownResult',
          steps: const ['制造提交确认未知', '使用 playerUid、currencyId、transactionId 查询'],
          assertions: const ['返回 APPLIED、REJECTED 或 UNKNOWN', '禁止换新键重放'],
        ),
      ];

  String _unique(Set<String> ids, String base) {
    var value = base;
    for (var suffix = 2; ids.contains(value); suffix++) {
      value = '$base.$suffix';
    }
    return value;
  }
}
