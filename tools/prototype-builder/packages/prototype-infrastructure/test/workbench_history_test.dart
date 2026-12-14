import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late WorkbenchHistory history;
  BlueprintDocument draft(String name,
          {Map<String, dynamic> view = const {}}) =>
      BlueprintDocument(
          project: ProjectSpec(id: 'project1', name: name), editorView: view);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('workbench-history-');
    history = WorkbenchHistory(root);
  });
  tearDown(() async => root.delete(recursive: true));

  test('同时编辑同一项目互不覆盖，过期选择不能读到替换后的内容或将其移除', () async {
    final first = newRecoveryId(), second = newRecoveryId();
    await history.saveRecovery(first, draft('A'));
    final item = (await history.recoveries()).single;
    await history.saveRecovery(second, draft('B'));
    await history.saveRecovery(first, draft('C'));
    await expectLater(
        history.recover(item), throwsA(isA<BlueprintStoreException>()));
    await history.forget(first, expected: item.digest);
    final entries = await WorkbenchHistory(root).recoveries();
    expect(entries.map((e) => e.name), unorderedEquals(['C', 'B']));
    expect(
        (await history.recover(entries.firstWhere((e) => e.slot == second)))
            .project
            .name,
        'B');
    expect(await JsonFileBlueprintStore(root: root).listDrafts(), isEmpty);
    await history.forget(first);
    expect((await history.recoveries()).single.slot, second);
  });

  test('拒绝不合法的副本路径，保留损坏的副本', () async {
    await expectLater(
        history.saveRecovery('../draft', draft('A')), throwsFormatException);
    expect(await root.list().isEmpty, isTrue);
    final id = newRecoveryId();
    await history.saveRecovery(id, draft('A'));
    final file = (await root
        .list(recursive: true)
        .where((e) => e is File)
        .single) as File;
    await file.writeAsString('{');
    expect((await history.recoveries()).single.digest, isEmpty);
    expect(await file.readAsString(), '{');
  });

  test('仅保留最近一次写入摘要，布局不改变签名，不写入路径和蓝图内容', () async {
    final doc = draft('private-project');
    final receipt = WriteReceipt(
        doc,
        const ProjectWriteReport(
            outputDirectory: 'private-root', created: ['hidden.txt']),
        completedAt: DateTime.utc(2026),
        planOnly: false);
    await history.saveReceipt(doc.project.id, receipt);
    final record = (await WorkbenchHistory(root).receipt(doc.project.id))!;
    expect(record.created, 1);
    expect(record.matches(draft('private-project', view: {'x': 1})), isTrue);
    expect(record.matches(draft('changed')), isFalse);
    expect(await history.receipt('other'), isNull);
    final file = (await root
        .list(recursive: true)
        .where((e) => e is File)
        .single) as File;
    expect(await file.readAsString(),
        isNot(matches(RegExp('private|hidden|project1'))));
    expect(file.path, isNot(contains('project1')));
  });
}
