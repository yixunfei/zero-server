import 'dart:io';

import 'package:path/path.dart' as path;

import 'account_wallet_acceptance_project.dart';
import 'wallet_delivery_acceptance_config.dart';
import 'wallet_delivery_acceptance_runner.dart';

/// --settings external-settings.json new-evidence-directory; never accepts secrets.
Future<void> main(List<String> args) async {
  WalletDeliveryAcceptanceRunner? runner;
  final signals = <dynamic>[];
  try {
    requireAccountWallet(args.length == 3 && args.first == '--settings',
        'use --settings settings.json new-evidence-directory');
    final settings = await WalletDeliverySettings.load(path.absolute(args[1]));
    final evidence =
        await createWalletDeliveryEvidence(settings, path.absolute(args[2]));
    runner = WalletDeliveryAcceptanceRunner(settings, evidence);
    for (final signal in [
      ProcessSignal.sigint,
      if (!Platform.isWindows) ProcessSignal.sigterm
    ]) {
      signals.add(signal.watch().listen((_) => runner?.cancel()));
    }
    exitCode = await runner.execute();
    stdout.writeln(
        'WALLET_DELIVERY_${exitCode == 0 ? 'PASSED' : exitCode == 130 ? 'CANCELLED' : 'FAILED'}');
    stdout.writeln('Report: ${path.join(evidence.path, 'report.json')}');
  } on Object catch (failure) {
    stderr.writeln('WALLET_DELIVERY_FAILED ${failure.runtimeType}');
    exitCode = 1;
  } finally {
    for (final subscription in signals) {
      await subscription.cancel();
    }
  }
}
