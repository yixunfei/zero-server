import 'dart:convert';
import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

/// 验证跨平台文件树和 ownership 在任何工程写入前一致且可移植。
void main() {
  late Directory parent;
  late String output;

  setUp(() async {
    parent = await Directory.systemTemp.createTemp('zero-writer-paths-');
    output = parent.path + '/output';
  });

  tearDown(() async => parent.delete(recursive: true));

  for (final entry in <String, List<String>>{
    'case aliases': ['README.md', 'readme.md'],
    'directory case aliases': ['src/API/A.java', 'src/api/B.java'],
    'file directory collision': ['src', 'src/Main.java'],
    'case file directory collision': ['SRC', 'src/Main.java'],
    'metadata alias': ['.PROTOTYPE-BUILDER/ownership.json'],
    'metadata root file': ['.prototype-builder'],
    'metadata root alias': ['.PROTOTYPE-BUILDER'],
  }.entries) {
    test('rejects ' + entry.key + ' before creating output', () async {
      await expectLater(
        SafeProjectWriter().write(output, _project(entry.value)),
        throwsA(isA<ProjectGenerationException>()),
      );
      expect(await Directory(output).exists(), isFalse);
    });
  }

  for (final entry in <String, List<String>>{
    'case aliases': ['README.md', 'readme.md'],
    'directory case aliases': ['src/API/A.java', 'src/api/B.java'],
    'file directory collision': ['src', 'src/Main.java'],
    'metadata alias': ['.PROTOTYPE-BUILDER/ownership.json'],
    'metadata root file': ['.prototype-builder'],
    'nonportable name': ['CON.txt'],
    'drive path': ['C:/external.txt'],
  }.entries) {
    test('rejects invalid ownership ' + entry.key + ' before regeneration',
        () async {
      final writer = SafeProjectWriter();
      await writer.write(output, _project(['README.md']));
      final manifest = File(output + '/.prototype-builder/ownership.json');
      final decoded = jsonDecode(await manifest.readAsString()) as Map;
      final record =
          Map<String, dynamic>.from((decoded['files'] as List).single);
      decoded['files'] = [
        for (final path in entry.value) {...record, 'path': path},
      ];
      final invalid = jsonEncode(decoded);
      await manifest.writeAsString(invalid);

      await expectLater(
        writer.write(output, _project(['README.md'])),
        throwsA(isA<ProjectGenerationException>().having(
          (error) => error.message,
          'diagnostic',
          contains('ownership manifest'),
        )),
      );
      expect(await manifest.readAsString(), invalid);
      expect(await File(output + '/README.md').readAsString(), 'README.md');
    });
  }

  test('repairs a missing managed file and preserves user files', () async {
    final writer = SafeProjectWriter();
    final project = _project(['README.md', 'src/Main.java']);
    await writer.write(output, project);
    final manifest = File(output + '/.prototype-builder/ownership.json');
    final stamp = DateTime.utc(2001, 1, 2);
    await manifest.setLastModified(stamp);
    await File(output + '/src/Main.java').delete();
    final user = File(output + '/src/User.java');
    await user.writeAsString('user-owned');
    final report = await writer.write(output, project);
    expect(report.created, isEmpty);
    expect(report.updated, ['src/Main.java']);
    expect(report.unchanged, ['README.md']);
    expect(report.ownershipChanged, isFalse);
    expect((await manifest.lastModified()).toUtc(), stamp);
    expect(
        await File(output + '/src/Main.java').readAsString(), 'src/Main.java');
    expect(await user.readAsString(), 'user-owned');
  });
}

/// 使用不同内容，使路径别名不能被相同字节偶然掩盖。
GeneratedProject _project(List<String> paths) => GeneratedProject(
      projectId: 'paths',
      profileId: 'room-lifecycle-websocket-json-v1',
      files: [
        for (final path in paths)
          GeneratedProjectFile(path: path, contents: path, sourceRef: 'test'),
      ],
    );
