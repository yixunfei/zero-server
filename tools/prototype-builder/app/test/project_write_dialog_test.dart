import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/project_write_dialog.dart';
import 'package:prototype_domain/prototype_domain.dart';

void main() {
  testWidgets('小窗口按缓存参数查看装配和运行配置，检索不改变确认范围', (tester) async {
    final design = RuntimeStarter.localCaches.create(
      const BlueprintDocument(
        project: ProjectSpec(id: 'review-cache', name: '缓存容量'),
      ),
    );
    final deliveries = ServiceAssemblyPlan.resolve(design).deliveries;
    const settings = 'src/main/resources/service-runtime.properties';
    const assembly = 'reports/service-assembly.json';
    final report = ProjectWriteReport(
      outputDirectory: 'D:/${'example/' * 18}project',
      updated: const [settings, assembly, 'blueprint.json'],
      unchanged: List.generate(530, (i) => 'vendor/source-$i.java'),
      ownershipChanged: true,
    );
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await confirmProjectWrite(context, report, deliveries);
            },
            child: const Text('预览'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('预览'));
    await tester.pumpAndSettle();
    final confirm = find.byKey(const ValueKey('confirm-project-write'));
    final initial = tester.getRect(confirm);
    final search = find.byKey(const ValueKey('write-search'));
    await tester.enterText(search, 'MAXENTRIES');
    await tester.pumpAndSettle();
    expect(find.text('显示 2 项'), findsOneWidget);
    expect(find.text(settings), findsOneWidget);
    expect(find.text(assembly), findsOneWidget);
    expect(find.text('blueprint.json'), findsNothing);
    await tester.enterText(search, 'properties');
    await tester.pumpAndSettle();
    expect(find.text('显示 1 项'), findsOneWidget);
    expect(find.text('确认全部变更（3）'), findsOneWidget);
    expect(tester.getRect(confirm), initial);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(result, isTrue);
    expect(tester.takeException(), isNull);
  });
}
