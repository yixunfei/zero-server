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
      [Directory('../../../..').absolute.path, output.path, 'tcp,udp']
    ]) {
      final result = await Process.run(Platform.resolvedExecutable,
          ['run', 'tool/generate_network_postgresql_data.dart', ...args]);
      expect(result.exitCode, 1);
      expect(result.stderr, contains('NETWORK_POSTGRESQL_DATA_REJECTED'));
      expect(await output.exists(), isFalse);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
