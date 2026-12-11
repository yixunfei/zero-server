import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_builder_app/owner_state_editor.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

void main() {
  testWidgets('owner buttons select shared static and Nacos contracts', (
    tester,
  ) async {
    BlueprintDocument? current;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OwnerStateEditor(
            onApply: (nacos) {
              current = const OwnerStateRequirementUseCase().apply(
                const BlueprintDocument(
                  project: ProjectSpec(id: 'owner-ui', name: 'Owner UI'),
                ),
                nacos: nacos,
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('添加静态精确路由原型'));
    expect(
      OwnerStatePlan.resolve(current!).profileId,
      ownerStateStaticProfileId,
    );
    expect(OwnerStatePlan.resolve(current!).blockers, isEmpty);
    await tester.tap(find.text('添加 Nacos 精确发现原型'));
    expect(
      OwnerStatePlan.resolve(current!).profileId,
      ownerStateNacosProfileId,
    );
    expect(OwnerStatePlan.resolve(current!).blockers, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
