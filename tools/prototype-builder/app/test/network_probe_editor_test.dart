import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_builder_app/network_probe_editor.dart';

void main() {
  testWidgets('transport choices are explicit and empty choice cannot apply', (
    tester,
  ) async {
    List<String>? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NetworkProbeEditor(
            blueprint: const BlueprintDocument(
              project: ProjectSpec(id: 'probe', name: 'Probe'),
            ),
            onApply: (values) => selected = values,
          ),
        ),
      ),
    );
    await tester.tap(find.text('添加诊断需求'));
    expect(selected, ['tcp', 'websocket']);
    await tester.tap(find.text('WebSocket'));
    await tester.pump();
    await tester.tap(find.text('添加诊断需求'));
    expect(selected, ['tcp']);
    await tester.tap(find.text('TCP'));
    await tester.pump();
    expect(
      tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
      isNull,
    );
    expect(find.text('至少选择一种传输。'), findsOneWidget);
    await tester.tap(find.text('UDP'));
    await tester.pump();
    await tester.tap(find.text('添加诊断需求'));
    expect(selected, ['udp']);
    expect(find.textContaining('3 秒超时不代表未执行'), findsOneWidget);
    await tester.tap(find.text('UDP'));
    await tester.tap(find.text('KCP'));
    await tester.pump();
    await tester.tap(find.text('添加诊断需求'));
    expect(selected, ['kcp']);
    expect(find.textContaining('票据仅经认证控制面下发'), findsOneWidget);
  });
}
