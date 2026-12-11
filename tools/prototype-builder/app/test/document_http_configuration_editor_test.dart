import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/document_http_configuration_editor.dart';
import 'package:prototype_domain/prototype_domain.dart';

void main() {
  testWidgets(
    'single HTTP project edits actual budget without requiring service override concepts',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 894);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var blueprint = const BlueprintDocument(
        project: ProjectSpec(id: 'http', name: 'HTTP'),
      );
      const path = 'runtime.documentHttp.transportTimeoutMillis';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => SingleChildScrollView(
                child: DocumentHttpConfigurationEditor(
                  blueprint: blueprint,
                  focusedIssue: const Diagnostic(
                    code: 'HTTP-CONFIG-02',
                    severity: DiagnosticSeverity.error,
                    path: 'configuration.$path',
                    explanation: 'invalid',
                    blocking: true,
                  ),
                  onChanged: (value) => setState(() => blueprint = value),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final input = find.byKey(const ValueKey('parameter-input:$path'));
      expect(input.hitTestable(), findsOneWidget);
      expect(find.text('为当前服务单独设置'), findsNothing);
      expect(find.text('允许各服务单独覆盖这个项目值'), findsNothing);
      await tester.enterText(input, '100');
      await tester.pumpAndSettle();
      expect(
        DocumentHttpRuntimeConfiguration.resolve(blueprint).valid,
        isFalse,
      );
      expect(find.text('HTTP输入与响应阶段期限不能小于文档执行响应期限。'), findsOneWidget);
      await tester.enterText(input, '4000');
      await tester.pumpAndSettle();
      expect(DocumentHttpRuntimeConfiguration.resolve(blueprint).valid, isTrue);
      expect(blueprint.configuration.single.scope, ScopeKind.project);
      expect(blueprint.configuration.single.scopeRef, 'http');
      expect(blueprint.architecture.roles, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
