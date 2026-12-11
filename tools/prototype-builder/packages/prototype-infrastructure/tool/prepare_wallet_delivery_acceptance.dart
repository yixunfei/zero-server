import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;

import 'acceptance_managed_project.dart';
import 'account_wallet_acceptance_project.dart';
import 'network_acceptance_config.dart';

const walletDeliveryUserSources = {
  'src/main/java/example/acceptance/WalletRewardService.java':
      'WalletRewardService.java',
  'src/test/java/example/acceptance/WalletRewardServiceTest.java':
      'WalletRewardServiceTest.java',
};

Future<void> main(List<String> arguments) async {
  try {
    requireAccountWallet(
        arguments.length == 1, 'generated delivery directory required');
    await prepareWalletDeliveryUser(path.absolute(arguments.single));
    stdout.writeln('WALLET_DELIVERY_USER_PREPARED');
  } on Object catch (failure) {
    stderr
        .writeln('WALLET_DELIVERY_USER_PREPARE_FAILED ${failure.runtimeType}');
    exitCode = 1;
  }
}

/// 新增用户扩展，不覆盖已有文件；失败保留已写现场，不声称跨进程事务。
Future<Map<String, String>> prepareWalletDeliveryUser(String root) async {
  final actual = await Directory(root).resolveSymbolicLinks();
  requireAccountWallet(
      path.equals(root, actual), 'linked project alias refused');
  final (ownership, _) = await verifyAcceptanceOwnership(actual,
      blueprintPath: 'plans/blueprint.json');
  requireAccountWallet(ownership.profileId == 'account-wallet-outbox-kafka-v1',
      'exact delivery profile required');
  final assets = <String, String>{};
  for (final entry in walletDeliveryUserSources.entries) {
    final source = await walletDeliveryFixtureFile(entry.value);
    assets[entry.key] = await readNetworkText(source.path, 65536);
  }
  const receipt = 'wallet-delivery-user.json';
  for (final relative in [...assets.keys, receipt]) {
    final destination = path.join(actual, relative);
    requireAccountWallet(
        !ownership.files.any((file) => file.path == relative) &&
            await FileSystemEntity.type(destination, followLinks: false) ==
                FileSystemEntityType.notFound &&
            path.equals(path.dirname(destination),
                await networkProspectivePath(path.dirname(destination))),
        'user extension exists or parent is linked');
  }
  final hashes = <String, String>{};
  for (final entry in assets.entries) {
    final destination = File(path.join(actual, entry.key));
    await destination.parent.create(recursive: true);
    requireAccountWallet(
        path.equals(destination.parent.path,
            await destination.parent.resolveSymbolicLinks()),
        'extension parent changed before creation');
    await destination.create(exclusive: true);
    await destination.writeAsString(entry.value, flush: true);
    hashes[entry.key] = sha256.convert(utf8.encode(entry.value)).toString();
  }
  final file = File(path.join(actual, receipt));
  await file.create(exclusive: true);
  await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'schema': 'zero.acceptance.wallet-delivery-user',
        'version': 1,
        'profile': ownership.profileId,
        'files': hashes,
        'ownership': 'user; retained by regeneration',
        'productionReady': false,
      }),
      flush: true);
  return Map.unmodifiable(hashes);
}

/// Tool assets are hashed separately, never copied over a generated managed file.
Future<File> walletDeliveryFixtureFile(String name) async {
  requireAccountWallet(
      const {
        'WalletDeliveryDiagnostics.java',
        'WalletDeliveryFixture.java',
        'WalletDeliverySafety.java',
        'WalletDeliveryConsumerSafety.java',
        'WalletRewardService.java',
        'WalletRewardServiceTest.java'
      }.contains(name),
      'unsupported delivery fixture');
  final library = await Isolate.resolvePackageUri(Uri.parse(
      'package:prototype_infrastructure/prototype_infrastructure.dart'));
  requireAccountWallet(library != null, 'tool package location unavailable');
  final asset = File.fromUri(library!.resolve('../tool/fixtures/$name'));
  final actual = await asset.resolveSymbolicLinks();
  requireAccountWallet(
      path.equals(path.normalize(path.absolute(asset.path)), actual),
      'linked tool asset refused');
  return File(actual);
}

Future<Map<String, String>> walletDeliveryToolSources() async {
  final library = await Isolate.resolvePackageUri(Uri.parse(
      'package:prototype_infrastructure/prototype_infrastructure.dart'));
  requireAccountWallet(library != null, 'tool package location unavailable');
  final result = <String, String>{};
  for (final item in [
    'tool/run_wallet_delivery_acceptance.dart',
    'tool/wallet_delivery_acceptance_config.dart',
    'tool/wallet_delivery_acceptance_runner.dart',
    'tool/wallet_delivery_acceptance_scenarios.dart',
    'tool/wallet_delivery_acceptance_pause.dart',
    'tool/prepare_wallet_delivery_acceptance.dart',
    'tool/account_wallet_acceptance_project.dart',
    'tool/account_wallet_acceptance_session.dart',
    'tool/acceptance_managed_project.dart',
    'tool/network_acceptance_config.dart',
    'tool/network_acceptance_docker_fault.dart',
    'lib/src/process_adapter.dart',
  ]) {
    final file = File.fromUri(library!.resolve('../$item'));
    result[item] = sha256
        .convert(await readAcceptanceBytes(file.path, 4 * 1024 * 1024))
        .toString();
  }
  return Map.unmodifiable(result);
}
