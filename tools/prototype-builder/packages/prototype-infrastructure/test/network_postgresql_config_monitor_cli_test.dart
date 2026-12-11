import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:test/test.dart';

/// 无效输入必须在写盘前退出，不取得Java/外部服务资源。
void main() {
  test('CLI rejects missing arguments, unsupported transports and bad schema',
      () async {
    final root = await Directory.systemTemp
        .createTemp('zero-network-postgresql-config-monitor-cli-');
    addTearDown(() => root.delete(recursive: true));
    final schema = File('${root.path}/schema.json');
    final monitor = File('${root.path}/monitor.json');
    await monitor.writeAsString('{}');
    final output = Directory('${root.path}/output');
    final repository = Directory('../../../..').absolute.path;
    Future<ProcessResult> run(List<String> args) =>
        Process.run(Platform.resolvedExecutable, [
          'run',
          'tool/generate_network_postgresql_config_monitor.dart',
          ...args
        ]);
    expect((await run([])).exitCode, 1);
    await schema.writeAsString(configCsvExample);
    var result = await run(
        [repository, output.path, 'tcp,udp', schema.path, monitor.path]);
    expect(result.exitCode, 1);
    expect(
        result.stderr, contains('NETWORK_POSTGRESQL_CONFIG_MONITOR_REJECTED'));
    expect(await output.exists(), isFalse);
    for (final bytes in [
      List.filled(262145, 32),
      [0xff],
      '{}'.codeUnits
    ]) {
      await schema.writeAsBytes(bytes);
      result = await run([
        repository,
        output.path,
        'tcp',
        bytes.length == 2 ? '${root.path}/missing.json' : schema.path,
        monitor.path
      ]);
      expect(result.exitCode, 1);
      expect(await output.exists(), isFalse);
    }
    await schema.writeAsString(configCsvExample);
    for (final bytes in [
      List.filled(16385, 32),
      [0xff],
      '{"token":"secret"}'.codeUnits
    ]) {
      await monitor.writeAsBytes(bytes);
      final result = await run(
          [repository, output.path, 'tcp', schema.path, monitor.path]);
      expect(result.exitCode, 1);
      expect(await output.exists(), isFalse);
      expect(result.stderr, isNot(contains('secret')));
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
