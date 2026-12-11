import 'package:prototype_domain/prototype_domain.dart';

import 'example_blueprint.dart';

const roomLifecycleCapabilityId = 'CAP.ROOM_LIFECYCLE';
const roomLifecycleProfileId = 'room-lifecycle-websocket-json-v1';

/// Adds an explicit, reviewable first-batch room lifecycle example to a blueprint.
class RoomLifecycleRequirementUseCase {
  const RoomLifecycleRequirementUseCase();

  BlueprintDocument addTo(BlueprintDocument blueprint) {
    final existing = blueprint.requirements.nodes.where(
      (node) =>
          node.attributes['verticalCapabilityRef'] == roomLifecycleCapabilityId,
    );
    if (existing.isNotEmpty) return blueprint;

    final ownerId = _uniqueObjectId(blueprint, 'role.room-owner');
    final requirementId = _uniqueRequirementId(blueprint, 'room.lifecycle');
    final acceptance = _acceptanceCases(requirementId);
    final acceptanceIds = acceptance.map((item) => item.id).toList();
    final requirement = RequirementNode(
      id: requirementId,
      description: '提供双玩家内存房间完整生命周期；只承诺当前进程内幂等与重连快照，进程重启后不可恢复。',
      decision: DecisionState.confirmed,
      ownerRef: ownerId,
      stateRefs: const ['state.room.lifecycle'],
      constraintRefs: const [
        'constraint.room.lifecycle.players=2',
        'constraint.room.lifecycle.storage=memory-only',
        'constraint.room.lifecycle.idempotency=process-local',
        'constraint.room.lifecycle.restart=unavailable',
      ],
      acceptanceRefs: acceptanceIds,
      attributes: const {'verticalCapabilityRef': roomLifecycleCapabilityId},
    );
    final owner = BlueprintObject(
      id: ownerId,
      kind: 'role',
      name: 'Room lifecycle state owner',
      scope: ScopeKind.role,
      attributes: const {
        'executionScope': 'single-process',
        'stateOwnerFor': roomLifecycleCapabilityId,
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

  List<AcceptanceCase> _acceptanceCases(String requirementId) => [
        AcceptanceCase(
          id: '$requirementId.acceptance.positive',
          requirementRef: requirementId,
          title: '双玩家房间合法创建、加入、准备、开始和结束',
          kind: 'positive',
          steps: const ['创建房间', '第二名玩家加入', '双方准备', '开始并结束房间'],
          assertions: const ['状态按合法顺序变化', '响应包含当前房间快照'],
        ),
        AcceptanceCase(
          id: '$requirementId.acceptance.invalid',
          requirementRef: requirementId,
          title: '等待阶段拒绝开始房间',
          kind: 'invalid',
          steps: const ['创建房间后立即发送 room.start'],
          assertions: const ['返回 INVALID_STATE', '房间仍处于 WAITING'],
        ),
        AcceptanceCase(
          id: '$requirementId.acceptance.duplicate',
          requirementRef: requirementId,
          title: '相同 commandId 不重复应用状态变更',
          kind: 'duplicate',
          steps: const ['发送一次 room.start', '使用同一 commandId 再次发送'],
          assertions: const ['返回原命令结果', '不再次改变房间状态'],
        ),
        AcceptanceCase(
          id: '$requirementId.acceptance.recovery',
          requirementRef: requirementId,
          title: '同一进程断线重连返回内存快照',
          kind: 'recovery',
          steps: const ['保存房间 ID', '断开客户端并在服务仍运行时重连', '查询 room.snapshot'],
          assertions: const ['房间状态和玩家列表与断线前一致'],
        ),
        AcceptanceCase(
          id: '$requirementId.acceptance.unknown-result',
          requirementRef: requirementId,
          title: '响应未知时按 commandId 查询结果',
          kind: 'unknownResult',
          steps: const ['提交命令但不等待原响应', '发送 room.commandStatus 查询'],
          assertions: const ['返回已记录的原命令结果', '不自动重试命令'],
        ),
      ];

  String _uniqueObjectId(BlueprintDocument blueprint, String base) {
    final ids =
        blueprint.architecture.allObjects.map((object) => object.id).toSet();
    var value = base;
    var suffix = 2;
    while (ids.contains(value)) {
      value = '$base.$suffix';
      suffix++;
    }
    return value;
  }

  String _uniqueRequirementId(BlueprintDocument blueprint, String base) {
    final ids = blueprint.requirements.nodes.map((node) => node.id).toSet();
    var value = base;
    var suffix = 2;
    while (ids.contains(value)) {
      value = '$base.$suffix';
      suffix++;
    }
    return value;
  }
}
