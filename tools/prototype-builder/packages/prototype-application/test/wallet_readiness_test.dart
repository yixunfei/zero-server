import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

/// 钱包固定配方必须带完整身份链，技术选项不能绕过实现边界。
void main() {
  BlueprintDocument wallet(List<String> stores, {bool accounts = true}) {
    var value = const RoomLifecycleRequirementUseCase().addTo(BlueprintDocument(
      project: const ProjectSpec(id: 'wallet-options', name: 'Wallet options'),
      selections: [
        for (final store in stores)
          Selection(
              id: 'storage-$store',
              optionId: 'DATA.STORE',
              relation: SelectionRelation.repeatSingle,
              scope: ScopeKind.project,
              scopeRef: 'wallet-options',
              values: [store]),
      ],
    ));
    if (accounts) value = const AccountAccessRequirementUseCase().addTo(value);
    return const WalletLedgerRequirementUseCase().addTo(value);
  }

  test('wallet recognizes each store used by its fixed dependency combination',
      () {
    for (final store in ['PostgreSQL', 'Redis', 'MongoDB']) {
      final blueprint = wallet([store]);
      expect(const RuntimeProfileSupport().issues(blueprint, identity: true),
          isEmpty);
      final plan = const PrototypeComposer().compose(
          CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
      final readiness = const GenerationReadinessUseCase()
          .check(blueprint: blueprint, plan: plan);
      expect(readiness.ready, isTrue,
          reason: readiness.blockers.map((item) => item.message).join('\n'));
      expect(readiness.profileId, walletLedgerProfileId);
      final bound = const RepositoryImplementationBinding().bind(
          blueprint,
          ArtifactSource(
              id: 'repository.working-tree',
              kind: SourceKind.local,
              version: '0.1.2-SNAPSHOT',
              digest: 'a' * 64,
              license: 'MIT',
              relativeRoot: 'vendor'));
      expect(
          bound.bindings
              .singleWhere((binding) =>
                  binding.providerId ==
                  'repository.zero-wallet.mongo-transaction')
              .moduleId,
          'zero-game-persistence-mongo');
    }
  });

  test(
      'unbound storage cannot silently replace the wallet transaction provider',
      () {
    expect(
        const RuntimeProfileSupport().issues(wallet(['MySQL']), identity: true),
        isNotEmpty);
  });

  test('wallet cannot be generated without account identity', () {
    final blueprint = wallet(['MongoDB'], accounts: false);
    final plan = const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
    expect(
        const GenerationReadinessUseCase()
            .check(blueprint: blueprint, plan: plan)
            .ready,
        isFalse);
  });

  test('delivery profile is ready when its runtime composition is bound', () {
    final blueprint = const WalletOutboxDeliveryRequirementUseCase()
        .addTo(wallet(['MongoDB']));
    final plan = const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
    final readiness = const GenerationReadinessUseCase()
        .check(blueprint: blueprint, plan: plan);
    expect(readiness.ready, isTrue,
        reason: readiness.blockers.map((issue) => issue.message).join('\n'));
    expect(readiness.profileId, walletOutboxDeliveryProfileId);
  });
}
