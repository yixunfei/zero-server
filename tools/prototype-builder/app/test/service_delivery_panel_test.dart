import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/generation_outcome.dart';
import 'package:prototype_builder_app/service_delivery_panel.dart';
import 'package:prototype_domain/prototype_domain.dart';

void main() {
  testWidgets('按实例追溯有效容量、实现、文件与当前设计的写入边界', (tester) async {
    final doc = RuntimeStarter.localCaches.create(
      const BlueprintDocument(
        project: ProjectSpec(id: 'review', name: 'Review'),
      ),
    );
    final assembly = ServiceAssemblyPlan.resolve(doc);
    final binding = ServiceAssemblyPlan.localCacheBindingFor('cache-fast');
    final report = GenerationOutcome(
      blueprint: doc,
      report: ProjectWriteReport(
        outputDirectory: 'out',
        unchanged: binding.generatedFiles,
      ),
      repositoryDirectory: 'source',
      planOnly: false,
      completedAt: DateTime.now(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ServiceDeliveryPanel(
              assembly: assembly,
              blueprint: doc,
              outcome: report,
              reviewed: true,
            ),
          ),
        ),
      ),
    );
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.textContaining('能力与生成文件'));
    await tester.enterText(
      find.byKey(const ValueKey('delivery-search')),
      'cache-fast',
    );
    await tester.pumpAndSettle();
    expect(find.text('cache-reference'), findsNothing);
    expect(find.text('zero-cache'), findsOneWidget);
    await tap(
      find.descendant(
        of: find.byKey(ValueKey('delivery:${binding.contractRef}')),
        matching: find.text('cache-fast'),
      ),
    );
    expect(
      find.textContaining(
        '已写入或保留  ${binding.generatedFiles.single}',
        findRichText: true,
      ),
      findsWidgets,
    );
    await tap(find.textContaining('有效配置与来源'));
    expect(
      find.textContaining(
        'runtime.cache.local.maxEntries = 128',
        findRichText: true,
      ),
      findsWidgets,
    );
    expect(
      find.textContaining('module:cache-fast', findRichText: true),
      findsWidgets,
    );
    expect(find.textContaining('运行待验证'), findsOneWidget);
  });
}
