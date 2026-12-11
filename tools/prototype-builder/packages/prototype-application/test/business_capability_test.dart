import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  const starter = ArchitectureStarterUseCase();
  final catalog = builtInCatalog();

  BlueprintDocument apply(QuickStartRequest request) => starter.apply(
        blueprint: const BlueprintDocument(
          project: ProjectSpec(id: 'business', name: 'Business'),
        ),
        catalog: catalog,
        request: request,
      );

  List<Diagnostic> blocking(BlueprintDocument blueprint) =>
      const PrototypeComposer()
          .compose(CompositionInput(blueprint: blueprint, catalog: catalog))
          .diagnostics
          .where((item) => item.blocking)
          .toList();

  const businessCapabilities = [
    'player.profile',
    'economy.inventory',
    'economy.wallet',
    'mail.box',
    'chat.channel',
    'social.graph',
    'quest.progress',
    'commerce.checkout',
  ];

  test('common business capabilities derive roles, data and messages once', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includePersistence: true,
        capabilities: businessCapabilities,
      ),
    );

    final roleIds =
        blueprint.architecture.roles.map((role) => role.id).toList();
    expect(roleIds.where((id) => id == 'role.player'), hasLength(1));
    expect(roleIds.where((id) => id == 'role.economy'), hasLength(1));
    expect(
        roleIds,
        containsAll([
          'role.lobby',
          'role.mail',
          'role.chat',
          'role.social',
          'role.commerce',
        ]));

    final dataIds =
        blueprint.architecture.dataDomains.map((data) => data.id).toSet();
    expect(
        dataIds,
        containsAll([
          'data.playerProfile',
          'data.inventory',
          'data.wallet',
          'data.mail',
          'data.chat',
          'data.socialGraph',
          'data.progress',
          'data.order',
        ]));

    final messageIds = blueprint.architecture.messageContracts
        .map((message) => message.id)
        .toSet();
    expect(
        messageIds,
        containsAll([
          'message.PlayerProfileLoad',
          'message.PlayerProfileSave',
          'message.InventoryChanged',
          'message.WalletChanged',
          'message.MailSend',
          'message.ChatSend',
          'message.FriendRequest',
          'message.QuestAccept',
          'message.CheckoutStart',
          'message.PaymentCallback',
        ]));

    expect(
      blueprint.architecture.integrations.any(
        (integration) => integration.id == 'integration.payment',
      ),
      isTrue,
    );
    expect(
      blueprint.architecture.components.any(
        (component) => component.id == 'component.paymentGateway',
      ),
      isTrue,
    );
    expect(
      blueprint.requirements.nodes.map((node) => node.id),
      containsAll([for (final id in businessCapabilities) 'capability.$id']),
    );
    expect(blocking(blueprint), isEmpty);
  });

  test('business capabilities merge into an existing archetype role', () {
    final blueprint = apply(
      const QuickStartRequest(
        archetype: GameArchetype.persistentWorld,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includePersistence: true,
        capabilities: ['player.profile', 'social.graph'],
      ),
    );

    final player = blueprint.architecture.roles.singleWhere(
      (role) => role.id == 'role.player',
    );
    expect(
      (player.attributes['capabilities'] as List).cast<String>(),
      contains('player.profile'),
    );
    final social = blueprint.architecture.roles.singleWhere(
      (role) => role.id == 'role.social',
    );
    expect(
      (social.attributes['capabilities'] as List).cast<String>(),
      contains('social.graph'),
    );
  });
}
