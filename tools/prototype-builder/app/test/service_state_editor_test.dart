import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/service_state_editor.dart';
import 'package:prototype_domain/prototype_domain.dart';

BlueprintDocument design() {
  var b = BlueprintDocument(
    project: const ProjectSpec(id: 'editor', name: '职责'),
  );
  for (final id in ['alpha', 'beta']) {
    b = const ServiceDesignEditing().save(
      b,
      ServiceDesign(
        role: BlueprintObject(
          id: 'service.$id',
          kind: 'role',
          name: id,
          scope: ScopeKind.role,
        ),
        location: ServiceRuntimeLocation.server,
        features: [],
      ),
    );
  }
  return b;
}

void main() {
  testWidgets('职责中添加/纠错/改名/改归属/取消/移除，无业务能力前置', (tester) async {
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var b = design();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: ServiceStateEditor(
                blueprint: b,
                selectedService: 'service.alpha',
                onChanged: (next) => setState(() => b = next),
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.byKey(const ValueKey('service-state-add')));
    await tester.enterText(
      find.byKey(const ValueKey('service-state-name')),
      '',
    );
    await tap(find.text('保存数据域'));
    expect(find.textContaining('1至128字符'), findsOneWidget);
    expect(b.architecture.dataDomains, isEmpty);
    await tester.enterText(
      find.byKey(const ValueKey('service-state-name')),
      '业务快照',
    );
    await tap(find.text('保存数据域'));
    final id = b.architecture.dataDomains.single.id;
    expect(find.text('负责服务：alpha'), findsOneWidget);
    expect(
      b.architecture.roles.every(
        (r) => ServiceDesign.read(r)!.features.isEmpty,
      ),
      isTrue,
    );
    await tap(find.text('修改状态归属'));
    await tester.enterText(
      find.byKey(const ValueKey('service-state-name')),
      '暂不保存',
    );
    await tap(find.text('取消'));
    expect(b.architecture.dataDomains.single.name, '业务快照');
    await tap(find.text('修改状态归属'));
    await tester.enterText(
      find.byKey(const ValueKey('service-state-name')),
      '共享状态',
    );
    await tap(find.byKey(const ValueKey('service-state-owner')));
    await tap(find.text('beta').last);
    await tap(find.text('高级：稳定引用与数据代际'));
    await tester.enterText(
      find.byKey(const ValueKey('service-state-generation')),
      '-1',
    );
    await tap(find.text('保存数据域'));
    expect(find.textContaining('数据代际需要非负整数'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('service-state-generation')),
      '0',
    );
    await tap(find.text('保存数据域'));
    expect(b.architecture.dataDomains.single.id, id);
    expect(find.text('负责服务：beta'), findsOneWidget);
    await tap(find.text('移除此声明'));
    expect(b.architecture.dataDomains, isEmpty);
    expect(b.architecture.components, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('失效旧声明保留并解释，不用未知ID冒充已接通能力', (tester) async {
    final json =
        jsonDecode(
              jsonEncode(
                const ServiceStateEditing()
                    .add(design(), owner: 'service.alpha', name: '旧状态')
                    .toJson(),
              ),
            )
            as Map<String, dynamic>;
    ((json['architecture'] as Map)['dataDomains'] as List)
            .single['attributes']['provider'] =
        'unknown';
    final b = BlueprintDocument.fromJson(json);
    var writes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ServiceStateEditor(
              blueprint: b,
              selectedService: null,
              onChanged: (_) => writes++,
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('原声明保留'), findsOneWidget);
    expect(find.text('修改状态归属'), findsNothing);
    expect(writes, 0);
    expect(b.architecture.dataDomains.single.attributes['provider'], 'unknown');
  });
}
