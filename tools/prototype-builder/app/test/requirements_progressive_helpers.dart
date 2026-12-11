import 'package:flutter_test/flutter_test.dart';

/// 与用户相同地展开旧样例入口，不直接调用业务回调或改蓝图。
Future<void> openPrototypeExamples(WidgetTester tester) async {
  final title = find.text('已有原型样例（按需展开）');
  await tester.ensureVisible(title);
  await tester.pumpAndSettle();
  await tester.tap(title);
  await tester.pumpAndSettle();
}
