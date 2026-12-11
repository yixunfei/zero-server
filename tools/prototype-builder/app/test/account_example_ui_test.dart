import 'requirements_progressive_helpers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_builder_app/main.dart';

void main() {
  testWidgets(
    'account example is available and keeps its declared recovery boundary',
    (tester) async {
      await tester.pumpWidget(const PrototypeBuilderApp());
      await openPrototypeExamples(tester);
      final button = find.text('账号登录 + Redis token + 房间');
      await tester.scrollUntilVisible(
        button,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.textContaining('独立登录服通过账号密码认证'), findsOneWidget);
      expect(find.textContaining('账号可恢复；房间状态仍在游戏进程内存中'), findsOneWidget);
    },
  );
}
