import 'dart:convert';
import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  const codec = BlueprintCodec();
  const editing = ServiceDesignEditing();
  const processId = 'process.worker';
  final initial = RuntimeStarter.distributed.create(
    const BlueprintDocument(
      project: ProjectSpec(id: 'process-node-cli', name: 'Process node CLI'),
    ),
  );
  late Directory directory;
  late File source;
  late File output;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('process-node-cli-');
    source = File('${directory.path}/source.json')
      ..writeAsStringSync(codec.encode(initial));
    output = File('${directory.path}/output.json');
  });

  tearDown(() => directory.deleteSync(recursive: true));

  Map<String, Object?> place(int revision, Object? nodeId,
          {String id = processId}) =>
      {
        'op': 'setProcessNode',
        'baseRevision': revision,
        'id': id,
        'nodeId': nodeId
      };

  Future<ProcessResult> replay(List<Map<String, Object?>> steps) {
    final commands = File('${directory.path}/commands.json')
      ..writeAsStringSync(jsonEncode(steps));
    return Process.run(
      Platform.resolvedExecutable,
      [
        'run',
        'tool/edit_service_modules.dart',
        'replay',
        source.path,
        commands.path,
        output.path,
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
  }

  test('replay normalizes and clears a process node using the editor rules',
      () async {
    final placement = await replay([place(0, ' Worker-B ')]);
    expect(placement.exitCode, 0, reason: '${placement.stderr}');
    final actual = codec.decode(output.readAsStringSync());
    final expected = editing.setProcessNode(initial,
        processId: processId, nodeId: 'Worker-B');
    expect(actual.toJson(), expected.toJson());
    final worker = actual.architecture.deployments.singleWhere(
      (process) => process.id == processId,
    );
    expect(serviceProcessNodeId(worker), 'worker-b');
    expect(source.readAsStringSync(), codec.encode(initial));

    source = output;
    output = File('${directory.path}/cleared.json');
    final clearance = await replay([place(0, null)]);
    expect(clearance.exitCode, 0, reason: '${clearance.stderr}');
    expect(codec.decode(output.readAsStringSync()).toJson(), initial.toJson());
    expect(source.readAsStringSync(), codec.encode(actual));
  });

  test('an invalid node command refuses the entire replay before write',
      () async {
    final missingValue = place(1, null)..remove('nodeId');
    final invalid = [
      (place(1, 'wrong/name'), '部署节点标识须为'),
      (place(1, 'other', id: 'role.service2'), '请选择唯一的运行进程'),
      (place(1, 10), '需要进程 ID 及 nodeId 字段'),
      (missingValue, '需要进程 ID 及 nodeId 字段'),
    ];
    for (final (command, message) in invalid) {
      final result = await replay([place(0, 'edge-a'), command]);
      expect(result.exitCode, 1, reason: '${result.stdout}');
      expect((jsonDecode(result.stderr as String) as Map)['message'],
          contains(message));
      expect(output.existsSync(), isFalse);
      expect(source.readAsStringSync(), codec.encode(initial));
    }
  });
}
