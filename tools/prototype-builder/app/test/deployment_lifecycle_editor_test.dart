import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_builder_app/architecture_editor_step.dart';
import 'package:prototype_builder_app/blueprint_editing.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 生命周期表单保留启动与就绪两种不同条件，并允许独立清空。
void main() {
  testWidgets(
    'deployment form saves startup and readiness prerequisites separately',
    (tester) async {
      var architecture = const ArchitectureBlueprint(
        deployments: [
          BlueprintObject(
            id: 'deployment.game',
            kind: 'deployment',
            name: '游戏逻辑',
            scope: ScopeKind.deployment,
            attributes: {
              'startAfterRefs': ['deployment.database'],
              'readyAfterRefs': ['deployment.login'],
              'keep': true,
            },
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ArchitectureGraphEditor(
                architecture: architecture,
                collections: const [
                  ArchitectureCollectionSpec(
                    ArchitectureCollection.deployments,
                    '部署单元',
                    ScopeKind.deployment,
                  ),
                ],
                onChanged: (value) => setState(() => architecture = value),
              ),
            ),
          ),
        ),
      );
      Future<void> edit() async {
        await tester.tap(find.byTooltip('编辑部署单元'));
        await tester.pumpAndSettle();
      }

      Future<void> save() async {
        await tester.ensureVisible(find.text('保存对象'));
        await tester.tap(find.text('保存对象'));
        await tester.pumpAndSettle();
      }

      await edit();
      final startup = find.widgetWithText(TextField, '启动前等待的部署');
      final readiness = find.widgetWithText(TextField, '就绪前等待的部署');
      expect(
        tester.widget<TextField>(startup).controller!.text,
        'deployment.database',
      );
      expect(
        tester.widget<TextField>(readiness).controller!.text,
        'deployment.login',
      );
      await tester.enterText(startup, '');
      await tester.enterText(
        readiness,
        'deployment.auth\ndeployment.cache\ndeployment.auth',
      );
      await save();
      expect(
        architecture.deployments.single.attributes.containsKey(
          'startAfterRefs',
        ),
        isFalse,
      );
      expect(architecture.deployments.single.attributes['readyAfterRefs'], [
        'deployment.auth',
        'deployment.cache',
      ]);
      expect(architecture.deployments.single.attributes['keep'], isTrue);
      await edit();
      await tester.enterText(find.widgetWithText(TextField, '就绪前等待的部署'), '');
      await save();
      expect(
        architecture.deployments.single.attributes.containsKey(
          'readyAfterRefs',
        ),
        isFalse,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
