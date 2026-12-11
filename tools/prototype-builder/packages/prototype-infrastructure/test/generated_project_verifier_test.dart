import 'dart:convert';
import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

/// 运行真实只读 CLI，防止损坏的清单被错误标记为生成完整。
void main() {
  late Directory output;
  late File manifest;

  setUp(() async {
    output = await Directory.systemTemp.createTemp('zero-verify-output-');
    await SafeProjectWriter().write(
        output.path,
        const GeneratedProject(projectId: 'verify', profileId: 'test', files: [
          GeneratedProjectFile(
              path: 'README.md', contents: 'managed', sourceRef: 'test')
        ]));
    manifest = File(output.path + '/.prototype-builder/ownership.json');
  });

  tearDown(() async => output.delete(recursive: true));

  for (final defect in [
    'missing-files',
    'empty-files',
    'unknown-schema',
    'missing-project',
    'unknown-owner',
    'case-alias',
    'absolute-path',
    'not-object',
  ]) {
    test('CLI rejects ' + defect + ' ownership with exit 2', () async {
      final state =
          jsonDecode(await manifest.readAsString()) as Map<String, dynamic>;
      final entries = state['files'] as List;
      switch (defect) {
        case 'missing-files':
          state.remove('files');
        case 'empty-files':
          state['files'] = [];
        case 'unknown-schema':
          state['schema'] = 'wrong';
        case 'missing-project':
          state.remove('projectId');
        case 'unknown-owner':
          entries.single['owner'] = 'user';
        case 'case-alias':
          entries.add({...entries.single as Map, 'path': 'readme.md'});
        case 'absolute-path':
          entries.single['path'] = 'C:/outside.txt';
      }
      final contents = defect == 'not-object' ? '[]' : jsonEncode(state);
      await manifest.writeAsString(contents);
      final result = await _verify(output.path);
      expect(result.exitCode, 2,
          reason: result.stdout.toString() + result.stderr.toString());
      expect(result.stdout, isNot(contains('OWNERSHIP_OK')));
      expect(await manifest.readAsString(), contents);
      expect(await File(output.path + '/README.md').readAsString(), 'managed');
    });
  }

  test('CLI distinguishes missing, modified and unowned files without mutation',
      () async {
    final file = File(output.path + '/README.md');
    await file.delete();
    final missing = await _verify(output.path);
    expect(missing.exitCode, 1);
    expect(missing.stdout, contains('missing=1'));
    expect(await file.exists(), isFalse);
    await file.writeAsString('edited');
    final modified = await _verify(output.path);
    expect(modified.exitCode, 1);
    expect(modified.stdout, contains('mismatch=1'));
    expect(await file.readAsString(), 'edited');
    await file.writeAsString('managed');
    final user = File(output.path + '/user.txt');
    await user.writeAsString('user-owned');
    final valid = await _verify(output.path);
    expect(valid.exitCode, 0);
    expect(valid.stdout, contains('unowned=1'));
    expect(valid.stdout, contains('OWNERSHIP_OK'));
    expect(await user.readAsString(), 'user-owned');
  });
}

/// 直接运行脚本并复用当前包配置；只读取临时工程，不触发 pub 或修改依赖。
Future<ProcessResult> _verify(String root) => Process.run(
      Platform.resolvedExecutable,
      [
        '--packages=.dart_tool/package_config.json',
        'tool/verify_generated_project.dart',
        root
      ],
    );
