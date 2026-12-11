import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  BlueprintDocument document({
    List<BlueprintObject> components = const [],
    List<BlueprintObject> dataDomains = const [],
    List<BlueprintObject> messageContracts = const [],
    List<BlueprintObject> integrations = const [],
  }) =>
      BlueprintDocument(
        project:
            const ProjectSpec(id: 'component-validation', name: 'Component'),
        architecture: ArchitectureBlueprint(
          deployments: const [
            BlueprintObject(
              id: 'deployment.game',
              kind: 'deployment',
              name: '游戏服',
              scope: ScopeKind.deployment,
            ),
          ],
          roles: const [
            BlueprintObject(
              id: 'role.game',
              kind: 'role',
              name: '游戏',
              scope: ScopeKind.role,
              refs: ['deployment.game'],
            ),
            BlueprintObject(
              id: 'role.consumer',
              kind: 'role',
              name: '消费者',
              scope: ScopeKind.role,
            ),
          ],
          links: const [
            BlueprintObject(
              id: 'link.event',
              kind: 'link',
              name: '事件链路',
              scope: ScopeKind.link,
              refs: ['role.game', 'role.consumer'],
            ),
          ],
          components: components,
          dataDomains: dataDomains,
          messageContracts: messageContracts,
          integrations: integrations,
        ),
      );

  Set<String> codes(BlueprintDocument blueprint) =>
      BlueprintValidator().validate(blueprint).map((item) => item.code).toSet();

  test('requires health and a deployment for self-hosted components', () {
    final blueprint = document(
      components: const [
        BlueprintObject(
          id: 'component.postgres',
          kind: 'component',
          name: 'PostgreSQL',
          scope: ScopeKind.component,
          attributes: {'runtime': 'selfHosted'},
        ),
      ],
    );
    expect(codes(blueprint), containsAll(['COMPONENT-04', 'COMPONENT-05']));
  });

  test('persistent data must bind a selected component', () {
    final blueprint = document(
      dataDomains: const [
        BlueprintObject(
          id: 'data.wallet',
          kind: 'dataDomain',
          name: '货币账本',
          scope: ScopeKind.dataDomain,
          attributes: {
            'ownerRef': 'role.game',
            'store': 'PostgreSQL',
            'regionScope': 'global',
            'regions': ['realm.primary'],
            'writeRegion': 'realm.primary',
          },
        ),
      ],
    );
    expect(codes(blueprint), contains('COMPONENT-01'));
  });

  test('durable event messages must bind a broker component', () {
    final blueprint = document(
      messageContracts: const [
        BlueprintObject(
          id: 'message.InventoryChanged',
          kind: 'messageContract',
          name: '背包变更',
          scope: ScopeKind.message,
          scopeRef: 'role.game',
          refs: ['role.game', 'role.consumer', 'link.event'],
          attributes: {
            'ownerRef': 'role.game',
            'producers': ['role.game'],
            'consumers': ['role.consumer'],
            'semantic': 'event',
            'delivery': 'at-least-once',
            'retryOwner': 'consumer',
            'retryOwnerMode': 'consumer',
            'dlq': true,
            'linkRefs': ['link.event'],
            'schemaRef': 'protocol.internal#message.InventoryChanged@1',
          },
        ),
      ],
    );
    expect(codes(blueprint), contains('COMPONENT-02'));
  });

  test('external payment integration must bind a component', () {
    final blueprint = document(
      integrations: const [
        BlueprintObject(
          id: 'integration.payment',
          kind: 'integration',
          name: '支付网关',
          scope: ScopeKind.link,
          attributes: {'ownerRef': 'role.game', 'requiresComponent': true},
        ),
      ],
    );
    expect(codes(blueprint), contains('COMPONENT-03'));
  });
}
