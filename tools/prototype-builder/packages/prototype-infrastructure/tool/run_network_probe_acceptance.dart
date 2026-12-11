import 'dart:io';

import 'network_probe_acceptance_config.dart';
import 'network_probe_acceptance_runner.dart';

Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln('settings.json new-evidence-directory');
    exitCode = 2;
    return;
  }
  try {
    final settings = await NetworkProbeAcceptanceSettings.load(args[0]);
    final runner = NetworkProbeAcceptanceRunner(settings, args[1]);
    final interrupts =
        ProcessSignal.sigint.watch().listen((_) => runner.cancel());
    try {
      exitCode = await runner.run();
    } finally {
      await interrupts.cancel();
    }
    stdout.writeln('NETWORK_PROBE_ACCEPTANCE_EXIT=$exitCode');
  } on Object catch (failure) {
    stderr.writeln('NETWORK_PROBE_ACCEPTANCE_FAILED ${failure.runtimeType}');
    exitCode = 1;
  }
}
