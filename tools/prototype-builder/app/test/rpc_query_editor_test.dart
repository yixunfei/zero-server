import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_builder_app/rpc_query_editor.dart';

void main() {
  testWidgets('explicit action and authentication/deadline explanation', (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: RpcQueryEditor(onApply: () => calls++))));
    expect(find.textContaining('外部认证 Kafka'), findsOneWidget);
    expect(find.textContaining('配置与策略'), findsOneWidget);
    expect(find.textContaining('最终值和来源'), findsOneWidget);
    expect(find.textContaining('3 秒'), findsNothing);
    expect(find.textContaining('不自动重试'), findsOneWidget);
    expect(find.textContaining('超时不代表服务端未执行'), findsOneWidget);
    expect(calls, 0);
    await tester.tap(find.text('添加 RPC 查询需求'));
    expect(calls, 1);
  });
}
