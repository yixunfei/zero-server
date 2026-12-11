import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

import '../tool/prepare_wallet_delivery_acceptance.dart';

void main() {
  test(
      'real delivery regeneration retains user rule, rejects managed edits and removes deselected Kafka contributions',
      () async {
    final output =
        await Directory.systemTemp.createTemp('zero-delivery-reconfiguration-');
    addTearDown(() => output.delete(recursive: true));
    final repository = Directory('../../../..').absolute.path;
    var wallet = const RoomLifecycleRequirementUseCase().addTo(
        const BlueprintDocument(
            project: ProjectSpec(
                id: 'delivery-reconfiguration',
                name: 'Delivery reconfiguration')));
    wallet = const AccountAccessRequirementUseCase().addTo(wallet);
    wallet = const WalletLedgerRequirementUseCase().addTo(wallet);
    final delivery =
        const WalletOutboxDeliveryRequirementUseCase().addTo(wallet);
    Future<void> generate(BlueprintDocument blueprint) =>
        RepositoryGenerationService()
            .generate(
                repositoryRoot: repository,
                outputDirectory: output.path,
                blueprint: blueprint,
                catalog: builtInCatalog())
            .then((_) {});
    await generate(delivery);
    final users = await prepareWalletDeliveryUser(output.path);
    final user =
        File(path.join(output.path, walletDeliveryUserSources.keys.first));
    final text =
        '${await user.readAsString()}\n// actual user edit must survive\n';
    await user.writeAsString(text);
    final editedHash = sha256.convert(await user.readAsBytes()).toString();
    final saved = const BlueprintCodec().decode(
        await File(path.join(output.path, 'plans/blueprint.json'))
            .readAsString());
    await generate(saved);
    expect(sha256.convert(await user.readAsBytes()).toString(), editedHash);
    expect(
        await File(path.join(output.path, walletDeliveryUserSources.keys.last))
            .exists(),
        isTrue);
    final managed = File(path.join(output.path,
        'src/main/java/group/zn/zero/prototype/WalletOutboxRuntime.java'));
    final original = await managed.readAsString();
    final ownership =
        File(path.join(output.path, '.prototype-builder/ownership.json'));
    final beforeOwnership = await ownership.readAsBytes();
    await managed.writeAsString('$original\n// test-owned managed edit\n');
    await expectLater(
        generate(saved), throwsA(isA<ProjectGenerationException>()));
    expect(await managed.readAsString(),
        '$original\n// test-owned managed edit\n');
    expect(await ownership.readAsBytes(), beforeOwnership);
    expect(sha256.convert(await user.readAsBytes()).toString(), editedHash);
    await managed
        .writeAsString(original); // Restore this test's own synthetic canary.
    await generate(
        wallet); // Explicit new reviewed shape, same project identity.
    for (final removed in [
      'contracts/wallet-outbox-kafka.json',
      'src/main/java/group/zn/zero/prototype/WalletOutboxRuntime.java',
      'src/main/java/group/zn/zero/prototype/WalletOutboxAdmin.java',
      'src/test/java/group/zn/zero/prototype/WalletOutboxProcessTest.java'
    ]) {
      expect(await File(path.join(output.path, removed)).exists(), isFalse,
          reason: removed);
    }
    final oldVendor =
        Directory(path.join(output.path, 'vendor/zero-outbox-kafka'));
    if (await oldVendor.exists()) {
      expect(
          await oldVendor
              .list(recursive: true, followLinks: false)
              .where((entry) => entry is File)
              .toList(),
          isEmpty);
    }
    expect(await File(path.join(output.path, 'pom.xml')).readAsString(),
        isNot(contains('<artifactId>kafka-clients</artifactId>')));
    expect(
        await File(path.join(
                output.path, 'src/main/resources/simplelogger.properties'))
            .readAsString(),
        isNot(contains('org.slf4j.simpleLogger.log.org.apache.kafka')));
    expect(sha256.convert(await user.readAsBytes()).toString(), editedHash);
    final testFile =
        File(path.join(output.path, walletDeliveryUserSources.keys.last));
    expect(sha256.convert(await testFile.readAsBytes()).toString(),
        users[walletDeliveryUserSources.keys.last]);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
