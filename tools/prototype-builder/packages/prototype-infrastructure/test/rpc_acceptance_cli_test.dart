import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'package:test/test.dart';
import '../tool/rpc_acceptance_config.dart';

/// 参数/失败证据不依赖Java、Kafka或Docker，保持普通工具测试可独立运行。
void main() {
  Map<String, dynamic> settings(String root) => {
        'providerDirectory': path.join(root, 'provider'),
        'callerDirectory': path.join(root, 'caller'),
        'providerConfig': path.join(root, 'provider.properties'),
        'callerConfig': path.join(root, 'caller.properties'),
        'timeoutSeconds': 40,
      };

  test(
      'unknown fields, nested projects and partial fault identity are rejected',
      () {
    final json = settings(Directory.systemTemp.path);
    expect(
        () => RpcAcceptanceConfig.fromJson(
            {...json, 'password': 'never-echo-this'}),
        throwsFormatException);
    expect(
        () => RpcAcceptanceConfig.fromJson({
              ...json,
              'callerDirectory': path.join(json['providerDirectory'], 'nested')
            }),
        throwsFormatException);
    expect(
        () => RpcAcceptanceConfig.fromJson({
              ...json,
              'fault': {'containerId': 'short'}
            }),
        throwsFormatException);
    expect(RpcAcceptanceConfig.fromJson(json).fault, isNull);
    expect(RpcAcceptanceConfig.fromJson(json).negativeConfigs, isEmpty);
  });

  test(
      'missing project fails preflight with no process or passing runtime check',
      () async {
    final temp = await Directory.systemTemp.createTemp('rpc-acceptance-');
    addTearDown(() => temp.delete(recursive: true));
    final file = File(path.join(temp.path, 'settings.json'));
    await file.writeAsString(jsonEncode(settings(temp.path)));
    final reportDirectory = path.join(temp.path, 'evidence');
    final result = await Process.run(Platform.resolvedExecutable,
        ['run', 'tool/run_rpc_acceptance.dart', file.path, reportDirectory]);
    expect(result.exitCode, 1);
    final report = jsonDecode(
        await File(path.join(reportDirectory, 'report.json'))
            .readAsString()) as Map;
    expect(report['status'], 'failed');
    expect(report['checks']['preflight']['status'], 'failed');
    expect(report['checks']['unicode']['status'], 'not-executed');
    expect(report['commands'], isEmpty);
    expect(report['preconditions']['mavenMode'], 'not-executed');
  });

  test('invalid settings never echo unknown secret-like values', () async {
    final temp = await Directory.systemTemp.createTemp('rpc-acceptance-');
    addTearDown(() => temp.delete(recursive: true));
    const sentinel = 'private-config-must-not-appear';
    final file = File(path.join(temp.path, 'settings.json'));
    await file.writeAsString(
        jsonEncode({...settings(temp.path), 'password': sentinel}));
    final output = path.join(temp.path, 'evidence');
    final result = await Process.run(Platform.resolvedExecutable,
        ['run', 'tool/run_rpc_acceptance.dart', file.path, output]);
    expect(result.exitCode, 1);
    expect('${result.stdout}${result.stderr}', isNot(contains(sentinel)));
    expect(await File(path.join(output, 'report.json')).readAsString(),
        isNot(contains(sentinel)));
  });

  test('existing evidence and existing prepare output are preserved', () async {
    final temp = await Directory.systemTemp.createTemp('rpc-acceptance-');
    addTearDown(() => temp.delete(recursive: true));
    final previous = File(path.join(temp.path, 'report.json'));
    await previous.writeAsString('previous evidence');
    final run = await Process.run(Platform.resolvedExecutable,
        ['run', 'tool/run_rpc_acceptance.dart', 'missing.json', temp.path]);
    expect(run.exitCode, 2);
    expect(await previous.readAsString(), 'previous evidence');
    final untouched = path.join(
        temp.parent.path, '${path.basename(temp.path)}-must-not-be-created');
    final prepare = await Process.run(Platform.resolvedExecutable, [
      'run',
      'tool/prepare_rpc_acceptance.dart',
      'missing-repository',
      untouched,
      temp.path
    ]);
    expect(prepare.exitCode, 1);
    expect(await Directory(untouched).exists(), isFalse);
    expect(await previous.readAsString(), 'previous evidence');
  });
}
