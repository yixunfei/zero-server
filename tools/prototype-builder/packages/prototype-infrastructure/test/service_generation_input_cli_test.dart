import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('zero-service-input-cli-');
  });
  tearDown(() => root.delete(recursive: true));

  Future<Map<String, dynamic>> run(String input) async {
    final output = Directory('${root.path}/output');
    final result = await Process.run(
        Platform.resolvedExecutable,
        [
          'run',
          'tool/generate_service_project.dart',
          '${root.path}/missing-source',
          output.path,
          input,
        ],
        stdoutEncoding: utf8,
        stderrEncoding: utf8);
    expect(result.exitCode, 1);
    expect(result.stdout, isEmpty);
    expect(await output.exists(), isFalse);
    expect(result.stderr, isNot(contains('private-payload')));
    return jsonDecode(result.stderr as String) as Map<String, dynamic>;
  }

  test(
      'CLI confirms only the previewed output and rejects stale or malformed ids',
      () async {
    final input = File('${root.path}/design.json');
    final output = Directory('${root.path}/output');
    final design = RuntimeStarter.local.create(const BlueprintDocument(
        project: ProjectSpec(id: 'preview-cli', name: '本地预览')));
    await input.writeAsString(const BlueprintCodec().encode(design));

    Future<Map<String, dynamic>> invoke(List<String> options, int code) async {
      final result = await Process.run(
          Platform.resolvedExecutable,
          [
            'tool/generate_service_project.dart',
            Directory('../../../../').absolute.path,
            output.path,
            input.path,
            ...options,
          ],
          stdoutEncoding: utf8,
          stderrEncoding: utf8);
      expect(result.exitCode, code, reason: result.stderr.toString());
      final json = code == 0 ? result.stdout : result.stderr;
      return jsonDecode(json as String) as Map<String, dynamic>;
    }

    final plan = await invoke(['--preview'], 0);
    final id = plan['previewId'] as String;
    expect(id, matches(RegExp(r'^[a-f0-9]{64}$')));
    expect(
        (await invoke(['--expect-preview', 'invalid'], 1))['status'], 'failed');
    expect(output.existsSync(), isFalse);
    final written = await invoke(['--expect-preview', id], 0);
    expect(written['createdCount'], plan['createdCount']);
    expect(written['createdCount'], greaterThan(0));
    final stale = await invoke(['--expect-preview', id], 1);
    expect(stale['kind'], 'previewChanged');
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('CLI gives safe read failures before schema, source or output access',
      () async {
    final input = File('${root.path}/input.json');
    await input.writeAsBytes(Uint8List(BlueprintFileReader.maximumBytes + 1));
    final oversize = await run(input.path);
    expect(oversize['status'], 'failed');
    expect(oversize['failureType'], 'BlueprintFileReadException');
    expect(oversize['message'], contains('4 MiB'));
    expect(oversize.containsKey('blockers'), isFalse);
    await input.writeAsBytes([...utf8.encode('private-payload'), 0x80]);
    final malformed = await run(input.path);
    expect(malformed['status'], 'failed');
    expect(malformed['failureType'], 'BlueprintFileReadException');
    expect(malformed['message'], contains('UTF-8'));
    final missing = await run('${root.path}/missing.json');
    expect(missing['status'], 'failed');
    expect(missing['failureType'], 'PathNotFoundException');
  });

  test(
      'valid UTF-8 still reaches shared admission and returns refused blockers',
      () async {
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'input-review', name: '保留中文😀'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline().copyWith(
          onlineCapabilities: [OnlineCapability.chat],
        ).toJson(),
      },
    );
    final input = File('${root.path}/review.json');
    await input.writeAsString(const BlueprintCodec().encode(blueprint));
    final refused = await run(input.path);
    expect(refused['status'], 'refused');
    final blockers = (refused['blockers'] as List).cast<Map<String, dynamic>>();
    expect(blockers, isNotEmpty);
    expect(
        blockers.any((item) => item['code'] == 'SERVICE-ASSEMBLY-01'), isTrue);
    expect(blockers.every((item) => item['message'] is String), isTrue);
  });

  test('CLI returns one direct route conflict with every affected ID',
      () async {
    final starter = RuntimeStarter.distributed.create(const BlueprintDocument(
        project: ProjectSpec(id: 'route-review', name: '直连审查')));
    final base = const ServiceCallEditing()
        .remove(starter, starter.architecture.links.single.id);
    BlueprintDocument add(BlueprintDocument b, String name) =>
        const ArchitectureDependencyEditing().saveInterface(b,
            type: ArchitectureInterface.grpc,
            source: 'role.service1',
            target: 'role.service2',
            name: name,
            protocol: 'h2c',
            service: 'game.v1.Inspection',
            method: 'Read',
            port: 18561,
            operation: 'inspect',
            assemble: true);
    final blueprint = add(add(base, '初次读取'), '重复读取');
    final ids = blueprint.architecture.links.map((link) => link.id).toList();
    final input = File('${root.path}/routes.json');
    await input.writeAsString(const BlueprintCodec().encode(blueprint));
    final refused = await run(input.path);
    expect(refused['status'], 'refused');
    final issue = (refused['blockers'] as List).single as Map;
    expect(issue['code'], ServiceCallLink.diagnosticCode);
    expect(issue['path'], 'architecture.links.${ids.first}');
    expect(issue['relatedIds'], ids);
    expect(issue['message'], contains('/game.v1.Inspection/Read'));
  });
}
