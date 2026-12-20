import 'dart:io';
import 'package:test/test.dart';

void main() {
  test('CLI rejects missing args and unsupported transports without output',
      () async {
    final root = await Directory.systemTemp.createTemp('zero-memory-data-cli-');
    addTearDown(() => root.delete(recursive: true));
    final output = Directory('${root.path}/output');
    for (final args in [
      <String>[],
      [Directory('../../../..').absolute.path, output.path, 'tcp,udp'],
      [Directory('../../../..').absolute.path, output.path, 'tcp,tcp'],
      [Directory('../../../..').absolute.path, output.path, ''],
    ]) {
      final result = await Process.run(Platform.resolvedExecutable,
          ['run', 'tool/generate_network_mongo_data.dart', ...args]);
      expect(result.exitCode, 1);
      expect(result.stderr, contains('NETWORK_MONGO_DATA_REJECTED'));
      expect(await output.exists(), isFalse);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('saved blueprint accepts only the same unique transport selection',
      () async {
    final root =
        await Directory.systemTemp.createTemp('zero-mongo-cli-import-');
    addTearDown(() => root.delete(recursive: true));
    final source = Directory('../../../..').absolute.path;
    final first = '${root.path}/first';
    Future<ProcessResult> run(List<String> args) => Process.run(
        Platform.resolvedExecutable,
        ['run', 'tool/generate_network_mongo_data.dart', ...args]);
    final generated = await run([source, first, 'both']);
    expect(generated.exitCode, 0, reason: generated.stderr.toString());
    final blueprint = '$first/blueprint.json';
    for (final selection in ['tcp', 'tcp,tcp', 'tcp,udp']) {
      final output = '${root.path}/reject-${selection.replaceAll(',', '-')}';
      final result = await run([source, output, selection, blueprint]);
      expect(result.exitCode, 1);
      expect(await Directory(output).exists(), isFalse);
    }
    final second = '${root.path}/second';
    final imported = await run([source, second, 'both', blueprint]);
    expect(imported.exitCode, 0, reason: imported.stderr.toString());
    for (final relative in [
      'blueprint.json',
      'pom.xml',
      'reports/repository-source.json'
    ]) {
      expect(await File('$second/$relative').readAsBytes(),
          await File('$first/$relative').readAsBytes());
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
