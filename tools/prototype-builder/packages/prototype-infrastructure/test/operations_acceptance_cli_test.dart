import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:test/test.dart';

/// CLI失败报告属于交付契约；这些用例不依赖Java或外部服务。
void main() {
  test(
      'missing project records failed preflight without passing runtime checks',
      () async {
    final temp = await Directory.systemTemp.createTemp('operations-cli-');
    addTearDown(() => temp.delete(recursive: true));
    final evidence = path.join(temp.path, 'evidence');
    final result = await Process.run(Platform.resolvedExecutable, [
      'run',
      'tool/run_operations_acceptance.dart',
      path.join(temp.path, 'missing-project'),
      evidence
    ]);
    expect(result.exitCode, 1);
    final report = jsonDecode(
        await File(path.join(evidence, 'report.json')).readAsString()) as Map;
    expect(report['status'], 'failed');
    expect(report['commands'], isEmpty);
    expect(report['checks']['ownership'], 'failed');
    expect(report['checks']['listeners'], 'not-executed');
    expect(report['checks']['natural-exit'], 'not-executed');
    expect(report['preconditions']['mavenMode'], 'not-executed');
    expect(report['error'], isNotNull);
  });

  test('existing evidence is refused without overwriting previous report',
      () async {
    final temp = await Directory.systemTemp.createTemp('operations-cli-');
    addTearDown(() => temp.delete(recursive: true));
    final previous = File(path.join(temp.path, 'report.json'));
    await previous.writeAsString('previous evidence');
    final result = await Process.run(Platform.resolvedExecutable, [
      'run',
      'tool/run_operations_acceptance.dart',
      'missing-project',
      temp.path
    ]);
    expect(result.exitCode, 2);
    expect(await previous.readAsString(), 'previous evidence');
  });
}
