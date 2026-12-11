import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/architecture_relationship_editor.dart';
import 'package:prototype_domain/prototype_domain.dart';

import '../../packages/prototype-application/test/support/service_process_blueprint.dart';

void main() {
  testWidgets('HTTPS POST 选择已有端口，修正无效配置后保存和重开', (tester) async {
    final migrated = const ModuleEditing()
        .previewMigration(twoProcesses())
        .upgraded!;
    final declared = const ServiceOperationLinkEditing().declare(
      migrated,
      'role.beta',
      SaveOperationContract(
        const BlueprintObject(
          id: 'protocol.inspect',
          kind: 'protocol',
          name: '读取',
          scope: ScopeKind.project,
          attributes: {
            'kind': OperationContract.kind,
            'version': 1,
            'operation': 'inspect',
            'semantics': 'readOnly',
            'request': [
              {'name': 'key', 'type': 'text'},
            ],
            'response': [
              {'name': 'value', 'type': 'text'},
            ],
            'errors': [],
          },
        ),
      ),
    );
    BlueprintDocument? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ArchitectureRelationshipEditor(
            blueprint: declared.blueprint,
            initialType: ArchitectureInterface.http,
            initialEnds: (source: 'role.alpha', target: 'role.beta'),
            onSaved: (next) => saved = next,
            onCancel: () {},
          ),
        ),
      ),
    );
    Future<void> tap(Finder widget) async {
      await tester.ensureVisible(widget);
      await tester.tap(widget);
      await tester.pumpAndSettle();
    }

    Finder field(String key) => find.byKey(ValueKey(key));
    await tap(field('board-interface-http-runtime'));
    await tap(field('请求方法'));
    await tap(find.text('POST').last);
    await tap(field('board-https-operation-port'));
    await tap(find.textContaining(declared.providePortId).last);
    expect(find.textContaining('请求字段：key (text)'), findsOneWidget);
    expect(field('接收方只读业务操作'), findsNothing);
    expect(find.textContaining('来源：直连默认值 1500 毫秒'), findsOneWidget);
    await tester.enterText(field('请求期限（毫秒）'), '1200');
    await tester.pump();
    expect(find.text('来源：本关系填写的期限'), findsOneWidget);
    await tester.enterText(field('接口路径'), '/inspect');
    await tester.enterText(field('接收端端口'), '70000');
    await tap(find.text('保存接口关系'));
    expect(saved, isNull);
    expect(find.textContaining('固定接收端端口'), findsOneWidget);
    await tester.enterText(field('接收端端口'), '28443');
    await tap(find.text('保存接口关系'));
    final reopened = const BlueprintCodec().decode(
      const BlueprintCodec().encode(saved!),
    );
    final call = ServiceAssemblyPlan.resolve(reopened).calls.single;
    expect(call.transport, ServiceCallTransport.https);
    expect(call.operationContract?.id, 'protocol.inspect');
    expect(call.direct?.path, '/inspect');
    expect(call.direct?.port, 28443);
    expect(call.direct?.timeoutMillis, 1200);
    expect(reopened.architecture.ports, hasLength(2));
  });
}
