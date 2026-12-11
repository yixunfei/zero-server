import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/blueprint_editing.dart';
import 'package:prototype_builder_app/message_contract_draft.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

BlueprintDocument _starter() => const ArchitectureStarterUseCase().apply(
  blueprint: const BlueprintDocument(
    project: ProjectSpec(id: 'manual-message', name: '手写消息'),
  ),
  catalog: builtInCatalog(),
  request: const QuickStartRequest(
    archetype: GameArchetype.turnBasedRoom,
    scale: ArchitectureScale.singleRegion,
    topology: ServerTopology.controlPlane,
    includePersistence: true,
    capabilities: [],
  ),
);

MessageContractDraft _draft(
  BlueprintDocument blueprint, {
  String family = 'chat_hint',
  String? ownerRef,
  List<String>? producers,
  List<String>? consumers,
  List<String>? linkRefs,
  String semantic = 'event',
  String delivery = 'at-least-once',
  int? deadlineMs = 1500,
  String? retryOwner = 'producer',
  String schemaRef = 'protocol.internal@1',
  String? orderingKey,
  bool dlq = true,
}) {
  final roles = blueprint.architecture.roles;
  final links = blueprint.architecture.links;
  return MessageContractDraft(
    family: family,
    name: '自定义通知',
    ownerRef: ownerRef ?? roles.first.id,
    producers: producers ?? [roles.first.id],
    consumers: consumers ?? [roles.last.id],
    linkRefs: linkRefs ?? [links.first.id],
    semantic: semantic,
    delivery: delivery,
    deadlineMs: deadlineMs,
    retryOwner: retryOwner,
    schemaRef: schemaRef,
    orderingKey: orderingKey,
    dlq: dlq,
  );
}

void main() {
  test('builds a contract that the validator accepts without blocking', () {
    final starter = _starter();
    final result = MessageContractDraftBuilder.build(
      draft: _draft(starter),
      architecture: starter.architecture,
    );

    expect(result.isSuccess, isTrue, reason: result.issues.join('；'));
    final contract = result.creation!.contract;
    expect(contract.id, 'message.chat_hint');
    expect(contract.kind, 'messageContract');
    expect(contract.scope, ScopeKind.message);
    expect(contract.scopeRef, starter.architecture.roles.first.id);
    expect(contract.attributes['manual'], isTrue);
    expect(contract.attributes['unknownResult'], isFalse);
    expect(contract.attributes['dlq'], isTrue);
    expect(contract.attributes['linkRefs'], [_draft(starter).linkRefs.first]);
    expect(contract.refs, contains(starter.architecture.roles.first.id));

    final architecture = BlueprintEditing.replaceMany(starter.architecture, {
      ArchitectureCollection.messageContracts: [
        ...starter.architecture.messageContracts,
        contract,
      ],
      ArchitectureCollection.links: result.creation!.links,
    });
    final diagnostics = const BlueprintValidator()
        .validate(BlueprintEditing.copy(starter, architecture: architecture))
        .where((diagnostic) => diagnostic.relatedIds.contains(contract.id))
        .where((diagnostic) => diagnostic.blocking)
        .toList();
    expect(diagnostics, isEmpty);
  });

  test('bindings keep the link reverse index in sync in both directions', () {
    final starter = _starter();
    final built = MessageContractDraftBuilder.build(
      draft: _draft(starter),
      architecture: starter.architecture,
    );
    final contract = built.creation!.contract;
    final boundLink = starter.architecture.links.first.id;
    expect(
      built.creation!.links
          .firstWhere((link) => link.id == boundLink)
          .attributes['messageRefs'],
      contains(contract.id),
    );

    final starterWithContract = BlueprintEditing.replaceMany(
      starter.architecture,
      {
        ArchitectureCollection.messageContracts: [
          ...starter.architecture.messageContracts,
          contract,
        ],
        ArchitectureCollection.links: built.creation!.links,
      },
    );
    final rebindLink = starter.architecture.links.last.id;
    final rebound = MessageContractDraftBuilder.build(
      draft: _draft(starter, family: 'chat_hint', linkRefs: [rebindLink]),
      architecture: starterWithContract,
      replacingId: contract.id,
    );

    expect(rebound.isSuccess, isTrue, reason: rebound.issues.join('；'));
    final links = rebound.creation!.links;
    expect(
      links
          .firstWhere((link) => link.id == boundLink)
          .attributes['messageRefs'],
      isNot(contains(contract.id)),
    );
    expect(
      links
          .firstWhere((link) => link.id == rebindLink)
          .attributes['messageRefs'],
      contains(contract.id),
    );

    final rebindLinkObject = links.firstWhere((link) => link.id == rebindLink);
    final beforeRemoval = [
      ...(rebindLinkObject.attributes['messageRefs'] as List)
          .whereType<String>(),
    ];
    final cleaned = MessageContractDraftBuilder.removeFromLinks([
      rebindLinkObject,
    ], contract.id);
    expect(
      cleaned.single.attributes['messageRefs'],
      isNot(contains(contract.id)),
    );
    expect(
      cleaned.single.attributes['messageRefs'],
      beforeRemoval.where((ref) => ref != contract.id).toList(),
    );
  });

  test('rejects the fields that MESSAGE-02 would block on', () {
    final starter = _starter();
    final draft = MessageContractDraft(
      family: 'chat_hint',
      name: ' ',
      ownerRef: null,
      producers: const [],
      consumers: const [],
      linkRefs: const [],
      semantic: 'event',
      delivery: 'at-least-once',
      deadlineMs: 100,
      retryOwner: 'producer',
      schemaRef: 'protocol.internal@1',
    );
    final result = MessageContractDraftBuilder.build(
      draft: draft,
      architecture: starter.architecture,
    );

    expect(result.isSuccess, isFalse);
    expect(result.creation, isNull);
    expect(result.issues.length, greaterThanOrEqualTo(5));
    expect(result.issues.join(), contains('显示名'));
    expect(result.issues.join(), contains('语义 owner'));
    expect(result.issues.join(), contains('生产者'));
    expect(result.issues.join(), contains('消费者'));
    expect(result.issues.join(), contains('承载链路'));
  });

  test('rejects duplicate ids instead of renaming the contract', () {
    final starter = _starter();
    final built = MessageContractDraftBuilder.build(
      draft: _draft(starter),
      architecture: starter.architecture,
    );
    final architecture = BlueprintEditing.replaceMany(starter.architecture, {
      ArchitectureCollection.messageContracts: [
        ...starter.architecture.messageContracts,
        built.creation!.contract,
      ],
    });
    final duplicate = MessageContractDraftBuilder.build(
      draft: _draft(starter),
      architecture: architecture,
    );

    expect(duplicate.isSuccess, isFalse);
    expect(duplicate.issues.join(), contains('message.chat_hint 已被占用'));
  });

  test('rejects retry owners outside producers, consumers and literals', () {
    final starter = _starter();
    final unknownRole = MessageContractDraftBuilder.build(
      draft: _draft(starter, retryOwner: 'role.unknown'),
      architecture: starter.architecture,
    );
    final empty = MessageContractDraftBuilder.build(
      draft: _draft(starter, retryOwner: null),
      architecture: starter.architecture,
    );

    expect(unknownRole.isSuccess, isFalse);
    expect(unknownRole.issues.join(), contains('重试 owner'));
    expect(empty.isSuccess, isFalse);
    expect(empty.issues.join(), contains('重试 owner'));
  });

  test(
    'rejects vocabulary, deadline and schema values outside the contract',
    () {
      final starter = _starter();
      final result = MessageContractDraftBuilder.build(
        draft: MessageContractDraft(
          family: 'chat_hint',
          name: '自定义通知',
          ownerRef: starter.architecture.roles.first.id,
          producers: [starter.architecture.roles.first.id],
          consumers: [starter.architecture.roles.last.id],
          linkRefs: [starter.architecture.links.first.id],
          semantic: 'nope',
          delivery: 'nope',
          deadlineMs: 0,
          retryOwner: 'producer',
          schemaRef: ' ',
        ),
        architecture: starter.architecture,
      );

      expect(result.isSuccess, isFalse);
      expect(result.issues.join(), contains('消息语义'));
      expect(result.issues.join(), contains('交付保证'));
      expect(result.issues.join(), contains('deadlineMs'));
      expect(result.issues.join(), contains('schemaRef'));
    },
  );

  test('keeps optional keys out of the object when left blank', () {
    final starter = _starter();
    final result = MessageContractDraftBuilder.build(
      draft: _draft(starter, orderingKey: '  '),
      architecture: starter.architecture,
    );

    expect(result.isSuccess, isTrue);
    expect(
      result.creation!.contract.attributes.containsKey('orderingKey'),
      isFalse,
    );
  });

  test('replaceMany keeps the collections it did not receive', () {
    final starter = _starter();
    final built = MessageContractDraftBuilder.build(
      draft: _draft(starter),
      architecture: starter.architecture,
    );
    final architecture = BlueprintEditing.replaceMany(starter.architecture, {
      ArchitectureCollection.messageContracts: [
        ...starter.architecture.messageContracts,
        built.creation!.contract,
      ],
      ArchitectureCollection.links: built.creation!.links,
    });

    expect(architecture.roles, starter.architecture.roles);
    expect(architecture.placements, starter.architecture.placements);
    expect(
      architecture.messageContracts.length,
      starter.architecture.messageContracts.length + 1,
    );
  });
}
