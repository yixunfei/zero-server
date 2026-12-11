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
  for (final configLive in [false, true]) {
    testWidgets(
      'workbench generates imported operations configLive=$configLive',
      (tester) async {
        final root = await tester.runAsync(
          () => Directory.systemTemp.createTemp('zero-monitor-workbench-'),
        );
        final repository = Directory('../../..').absolute.path;
        final blueprint = configLive
            ? const ConfigOperationsRequirementUseCase().apply(
                const BlueprintDocument(
                  project: ProjectSpec(id: 'config-ops', name: 'Config'),
                ),
                ConfigCsvSchema.parse(configCsvExample),
                LocalOperationsSchema.parse('{}'),
              )
            : const LocalOperationsRequirementUseCase().apply(
                const BlueprintDocument(
                  project: ProjectSpec(id: 'monitor', name: 'Monitor'),
                ),
                LocalOperationsSchema.parse('{}'),
              );
        final input = File('${root!.path}/input.json');
        final output = '${root.path}/output';
        Future<void>? generation;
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
          expect(find.textContaining('本机运维组合'), findsWidgets);
          final button = find.text('选择源码与输出目录');
          await tester.ensureVisible(button);
          final action = tester
              .widget<FilledButton>(
                find.ancestor(of: button, matching: find.byType(FilledButton)),
              )
              .onPressed;
          // 等待真实按钮接线的任务；只await tap并不能等待异步生成，
          // FakeAsync中反复pump还会改变真实IO完成回调的推进方式。
          expect(action, isA<Future<void> Function()>());
          await tester.runAsync(() async {
            generation = (action as Future<void> Function())();
            await generation!.timeout(const Duration(seconds: 20));
          });
          final expected = configLive ? '已生成配置在线重载' : '已生成同一 JVM 的维护开关';
          await tester.pumpAndSettle();
          expect(find.textContaining('生成失败：'), findsNothing);
          expect(find.textContaining(expected), findsOneWidget);
          await tester.runAsync(() async {
            expect(
              await File('$output/observability/dashboard.json').exists(),
              isTrue,
            );
            final saved = BlueprintDocument.fromJson(
              jsonDecode(await File('$output/blueprint.json').readAsString()),
            );
            expect(
              configLive
                  ? ConfigOperationsPlan.resolve(saved).blockers
                  : LocalOperationsPlan.resolve(saved).blockers,
              isEmpty,
            );
          });
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(() async {
            // 验收超时仍失败。额外等待仅用于清理，不与正在写盘的任务
            // 并发删除；若任务仍未结束则抛错并保留目录供诊断。
            if (generation != null) {
              await generation!.timeout(const Duration(seconds: 20));
            }
            if (await root.exists()) await root.delete(recursive: true);
          });
        }
      },
    );
  }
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
