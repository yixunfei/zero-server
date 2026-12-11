import 'package:prototype_domain/prototype_domain.dart';

import 'example_blueprint.dart';

const identityAccessCapabilityId = 'CAP.IDENTITY_ACCESS';
const identityRoomProfileId = 'identity-room-websocket-json-v1';

/// The local prototype default from the options catalog. It is deliberately
/// short enough for an acceptance run while still matching the documented
/// access-token candidate value.
const identitySessionTtl = '15min';

/// Adds the explicitly confirmed local guest/session slice to a blueprint.
class IdentityAccessRequirementUseCase {
  const IdentityAccessRequirementUseCase();

  BlueprintDocument addTo(BlueprintDocument blueprint) {
    final existing = blueprint.requirements.nodes.where(
      (node) =>
          node.attributes['verticalCapabilityRef'] ==
          identityAccessCapabilityId,
    );
    if (existing.isNotEmpty) return blueprint;

    final ownerId = _uniqueObjectId(blueprint, 'role.identity-owner');
    final requirementId = _uniqueRequirementId(blueprint, 'identity.access');
    final acceptance = _acceptanceCases(requirementId);
    final requirement = RequirementNode(
      id: requirementId,
      description:
          '提供本地 guest 身份、进程内 opaque session、有限 TTL 和撤销；房间命令必须由有效 session 派生玩家身份。',
      decision: DecisionState.confirmed,
      ownerRef: ownerId,
      stateRefs: const ['state.identity.session'],
      constraintRefs: const [
        'constraint.identity.source=local-guest',
        'constraint.identity.storage=memory-only',
        'constraint.identity.ttl=$identitySessionTtl',
        'constraint.identity.restart=unavailable',
        'constraint.identity.room-binding=session-derived',
      ],
      acceptanceRefs: acceptance.map((item) => item.id).toList(),
      attributes: const {'verticalCapabilityRef': identityAccessCapabilityId},
    );
    final owner = BlueprintObject(
      id: ownerId,
      kind: 'role',
      name: 'Identity session state owner',
      scope: ScopeKind.role,
      attributes: const {
        'executionScope': 'single-process',
        'stateOwnerFor': identityAccessCapabilityId,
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
          title: 'guest 身份取得有限期 session',
          kind: 'positive',
          steps: const ['发送 session.guestStart', '使用返回 token 查询状态'],
          assertions: const ['返回唯一 opaque token', '状态包含 guest player 和过期时间'],
        ),
        AcceptanceCase(
          id: '$requirementId.acceptance.invalid',
          requirementRef: requirementId,
          title: '未知、过期或撤销 token 被拒绝',
          kind: 'invalid',
          steps: const ['使用未知 token 发送 session.status 或房间命令', '撤销后再次请求'],
          assertions: const [
            '返回 SESSION_UNAVAILABLE/SESSION_REVOKED/SESSION_EXPIRED',
            '不产生业务副作用'
          ],
        ),
        AcceptanceCase(
          id: '$requirementId.acceptance.duplicate',
          requirementRef: requirementId,
          title: '身份命令 commandId 幂等',
          kind: 'duplicate',
          steps: const ['发送一次 session.guestStart', '使用同一 commandId 再次发送'],
          assertions: const ['返回原结果或 replayed', '不创建第二个 session'],
        ),
        AcceptanceCase(
          id: '$requirementId.acceptance.recovery',
          requirementRef: requirementId,
          title: '同一进程重连保持 session 和房间绑定',
          kind: 'recovery',
          steps: const ['建立 guest session 和房间', '断开并重连', '使用原 token 查询房间'],
          assertions: const ['session 仍有效且房间快照保持', '旧连接不能修改新连接绑定'],
        ),
        AcceptanceCase(
          id: '$requirementId.acceptance.unknown-result',
          requirementRef: requirementId,
          title: '身份命令结果未知时按 commandId 查询',
          kind: 'unknownResult',
          steps: const ['提交身份命令但不等待原响应', '发送 session.commandStatus 查询'],
          assertions: const ['返回已记录结果', '不自动重复创建 session'],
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
