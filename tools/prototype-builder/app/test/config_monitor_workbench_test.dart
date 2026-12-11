import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/blueprint_file_actions.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_builder_app/workflow_chrome.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 工作台导入已保存监控蓝图后调用真实源码供应与文件生成。
void main() {
  testWidgets(
    'workbench generates the imported config monitor profile',
    (tester) async {
      final root = await tester.runAsync(
        () => Directory.systemTemp.createTemp('zero-config-monitor-workbench-'),
      );
      final repository = Directory('../../..').absolute.path;
      final blueprint = const ConfigMonitorRequirementUseCase().apply(
        const BlueprintDocument(
          project: ProjectSpec(id: 'monitor', name: 'Monitor'),
        ),
        ConfigCsvSchema.parse(configCsvExample),
        MonitorSchema.parse('{}'),
      );
      final input = File('${root!.path}/input.json');
      final output = '${root.path}/output';
      try {
        await tester.pumpWidget(
          PrototypeBuilderApp(
            fileActions: BlueprintFileActions(
              store: _Store(),
              filePicker: _Picker(input.path, repository, output),
              files: _Files(jsonEncode(blueprint.toJson())),
            ),
          ),
        );
        await tester.runAsync(() async {
          await tester.tap(find.byTooltip('导入蓝图 JSON'));
        });
        await tester.pumpAndSettle();
        await _review(tester);
        expect(find.textContaining('CSV启动快照'), findsWidgets);
        final button = find.text('选择源码与输出目录');
        await tester.ensureVisible(button);
        await tester.runAsync(() async {
          await tester.tap(button);
        });
        // 等待真实生成完成并推进提示计时；不能以ownership标记或固定睡眠判断完成。
        final until = DateTime.now().add(const Duration(seconds: 90));
        while (find.textContaining('已生成').evaluate().isEmpty &&
            DateTime.now().isBefore(until)) {
          await tester.runAsync(() async {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          });
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.pumpAndSettle();
        expect(find.textContaining('已生成'), findsOneWidget);
        await tester.runAsync(() async {
          expect(
            await File('$output/reports/config-manifest.json').exists(),
            isTrue,
          );
          final saved = BlueprintDocument.fromJson(
            jsonDecode(await File('$output/blueprint.json').readAsString()),
          );
          expect(ConfigMonitorPlan.resolve(saved).blockers, isEmpty);
        });
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() async {
          if (await root.exists()) await root.delete(recursive: true);
        });
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

Future<void> _review(WidgetTester tester) async {
  final sidebar = find.byType(WorkbenchSidebar);
  final list = find.descendant(of: sidebar, matching: find.byType(ListView));
  for (var attempt = 0; attempt < 14; attempt++) {
    final target = find.descendant(of: sidebar, matching: find.text('审查与生成'));
    if (target.evaluate().isNotEmpty) {
      await tester.ensureVisible(target.first);
      await tester.tap(target.first);
      await tester.pumpAndSettle();
      return;
    }
    await tester.drag(list, const Offset(0, -260));
    await tester.pumpAndSettle();
  }
  fail('组合审查不可见');
}

class _Store implements BlueprintStorePort {
  @override
  Future<BlueprintDocument?> load(String id) async => null;
  @override
  Future<void> save(BlueprintDocument blueprint) async {}
}

class _Picker implements BlueprintFilePickerPort {
  final String input;
  final String repository;
  final String output;
  _Picker(this.input, this.repository, this.output);
  @override
  Future<String?> chooseBlueprintToOpen() async => input;
  @override
  Future<String?> chooseJsonToSave(String suggestedName) async => null;
  @override
  Future<String?> chooseOutputDirectory() async => output;
  @override
  Future<String?> chooseRepositoryDirectory() async => repository;
}

class _Files implements JsonFileAccessPort {
  final String contents;
  _Files(this.contents);
  @override
  Future<String> read(String path) async => contents;
  @override
  Future<void> write(String path, String contents) async {}
}
