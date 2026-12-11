import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:prototype_builder_app/service_source_review_dialog.dart';

void main() {
  testWidgets('来源审查显示差异，取消保留，显式应用才返回确认', (tester) async {
    BlueprintDocument document(String digest) => BlueprintDocument(
      project: const ProjectSpec(id: 'review', name: 'Review'),
      bindings: [
        ProviderBinding(
          contractRef: 'contract.service.local.customBusiness',
          providerId: 'repository.service.customBusiness',
          moduleId: digest.startsWith('a')
              ? 'zero-core'
              : 'zero-runtime-bootstrap',
        ),
      ],
      artifacts: [
        ArtifactSource(
          kind: SourceKind.local,
          id: 'repository.working-tree',
          version: '0.1.2',
          digest: digest,
          license: 'MIT',
        ),
      ],
    );
    final original = document('a' * 64);
    final candidate = document('b' * 64);
    final review = RepositorySourceReview(
      original: original,
      candidate: candidate,
      modules: ['zero-core'],
    );
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await confirmServiceSourceReview(context, review);
              },
              child: const Text('review'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('review'));
    await tester.pumpAndSettle();
    expect(find.textContaining('源码摘要与原记录不同'), findsOneWidget);
    expect(find.textContaining('变更 1 项既有绑定'), findsOneWidget);
    expect(result, isNull);
    await tester.tap(find.text('取消，保留原绑定'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
    expect(original.artifacts.single.digest, 'a' * 64);
    await tester.tap(find.text('review'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('apply-service-source-review')));
    await tester.pumpAndSettle();
    expect(result, isTrue);
    expect(review.apply(original).artifacts.single.digest, 'b' * 64);
  });
}
