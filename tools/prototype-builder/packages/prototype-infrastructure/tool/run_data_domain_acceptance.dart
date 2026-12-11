import 'dart:async';
import 'dart:io';

import 'data_domain_acceptance_config.dart';
import 'data_domain_acceptance_runner.dart';

/// Run documented clients from an already independently built generated data
/// project. Settings only reference external materials; no credential arguments.
Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln('settings.json new-evidence-directory');
    exitCode = 2;
    return;
  }
  final subscriptions = <StreamSubscription<ProcessSignal>>[];
  try {
    final settings = await DataDomainAcceptanceSettings.load(args[0]);
    final runner = DataDomainAcceptanceRunner(settings, args[1]);
    subscriptions
        .add(ProcessSignal.sigint.watch().listen((_) => runner.cancel()));
    if (!Platform.isWindows) {
      subscriptions
          .add(ProcessSignal.sigterm.watch().listen((_) => runner.cancel()));
    }
    exitCode = await runner.run();
    stdout.writeln('DATA_DOMAIN_ACCEPTANCE_EXIT=$exitCode ${args[1]}');
  } on Object catch (failure) {
    stderr.writeln('DATA_DOMAIN_ACCEPTANCE_REJECTED ${failure.runtimeType}');
    exitCode = 2;
  } finally {
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
  }
}
