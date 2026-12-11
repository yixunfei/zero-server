import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

/// 装配图追踪测试：角色必须有放置，消息必须能落到装配边或被显式报告为缺口。
///
/// 这些断言只覆盖设计级追踪；端口映射不产生运行时，也不代表链路已实现。
void main() {
  const composer = PrototypeComposer();
  final catalog = builtInCatalog();

  BlueprintDocument blueprint({
    required List<BlueprintObject> roles,
    required List<BlueprintObject> deployments,
    List<BlueprintObject> links = const [],
    List<BlueprintObject> messages = const [],
  }) =>
      BlueprintDocument(
        project: const ProjectSpec(id: 'trace', name: 'Trace'),
        requirements: const RequirementGraph(
          nodes: [
            RequirementNode(
              id: 'login',
              description: '登录',
              ownerRef: 'role.login',
            ),
            RequirementNode(
              id: 'session',
              description: '会话校验',
              ownerRef: 'role.session',
            ),
          ],
        ),
        architecture: ArchitectureBlueprint(
          roles: roles,
          deployments: deployments,
          links: links,
          messageContracts: messages,
        ),
      );

  const loginRole = BlueprintObject(
    id: 'role.login',
    kind: 'role',
    name: 'Login',
    scope: ScopeKind.role,
    attributes: {'deploymentRef': 'deploy.local'},
  );
  const sessionRole = BlueprintObject(
    id: 'role.session',
    kind: 'role',
    name: 'Session',
    scope: ScopeKind.role,
    attributes: {'deploymentRef': 'deploy.local'},
  );
  const localDeployment = BlueprintObject(
    id: 'deploy.local',
    kind: 'deployment',
    name: 'Local',
    scope: ScopeKind.deployment,
    attributes: {
      'roleRefs': ['role.login', 'role.session'],
    },
  );

  BlueprintObject message(List<String> linkRefs) => BlueprintObject(
        id: 'message.SessionValidate',
        kind: 'messageContract',
        name: 'SessionValidate',
        scope: ScopeKind.message,
        scopeRef: 'role.login',
        refs: ['role.login', 'role.login', 'role.session', ...linkRefs],
        attributes: {
          'ownerRef': 'role.login',
          'producers': ['role.login'],
          'consumers': ['role.session'],
          'semantic': 'query',
          'delivery': 'at-least-once',
          'retryOwner': 'role.login',
          'schemaRef': 'protocol.internal@1',
          'linkRefs': linkRefs,
        },
      );

  CompositionPlan compose(BlueprintDocument input) =>
      composer.compose(CompositionInput(blueprint: input, catalog: catalog));

  test('message bound to a wired link lands on its assembly edge', () {
    final plan = compose(
      blueprint(
        roles: const [loginRole, sessionRole],
        deployments: const [localDeployment],
        links: const [
          BlueprintObject(
            id: 'link.session',
            kind: 'link',
            name: 'Login to Session',
            scope: ScopeKind.link,
            scopeRef: 'realm.primary',
            refs: ['role.login', 'role.session'],
            attributes: {
              'sourceRef': 'role.login',
              'targetRef': 'role.session',
              'ownerRef': 'role.login',
              'sourcePortRef': 'port.login',
              'targetPortRef': 'port.session',
            },
          ),
        ],
        messages: [
          message(const ['link.session'])
        ],
      ),
    );

    final edge = plan.assembly.links.single;
    expect(edge.architectureLinkRef, 'link.session');
    expect(edge.sourcePortRef, 'port.login');
    expect(edge.targetPortRef, 'port.session');
    expect(edge.messageRefs, ['message.SessionValidate']);
    expect(
      plan.diagnostics.where((item) => item.code == 'MESSAGE-07'),
      isEmpty,
    );
  });

  test('message whose link has no port pair is reported as a gap', () {
    final plan = compose(
      blueprint(
        roles: const [loginRole, sessionRole],
        deployments: const [localDeployment],
        links: const [
          BlueprintObject(
            id: 'link.session',
            kind: 'link',
            name: 'Login to Session',
            scope: ScopeKind.link,
            scopeRef: 'realm.primary',
            refs: ['role.login', 'role.session'],
            attributes: {
              'sourceRef': 'role.login',
              'targetRef': 'role.session',
              'ownerRef': 'role.login',
            },
          ),
        ],
        messages: [
          message(const ['link.session'])
        ],
      ),
    );

    // 链路没有成对端口，装配图不会凭空补边。
    expect(plan.assembly.links, isEmpty);
    final reported = plan.diagnostics
        .where((item) => item.code == 'MESSAGE-07')
        .toList(growable: false);
    expect(reported, hasLength(1));
    expect(reported.single.path,
        'architecture.messageContracts.message.SessionValidate');
    expect(reported.single.severity, DiagnosticSeverity.gap);
    expect(reported.single.blocking, isFalse);
    expect(reported.single.relatedIds, contains('link.session'));
  });

  test('generated messages get real edges where contracts exist', () {
    const starter = ArchitectureStarterUseCase();
    final generated = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'trace', name: 'Trace'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['global.userActor'],
        actorShardCount: 4,
      ),
    );
    final plan = compose(generated);

    expect(plan.assembly.ports, isNotEmpty);
    expect(plan.assembly.links, isNotEmpty);

    // Actor 事件两端都有契约端口，装配图里是一条真实的有向边。
    final event = plan.assembly.links.singleWhere(
      (item) => item.messageRefs.contains('message.UserEvent'),
    );
    expect(event.sourcePortRef, 'port.capability.global.userActor');
    expect(event.targetPortRef, 'port.core.gameplay');

    // 入口角色没有能力契约端口：入口命令不能被凭空装配。
    final gaps = plan.diagnostics
        .where((item) => item.code == 'MESSAGE-07')
        .toList(growable: false);
    expect(gaps, isNotEmpty);
    expect(
      gaps.map((item) => item.relatedIds.first),
      contains('message.UserCommand'),
    );
    expect(
      gaps.first.explanation,
      contains('role.gateway'),
      reason: '缺口必须指出是哪个端点没有契约端口',
    );
    expect(gaps.every((item) => !item.blocking), isTrue);
    expect(plan.blocking, isFalse);
  });

  test('entry ingress edges are reported as external boundaries', () {
    const starter = ArchitectureStarterUseCase();
    final generated = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'ingress', name: 'Ingress'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['global.userActor'],
        actorShardCount: 4,
      ),
    );

    // 入口角色没有能力契约端口：链路被标记为对外接入边界，而不是伪造入口契约。
    final ingressLinks = generated.architecture.links
        .where((link) => link.attributes['externalIngress'] == true)
        .toList(growable: false);
    expect(ingressLinks, isNotEmpty);
    expect(
      ingressLinks.map((link) => link.attributes['externalIngressRef']).toSet(),
      {'role.gateway'},
    );
    for (final link in ingressLinks) {
      expect(
        link.attributes.containsKey('sourcePortRef'),
        isFalse,
        reason: '入口边界没有契约端口，不能同时声明端口',
      );
      expect(link.attributes.containsKey('targetPortRef'), isFalse);
    }

    final plan = compose(generated);
    final ingressGaps = plan.diagnostics
        .where(
          (item) =>
              item.code == 'MESSAGE-07' && item.explanation.contains('对外接入边界'),
        )
        .toList(growable: false);
    expect(ingressGaps, isNotEmpty);
    expect(
      ingressGaps.every(
        (item) =>
            item.explanation.contains('role.gateway') &&
            !item.explanation.contains('尚未声明业务契约端口'),
      ),
      isTrue,
      reason: '入口边界不能被报告成“忘记建模端口”',
    );
    // 入口消息仍然不进入装配图，也不阻断设计。
    expect(plan.blocking, isFalse);
    expect(
      plan.assembly.links.map((item) => item.sourcePortRef),
      isNot(contains('port.core.ingress')),
    );
  });

  test('link messageRefs must agree with the message linkRefs', () {
    BlueprintObject link(
      String id, {
      List<String> messageRefs = const [],
      String target = 'role.session',
    }) =>
        BlueprintObject(
          id: id,
          kind: 'link',
          name: id,
          scope: ScopeKind.link,
          scopeRef: 'realm.primary',
          refs: ['role.login', target],
          attributes: {
            'sourceRef': 'role.login',
            'targetRef': target,
            'ownerRef': 'role.login',
            if (messageRefs.isNotEmpty) 'messageRefs': messageRefs,
          },
        );

    List<Diagnostic> reported(BlueprintDocument input) =>
        const BlueprintValidator()
            .validate(input)
            .where((item) => item.code == 'MESSAGE-08')
            .toList(growable: false);

    expect(
      reported(
        blueprint(
          roles: const [loginRole, sessionRole],
          deployments: const [localDeployment],
          links: [
            link('link.session', messageRefs: const ['message.SessionValidate'])
          ],
          messages: [
            message(const ['link.session'])
          ],
        ),
      ),
      isEmpty,
    );

    final dangling = reported(
      blueprint(
        roles: const [loginRole, sessionRole],
        deployments: const [localDeployment],
        links: [
          link('link.session', messageRefs: const ['message.Ghost'])
        ],
        messages: [
          message(const ['link.session'])
        ],
      ),
    );
    expect(dangling, hasLength(1));
    expect(dangling.single.path, 'architecture.links.link.session.messageRefs');
    expect(dangling.single.blocking, isTrue);

    final notLinkedBack = reported(
      blueprint(
        roles: const [loginRole, sessionRole],
        deployments: const [localDeployment],
        links: [
          link('link.session', messageRefs: const ['message.SessionValidate']),
          link('link.other'),
        ],
        messages: [
          message(const ['link.other'])
        ],
      ),
    );
    expect(notLinkedBack, hasLength(1));
    expect(notLinkedBack.single.explanation, contains('没有指向'));
  });

  test('one message family keeps one owner when two capabilities declare it',
      () {
    const starter = ArchitectureStarterUseCase();
    final generated = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'trace', name: 'Trace'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includeIdentity: true,
        includePersistence: true,
        includeOperations: true,
        capabilities: ['admin.accountOps', 'audit.write'],
      ),
    );

    // admin.accountOps 与 audit.write 都声明 AuditEvent；族归数据 owner（role.audit）。
    final families = generated.architecture.messageContracts
        .where((item) => item.id == 'message.AuditEvent')
        .toList(growable: false);
    expect(families, hasLength(1));
    expect(families.single.attributes['ownerRef'], 'role.audit');
    expect(
      families.single.attributes['producers'],
      contains('role.admin'),
      reason: '管理面只是生产者，不拥有审计消息族',
    );
    final linkRefs = (families.single.attributes['linkRefs'] as List)
        .map((item) => item.toString())
        .toList(growable: false);
    expect(
      linkRefs,
      hasLength(2),
      reason: '两个生产者各有一条到审计的有向链路',
    );

    final plan = compose(generated);
    // 链路声明与消息绑定一致，不再出现两个互相矛盾的来源。
    expect(
      plan.diagnostics.where((item) => item.code == 'MESSAGE-08'),
      isEmpty,
    );
    // 消息按真实端点落到链路：业务主角色与管理面分别到审计，
    // 而不是都挂在“入口 → 审计”这一条链路上。
    final auditLinks = [
      for (final id in linkRefs)
        generated.architecture.links.singleWhere((item) => item.id == id),
    ];
    expect(
      auditLinks.map((item) => item.attributes['sourceRef']).toSet(),
      {'role.admin', 'role.world'},
    );
    for (final auditLink in auditLinks) {
      expect(auditLink.attributes['targetRef'], 'role.audit');
      expect(
        auditLink.attributes['messageRefs'],
        contains('message.AuditEvent'),
      );
    }
  });

  test('role without any placement coverage is reported as a gap', () {
    const orphanRole = BlueprintObject(
      id: 'role.orphan',
      kind: 'role',
      name: 'Orphan',
      scope: ScopeKind.role,
    );
    final diagnostics = const BlueprintValidator().validate(
      blueprint(
        roles: const [orphanRole],
        deployments: const [
          BlueprintObject(
            id: 'deploy.local',
            kind: 'deployment',
            name: 'Local',
            scope: ScopeKind.deployment,
          ),
        ],
      ),
    );

    final reported = diagnostics
        .where((item) => item.code == 'PLACEMENT-06')
        .toList(growable: false);
    expect(reported, hasLength(1));
    expect(reported.single.path, 'architecture.roles.role.orphan');
    expect(reported.single.severity, DiagnosticSeverity.gap);
    expect(reported.single.blocking, isFalse);
  });

  test('legacy deploymentRef and deployment roleRefs both count as coverage',
      () {
    final byLegacyRef = const BlueprintValidator().validate(
      blueprint(
        roles: const [loginRole],
        deployments: const [
          BlueprintObject(
            id: 'deploy.local',
            kind: 'deployment',
            name: 'Local',
            scope: ScopeKind.deployment,
          ),
        ],
      ),
    );
    expect(
      byLegacyRef.where((item) => item.code == 'PLACEMENT-06'),
      isEmpty,
      reason: '兼容字段 deploymentRef 已表达放置',
    );

    final byDeploymentRefs = const BlueprintValidator().validate(
      blueprint(
        roles: const [
          BlueprintObject(
            id: 'role.session',
            kind: 'role',
            name: 'Session',
            scope: ScopeKind.role,
          ),
        ],
        deployments: const [localDeployment],
      ),
    );
    expect(
      byDeploymentRefs.where((item) => item.code == 'PLACEMENT-06'),
      isEmpty,
      reason: '部署的 roleRefs 已表达放置',
    );
  });
}
