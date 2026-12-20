import 'dart:convert';
import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

void main() {
  test(
      'account output vendors reviewed dependencies and separates process credentials',
      () async {
    final root = Directory.current.parent.parent.parent.parent;
    final snapshot =
        await const RepositorySourceLoader(modules: mongoGameRepositoryModules)
            .load(root.path, selected: [
      'zero-room',
      'zero-auth-redis',
      'zero-data-postgresql',
      'zero-game-persistence',
      'zero-data-mongo'
    ]);
    final blueprint = const AccountAccessRequirementUseCase().addTo(
        const RoomLifecycleRequirementUseCase().addTo(const BlueprintDocument(
            project: ProjectSpec(id: 'account-test', name: 'Account test'))));
    final catalog = builtInCatalog();
    final plan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: blueprint, catalog: catalog));
    final project =
        AccountProjectRenderer(snapshot).render(blueprint, plan, catalog);
    final files = {for (final file in project.files) file.path: file.contents};
    expect(project.profileId, accountRoomProfileId);
    final postgresql = XmlDocument.parse(files['pom.xml']!)
        .findAllElements('dependency')
        .singleWhere(
            (node) => node.getElement('artifactId')?.innerText == 'postgresql');
    expect(postgresql.getElement('groupId')?.innerText, 'org.postgresql');
    expect(postgresql.getElement('version')?.innerText, '42.7.13');
    expect(files['pom.xml'], contains('vendor/zero-auth-redis/src/main/java'));
    final game =
        files['src/main/java/group/zn/zero/prototype/PrototypeServer.java']!;
    expect(game, contains('ZERO_GAME_REDIS_URI'));
    expect(game, isNot(contains('POSTGRES')));
    expect(game, isNot(contains('ZERO_LOGIN_REDIS_URI')));
    expect(game, contains('MongoGamePersistence.open'));
    expect(
        files[
            'src/main/java/group/zn/zero/prototype/MongoGamePersistence.java'],
        contains('PersistentSettlements'));
    final room = files['src/main/java/group/zn/zero/prototype/Room.java']!;
    expect(room, contains('sender.accept(channel, response)'));
    expect(room, isNot(contains('channel.writeAndFlush')));
    // 结算门禁只属于账号/房间组合；既有账号配方保持原结算语义。
    expect(room, isNot(contains('OPPONENT_RECONNECTING')));
    final manifest =
        jsonDecode(files['reports/repository-source.json']!) as Map;
    final dependencies = manifest['externalDependencies'] as List;
    expect(dependencies, hasLength(6));
    final jna = dependencies.singleWhere((d) => d['artifactId'] == 'jna');
    expect(jna['optional'], isTrue);
    final compiled = XmlDocument.parse(files['pom.xml']!)
        .rootElement
        .getElement('dependencies')!
        .findElements('dependency')
        .singleWhere((d) => d.getElement('artifactId')?.innerText == 'jna');
    expect(compiled.getElement('groupId')?.innerText, 'net.java.dev.jna');
    expect(compiled.getElement('version')?.innerText, jna['version']);
    expect(compiled.getElement('optional')?.innerText, 'true');
    expect(
        (manifest['modules'] as List)
            .any((module) => (module as Map)['id'] == 'zero-data-json'),
        isTrue);
    final owned = jsonDecode(files['reports/file-ownership.json']!) as Map;
    expect((owned['files'] as List).length, files.length - 1);
    expect(
        files.values.any((contents) => contents.contains(root.path)), isFalse);
    expect(files['src/test/java/group/zn/zero/prototype/AccountRoomTest.java'],
        isNotNull);
  });

  test(
      'wallet profile binds ledger source, protocol, topology and dependency closure',
      () async {
    final root = Directory.current.parent.parent.parent.parent;
    final snapshot =
        await const RepositorySourceLoader(modules: mongoGameRepositoryModules)
            .load(root.path, selected: [
      'zero-room',
      'zero-auth-redis',
      'zero-data-postgresql',
      'zero-game-persistence',
      'zero-game-persistence-mongo',
      'zero-data-mongo'
    ]);
    var blueprint = const RoomLifecycleRequirementUseCase().addTo(
      const BlueprintDocument(
          project: ProjectSpec(id: 'wallet-test', name: 'Wallet test')),
    );
    blueprint = const AccountAccessRequirementUseCase().addTo(blueprint);
    blueprint = const WalletLedgerRequirementUseCase().addTo(blueprint);
    final catalog = builtInCatalog();
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    final readiness = const GenerationReadinessUseCase().check(
      blueprint: blueprint,
      plan: plan,
    );
    expect(readiness.ready, isTrue,
        reason: readiness.blockers.map((item) => item.message).join('\n'));
    expect(readiness.profileId, walletLedgerProfileId);

    final project =
        AccountProjectRenderer(snapshot).render(blueprint, plan, catalog);
    final files = {for (final file in project.files) file.path: file.contents};
    expect(project.profileId, walletLedgerProfileId);
    expect(files.keys, contains('contracts/wallet-ledger.json'));
    expect(files['contracts/wallet-ledger.json'],
        contains('mongodb-replica-set-required'));
    expect(files['contracts/identity-access.json'], contains('wallet.query'));
    expect(
        files['configuration/runtime-profile.json'], contains('walletStorage'));
    expect(files['configuration/runtime-profile.json'],
        contains('walletIdempotency'));
    expect(files['pom.xml'], contains('vendor/zero-data-mongo/src/main/java'));
    expect(files['pom.xml'],
        contains('vendor/zero-game-persistence/src/main/java'));
    expect(
        files[
            'src/main/java/group/zn/zero/prototype/MongoGamePersistence.java'],
        contains('MongoWalletTransactions'));
    expect(files['src/main/java/group/zn/zero/prototype/RoomService.java'],
        contains('wallet.result'));
    expect(
        files['src/main/java/group/zn/zero/prototype/RoomService.java'],
        contains(
            'find("realm.primary", profile.uid(), currency, transactionId)'));
    expect(files['src/main/java/group/zn/zero/prototype/RoomService.java'],
        contains('wallet changes require trusted server logic'));
    expect(files['reports/repository-source.json'],
        contains('mongodb-driver-sync'));
    expect(
        files['reports/file-ownership.json'], contains('wallet-ledger.json'));
    expect(
        files.values.any((contents) => contents.contains(root.path)), isFalse);
  });

  test('delivery profile binds Kafka runtime lifecycle and source closure',
      () async {
    final root = Directory.current.parent.parent.parent.parent;
    final snapshot =
        await const RepositorySourceLoader(modules: mongoGameRepositoryModules)
            .load(root.path, selected: [
      'zero-room',
      'zero-auth-redis',
      'zero-data-postgresql',
      'zero-game-persistence',
      'zero-game-persistence-mongo',
      'zero-data-mongo',
      'zero-outbox-kafka'
    ]);
    var blueprint = const RoomLifecycleRequirementUseCase().addTo(
      const BlueprintDocument(
          project: ProjectSpec(
              id: 'wallet-delivery-test', name: 'Wallet delivery test')),
    );
    blueprint = const AccountAccessRequirementUseCase().addTo(blueprint);
    blueprint = const WalletLedgerRequirementUseCase().addTo(blueprint);
    blueprint = const WalletOutboxDeliveryRequirementUseCase().addTo(blueprint);
    final catalog = builtInCatalog();
    final plan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: blueprint, catalog: catalog));
    final readiness = const GenerationReadinessUseCase()
        .check(blueprint: blueprint, plan: plan);
    expect(readiness.ready, isTrue,
        reason: readiness.blockers.map((item) => item.message).join('\n'));
    expect(readiness.profileId, walletOutboxDeliveryProfileId);
    final project =
        AccountProjectRenderer(snapshot).render(blueprint, plan, catalog);
    final files = {for (final file in project.files) file.path: file.contents};
    expect(project.profileId, walletOutboxDeliveryProfileId);
    expect(files.keys, contains('contracts/wallet-outbox-kafka.json'));
    expect(
        files.keys,
        contains(
            'src/main/java/group/zn/zero/prototype/WalletOutboxRuntime.java'));
    expect(files['src/main/java/group/zn/zero/prototype/PrototypeServer.java'],
        isNot(contains('WalletOutboxRuntime')));
    expect(
        files['pom.xml'], contains('vendor/zero-outbox-kafka/src/main/java'));
    expect(files['pom.xml'], contains('kafka-clients'));
  });
}
