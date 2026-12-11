import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/service_call_editor.dart';
import 'package:prototype_domain/prototype_domain.dart';

void main() {
  BlueprintDocument design() {
    var b = BlueprintDocument(
      project: const ProjectSpec(id: 'calls', name: '服务调用'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline().toJson(),
      },
    );
    for (final id in ['alpha', 'beta']) {
      b = const ServiceDesignEditing().save(
        b,
        ServiceDesign(
          role: BlueprintObject(
            id: 'role.$id',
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

  testWidgets('在现有流程添加/修正/编辑/移除调用，取消不写入且稳定引用保留', (tester) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var b = design();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: ServiceCallEditor(
                blueprint: b,
                selectedService: 'role.alpha',
                onChanged: (value) => setState(() => b = value),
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

    await tap(find.text('添加服务调用'));
    await tap(find.text('保存调用'));
    expect(find.text('请明确选择调用的两个服务。'), findsOneWidget);
    expect(b.architecture.links, isEmpty);
    await tap(find.byType(DropdownButtonFormField<String>).last);
    await tap(find.text('beta').last);
    await tester.enterText(
      find.byKey(const ValueKey('service-call-operations')),
      'read, submit',
    );
    await tap(find.text('保存调用'));
    final id = b.architecture.links.single.id;
    expect(ServiceCallLink.read(b.architecture.links.single)!.operations, {
      'read',
      'submit',
    });
    expect(find.text('alpha → beta'), findsOneWidget);
    await tap(find.text('修改调用'));
    await tester.enterText(
      find.byKey(const ValueKey('service-call-operations')),
      'read, read',
    );
    await tap(find.text('保存调用'));
    expect(find.textContaining('不重复'), findsOneWidget);
    await tap(find.text('取消'));
    expect(ServiceCallLink.read(b.architecture.links.single)!.operations, {
      'read',
      'submit',
    });
    await tap(find.text('修改调用'));
    await tester.enterText(
      find.byKey(const ValueKey('service-call-operations')),
      'status',
    );
    await tap(find.text('保存调用'));
    expect(b.architecture.links.single.id, id);
    expect(ServiceCallLink.read(b.architecture.links.single)!.operations, {
      'status',
    });
    await tap(find.text('修改调用'));
    await tap(find.byKey(const ValueKey('service-call-transport')));
    await tap(find.text(ServiceCallTransport.kafka.label).last);
    expect(find.textContaining('需要两个独立进程和Kafka部署材料'), findsOneWidget);
    await tap(find.byKey(const ValueKey('service-call-semantics')));
    await tap(find.text(ServiceOperationSemantics.readOnly.label).last);
    await tap(find.text('保存调用'));
    final remote = ServiceCallLink.read(b.architecture.links.single)!;
    expect(remote.id, id);
    expect(remote.transport, ServiceCallTransport.kafka);
    expect(remote.semantics, ServiceOperationSemantics.readOnly);
    expect(ServiceAssemblyPlan.resolve(b).valid, isFalse);
    await tap(find.text('修改调用'));
    expect(find.text(ServiceCallTransport.kafka.label), findsOneWidget);
    expect(find.text(ServiceOperationSemantics.readOnly.label), findsOneWidget);
    await tap(find.text('取消'));
    await tap(find.text('移除此调用'));
    expect(b.architecture.links, isEmpty);
    expect(b.architecture.roles, hasLength(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('状态操作用名称勾选，稳定声明保留，失效绑定明确修正', (tester) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var b = const ServiceStateEditing().add(
      design(),
      owner: 'role.beta',
      name: '共享记录',
    );
    b = const ServiceCallEditing().add(
      b,
      source: 'role.alpha',
      target: 'role.beta',
      operations: ['commit'],
      transport: ServiceCallTransport.kafka,
      semantics: ServiceOperationSemantics.idempotentWrite,
    );
    final original = b.architecture.links.single;
    var mounting = 0;
    Future<void> mount() => tester.pumpWidget(
      MaterialApp(
        key: ValueKey(mounting++),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: ServiceCallEditor(
                blueprint: b,
                selectedService: 'role.alpha',
                onChanged: (value) => setState(() => b = value),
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

    await mount();
    await tap(find.text('修改调用'));
    await tap(find.byKey(const ValueKey('service-call-state')));
    await tap(find.text('共享记录').last);
    expect(find.text(ServiceCallLink.stateRoutingDescription), findsOneWidget);
    await tap(find.text('保存调用'));
    expect(b.architecture.links.single.id, original.id);
    expect(b.architecture.links.single.name, original.name);
    expect(
      ServiceCallLink.read(b.architecture.links.single)!.stateDomainRef,
      'data.state1',
    );
    expect(find.text('调用所负责的状态：共享记录'), findsOneWidget);
    expect(find.text(ServiceCallLink.assemblyDescription), findsOneWidget);
    expect(find.textContaining('运行接线未完成'), findsNothing);
    expect(find.text('此关系可调用的操作：提交变更'), findsOneWidget);
    await tap(find.text('修改调用'));
    expect(find.text(ServiceCallLink.remoteDescription), findsOneWidget);
    await tap(find.byKey(const ValueKey('service-call-operation-receipt')));
    await tap(find.text('保存调用'));
    expect(ServiceCallLink.read(b.architecture.links.single)!.operations, {
      'commit',
      'receipt',
    });
    expect(find.text('此关系可调用的操作：提交变更、查询原结果'), findsOneWidget);
    await tap(find.text('修改调用'));
    await tap(find.byKey(const ValueKey('service-call-operation-commit')));
    await tap(find.text('保存调用'));
    expect(ServiceCallLink.read(b.architecture.links.single)!.operations, {
      'receipt',
    });
    expect(find.text('此关系可调用的操作：查询原结果'), findsOneWidget);
    await tap(find.text('调用详情'));
    expect(find.text(ServiceCallLink.stateResponsibility), findsOneWidget);
    final removed = const ServiceStateEditing().remove(b, 'data.state1');
    expect(
      removed.architecture.links.single.toJson(),
      b.architecture.links.single.toJson(),
    );
    b = removed;
    await mount();
    await tester.pumpAndSettle();
    expect(find.textContaining('原状态域已失效，请修正'), findsOneWidget);
    await tap(find.text('修改调用'));
    expect(find.text('原状态域已失效或不归目标服务负责，请修正'), findsOneWidget);
    await tap(find.byKey(const ValueKey('service-call-state')));
    await tap(find.text('未绑定状态域').last);
    await tap(find.text('保存调用'));
    expect(
      ServiceCallLink.read(b.architecture.links.single)!.stateDomainRef,
      isNull,
    );
    expect(b.architecture.links.single.refs, [
      'role.alpha',
      'role.beta',
      ServiceCallLink.read(original)!.brokerRef,
    ]);
    expect(ServiceCallLink.read(b.architecture.links.single)!.operations, {
      'receipt',
    });
    expect(find.text('此关系可调用的操作：receipt'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('状态显示不猜测自定义操作，损坏及未知声明明确保留', () {
    for (final value in [
      null,
      'commit',
      <String>[],
      [''],
      [1],
      ['commit', 'commit'],
    ]) {
      expect(
        ServiceCallLink.operationSummary(value, stateBound: true),
        '声明无效，请在详情修正',
      );
    }
    expect(
      ServiceCallLink.operationSummary(['commit', 'future'], stateBound: true),
      '提交变更、未识别的状态操作，请在详情修正',
    );
    expect(
      ServiceCallLink.operationSummary(['commit', 'future'], stateBound: false),
      'commit、future',
    );
  });
}
