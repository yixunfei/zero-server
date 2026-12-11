import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  const producer = BlueprintObject(
    id: 'role.producer',
    kind: 'role',
    name: '生产者',
    scope: ScopeKind.role,
  );
  const consumer = BlueprintObject(
    id: 'role.consumer',
    kind: 'role',
    name: '消费者',
    scope: ScopeKind.role,
  );
  const unrelated = BlueprintObject(
    id: 'role.unrelated',
    kind: 'role',
    name: '无关角色',
    scope: ScopeKind.role,
  );

  BlueprintObject link(
    String id,
    String source,
    String target, {
    String? sourceDeployment,
    String? targetDeployment,
    String? sourcePlacement,
    String? targetPlacement,
  }) =>
      BlueprintObject(
        id: id,
        kind: 'link',
        name: id,
        scope: ScopeKind.link,
        attributes: {
          'sourceRef': source,
          'targetRef': target,
          if (sourceDeployment != null) 'sourceDeploymentRef': sourceDeployment,
          if (targetDeployment != null) 'targetDeploymentRef': targetDeployment,
          if (sourcePlacement != null) 'sourcePlacementRef': sourcePlacement,
          if (targetPlacement != null) 'targetPlacementRef': targetPlacement,
          'kind': 'server',
          'transport': 'gRPC',
        },
      );

  BlueprintObject message({
    required List<String> linkRefs,
    List<Map<String, String>>? linkRoutes,
    String semantic = 'command',
    String delivery = 'at-least-once',
    int? deadlineMs = 1000,
    String? orderingKey = 'commandId',
    String? idempotencyKey = 'commandId',
    bool unknownResult = true,
  }) =>
      BlueprintObject(
        id: 'message.Command',
        kind: 'messageContract',
        name: '命令',
        scope: ScopeKind.message,
        scopeRef: producer.id,
        refs: [producer.id, consumer.id, ...linkRefs],
        attributes: {
          'ownerRef': producer.id,
          'producers': [producer.id],
          'consumers': [consumer.id],
          'semantic': semantic,
          'delivery': delivery,
          if (deadlineMs != null) 'deadlineMs': deadlineMs,
          'retryOwner': 'producer',
          'retryOwnerMode': 'producer',
          if (orderingKey != null) 'orderingKey': orderingKey,
          if (idempotencyKey != null) 'idempotencyKey': idempotencyKey,
          'unknownResult': unknownResult,
          'schemaRef': 'protocol.internal#message.Command@1',
          'linkRefs': linkRefs,
          if (linkRoutes != null) 'linkRoutes': linkRoutes,
        },
      );

  BlueprintDocument document({
    required List<BlueprintObject> links,
    required BlueprintObject messageContract,
    List<BlueprintObject> placements = const [],
    List<BlueprintObject> deployments = const [],
  }) =>
      BlueprintDocument(
        project: const ProjectSpec(id: 'message', name: 'Message'),
        architecture: ArchitectureBlueprint(
          roles: const [producer, consumer, unrelated],
          deployments: deployments,
          links: links,
          placements: placements,
          messageContracts: [messageContract],
        ),
      );

  List<Diagnostic> routeDiagnostics(BlueprintDocument blueprint) => [
        for (final diagnostic in const BlueprintValidator().validate(blueprint))
          if (diagnostic.code == 'MESSAGE-09') diagnostic,
      ];

  BlueprintObject placement(String id, String role, String deployment) =>
      BlueprintObject(
        id: id,
        kind: 'rolePlacement',
        name: id,
        scope: ScopeKind.placement,
        attributes: {
          'roleRef': role,
          'deploymentRef': deployment,
          'scopeRef': 'realm.primary',
          'active': true,
          'stateOwnerMode': 'stateless',
        },
      );

  BlueprintObject deployment(String id) => BlueprintObject(
        id: id,
        kind: 'deployment',
        name: id,
        scope: ScopeKind.deployment,
      );

  test('accepts a route whose link direction matches the endpoint pair', () {
    final blueprint = document(
      links: [link('link.pc', producer.id, consumer.id)],
      messageContract: message(
        linkRefs: ['link.pc'],
        linkRoutes: [
          {
            'from': producer.id,
            'to': consumer.id,
            'linkRef': 'link.pc',
          },
        ],
      ),
    );
    expect(routeDiagnostics(blueprint), isEmpty);
  });

  test('rejects a link whose direction does not match the route', () {
    final blueprint = document(
      links: [link('link.cp', consumer.id, producer.id)],
      messageContract: message(
        linkRefs: ['link.cp'],
        linkRoutes: [
          {
            'from': producer.id,
            'to': consumer.id,
            'linkRef': 'link.cp',
          },
        ],
      ),
    );
    final diagnostics = routeDiagnostics(blueprint);
    expect(diagnostics, hasLength(1));
    expect(diagnostics.single.blocking, isTrue);
    expect(diagnostics.single.explanation, contains('方向'));
  });

  test('rejects an unrelated link when no explicit routes are declared', () {
    final blueprint = document(
      links: [link('link.unrelated', unrelated.id, consumer.id)],
      messageContract: message(linkRefs: ['link.unrelated']),
    );
    final diagnostics = routeDiagnostics(blueprint);
    expect(diagnostics, hasLength(1));
    expect(diagnostics.single.explanation, contains('不是消息的生产者/消费者端点'));
  });

  test('rejects a route set that misses a producer-consumer pair', () {
    final blueprint = document(
      links: [link('link.pc', producer.id, consumer.id)],
      messageContract: message(
        linkRefs: ['link.pc'],
        linkRoutes: const [
          {
            'from': 'role.other',
            'to': 'role.consumer',
            'linkRef': 'link.pc',
          },
        ],
      ),
    );
    final diagnostics = routeDiagnostics(blueprint);
    expect(diagnostics, isNotEmpty);
    expect(
      diagnostics.single.explanation,
      contains('不是声明的生产者/消费者端点'),
    );
  });

  test('accepts a route tied to matching role placements and deployments', () {
    const sourcePlacement = 'placement.producer.social';
    const targetPlacement = 'placement.consumer.social';
    final blueprint = document(
      links: [
        link(
          'link.pc',
          producer.id,
          consumer.id,
          sourceDeployment: 'deployment.social',
          targetDeployment: 'deployment.social',
          sourcePlacement: sourcePlacement,
          targetPlacement: targetPlacement,
        ),
      ],
      placements: [
        placement(sourcePlacement, producer.id, 'deployment.social'),
        placement(targetPlacement, consumer.id, 'deployment.social'),
      ],
      deployments: [deployment('deployment.social')],
      messageContract: message(
        linkRefs: ['link.pc'],
        linkRoutes: [
          {
            'from': producer.id,
            'to': consumer.id,
            'linkRef': 'link.pc',
            'fromPlacementRef': sourcePlacement,
            'toPlacementRef': targetPlacement,
          },
        ],
      ),
    );

    expect(routeDiagnostics(blueprint), isEmpty);
  });

  test(
      'rejects route placement refs that do not match roles or link deployments',
      () {
    const sourcePlacement = 'placement.producer.game';
    const targetPlacement = 'placement.consumer.social';
    final blueprint = document(
      links: [
        link(
          'link.pc',
          producer.id,
          consumer.id,
          sourceDeployment: 'deployment.social',
          targetDeployment: 'deployment.game',
          sourcePlacement: targetPlacement,
          targetPlacement: targetPlacement,
        ),
      ],
      placements: [
        placement(sourcePlacement, producer.id, 'deployment.game'),
        placement(targetPlacement, consumer.id, 'deployment.social'),
      ],
      deployments: [
        deployment('deployment.game'),
        deployment('deployment.social'),
      ],
      messageContract: message(
        linkRefs: ['link.pc'],
        linkRoutes: [
          {
            'from': producer.id,
            'to': consumer.id,
            'linkRef': 'link.pc',
            'fromPlacementRef': sourcePlacement,
            'toPlacementRef': targetPlacement,
          },
        ],
      ),
    );

    final diagnostics = routeDiagnostics(blueprint);
    expect(diagnostics, hasLength(1));
    expect(diagnostics.single.blocking, isTrue);
    expect(diagnostics.single.explanation, contains('放置'));
    expect(diagnostics.single.explanation, contains('部署'));
  });

  test('command without ordering, idempotency or unknown result is a gap', () {
    final blueprint = document(
      links: [link('link.pc', producer.id, consumer.id)],
      messageContract: message(
        linkRefs: ['link.pc'],
        deadlineMs: null,
        orderingKey: null,
        idempotencyKey: null,
        unknownResult: false,
      ),
    );
    final gaps = [
      for (final diagnostic in const BlueprintValidator().validate(blueprint))
        if (diagnostic.code == 'MESSAGE-11') diagnostic,
    ];
    expect(gaps, hasLength(4));
    expect(gaps.every((item) => !item.blocking), isTrue);
  });

  test('at-least-once event without an idempotency key is a gap', () {
    final blueprint = document(
      links: [link('link.pc', producer.id, consumer.id)],
      messageContract: message(
        linkRefs: ['link.pc'],
        semantic: 'event',
        idempotencyKey: null,
      ),
    );
    final gaps = [
      for (final diagnostic in const BlueprintValidator().validate(blueprint))
        if (diagnostic.code == 'MESSAGE-12') diagnostic,
    ];
    expect(gaps, hasLength(1));
    expect(gaps.single.blocking, isFalse);
    expect(gaps.single.explanation, contains('重复投递'));
  });
}
