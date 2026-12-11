import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_builder_app/blueprint_file_actions.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

void main() {
  testWidgets('latest operation error replaces success without a queued exit', (
    tester,
  ) async {
    final store = _Store();
    await tester.pumpWidget(
      PrototypeBuilderApp(fileActions: BlueprintFileActions(store: store)),
    );
    try {
      await tester.tap(find.byTooltip('保存草稿'));
      await tester.pumpAndSettle();
      expect(find.text('草稿已保存到用户配置目录。'), findsOneWidget);

      store.failure = StateError('controlled-save-error');
      await tester.tap(find.byTooltip('保存草稿'));
      await tester.pump();
      expect(find.textContaining('保存失败：'), findsOneWidget);
      expect(find.text('草稿已保存到用户配置目录。'), findsNothing);

      // 替换动画尚未结束便离开工作台，旧通知不能留下跨组件回调。
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(store.saves, 2);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('save finishing after workbench disposal does not notify', (
    tester,
  ) async {
    final store = _Store()..pending = Completer<void>();
    await tester.pumpWidget(
      PrototypeBuilderApp(fileActions: BlueprintFileActions(store: store)),
    );
    await tester.tap(find.byTooltip('保存草稿'));
    await tester.pump();
    expect(store.saves, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    store.pending!.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(SnackBar), findsNothing);
  });
}

class _Store implements BlueprintStorePort {
  int saves = 0;
  Object? failure;
  Completer<void>? pending;

  @override
  Future<BlueprintDocument?> load(String id) async => null;

  @override
  Future<void> save(BlueprintDocument blueprint) async {
    saves++;
    if (failure case final Object error) throw error;
    await pending?.future;
  }
}
