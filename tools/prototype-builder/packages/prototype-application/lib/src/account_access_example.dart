import 'package:prototype_domain/prototype_domain.dart';

import 'example_blueprint.dart';
import 'identity_access_example.dart';
import 'project_generation.dart';

/// 两个独立进程、PostgreSQL 账号和 Redis 权威 token 的运行配方。
const accountRoomProfileId = 'account-postgresql-redis-room-v1';

/// 判断需求是否明确选择了跨进程账号方案；不能仅凭某个技术选项推测业务语义。
bool usesAccountAccess(BlueprintDocument blueprint) =>
    blueprint.requirements.nodes.any((node) =>
        node.attributes['verticalCapabilityRef'] ==
            identityAccessCapabilityId &&
        node.attributes['runtimeProfile'] == accountRoomProfileId);

/// 添加已确认的账号场景；保留其他设计，不自动替换已有身份需求。
class AccountAccessRequirementUseCase {
  const AccountAccessRequirementUseCase();

  BlueprintDocument addTo(BlueprintDocument blueprint) {
    if (usesAccountAccess(blueprint)) return blueprint;
    if (blueprint.requirements.nodes.any((node) =>
        node.attributes['verticalCapabilityRef'] ==
        identityAccessCapabilityId)) {
      throw const ProjectGenerationException('已有身份需求。请先审查并移除原身份需求，再添加账号登录方案。');
    }
    final ids = {
      ...blueprint.architecture.allObjects.map((object) => object.id),
      ...blueprint.requirements.nodes.map((node) => node.id),
    };
    String unique(String base) {
      var id = base;
      for (var index = 2; ids.contains(id); index++) {
        id = '$base.$index';
      }
      return id;
    }

    final id = unique('identity.account');
    final owner = unique('role.login-owner');
    final cases = <AcceptanceCase>[
      for (final item in const [
        ('positive', '注册账号并登录，游戏服校验 Redis token 后创建房间'),
        ('invalid', '错误密码、伪造身份、过期或撤销 token 与 Redis 故障均拒绝'),
        ('duplicate', '同名注册不能替换账号；重复房间命令不重复变更状态'),
        ('recovery', '登录服和游戏服分别重启后可用原账号登录；房间状态仍为内存'),
        ('unknownResult', '注册结果未知可重新登录确认；登录结果未知重新认证取得独立 token'),
      ])
        AcceptanceCase(
            id: '$id.acceptance.${item.$1}',
            requirementRef: id,
            title: item.$2,
            kind: item.$1,
            steps: [item.$2],
            assertions: [item.$2]),
    ];
    return appendCapabilityExample(
        blueprint,
        RequirementNode(
            id: id,
            description:
                '独立登录服通过账号密码认证，PostgreSQL 保存账号并向 Redis 写 token；游戏服逐请求读取 Redis 校验身份。',
            decision: DecisionState.confirmed,
            ownerRef: owner,
            stateRefs: const [
              'state.identity.account',
              'state.identity.redis-session'
            ],
            constraintRefs: const [
              'constraint.identity.source=password',
              'constraint.identity.storage=postgresql',
              'constraint.identity.session=redis',
              'constraint.identity.restart=account-recoverable',
              'constraint.identity.room-binding=session-derived',
            ],
            acceptanceRefs: cases.map((item) => item.id).toList(),
            attributes: const {
              'verticalCapabilityRef': identityAccessCapabilityId,
              'runtimeProfile': accountRoomProfileId
            }),
        BlueprintObject(
            id: owner,
            kind: 'role',
            name: '账号登录与 token 签发',
            scope: ScopeKind.role,
            attributes: const {
              'executionScope': 'login-process',
              'stateOwnerFor': identityAccessCapabilityId
            },
            status: const ObjectStatus(
                decision: DecisionState.confirmed,
                tool: ToolCapabilityState.editable,
                implementation: ImplementationState.absent,
                verification: VerificationState.generatable)),
        cases);
  }
}
