import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/architecture_board.dart';
import 'package:prototype_builder_app/architecture_board_model.dart';
import 'package:prototype_domain/prototype_domain.dart';

BlueprintDocument _legacy({required bool kafka}) {
  const editing = ServiceDesignEditing();
  var design = BlueprintDocument(
    schemaVersion: ModuleInstanceSpec.schemaVersion,
    project: const ProjectSpec(id: 'legacy-state', name: '旧状态调用'),
    extensions: {
      RuntimeBoundary.extensionKey: RuntimeBoundary.serverOnly()
          .copyWith(deployment: kafka
              ? ServerDeployment.singleMachine : ServerDeployment.singleProcess)
          .toJson(),
    },
  );
  for (final name in ['发起职责', '原权威职责']) {
    design = editing.add(design, ServiceRuntimeLocation.server, name: name);
    final role = design.architecture.roles.last.id;
    design = editing.placeInProcess(design, roleId: role,
        processId: kafka ? 'process.${role.split('.').last}' : 'process.main');
  }
  design = editing.configureEndpoint(design, roleId: 'role.service1',
      transport: 'tcp', enabled: true);
  design = const ServiceStateEditing().add(design,
      owner: 'role.service2', name: '持久状态');
  return const ServiceCallEditing().add(design, source: 'role.service1',
      target: 'role.service2', operations: const ['commit', 'receipt'],
      semantics: ServiceOperationSemantics.idempotentWrite,
      transport: kafka ? ServiceCallTransport.kafka : ServiceCallTransport.inProcess,
      stateDomainRef: design.architecture.dataDomains.single.id);
}

void main() {
  testWidgets('画板确认后拆分旧同进程权威状态关系并可以撤销与重做',
      (tester) => _confirmMigration(tester, kafka: false));
  testWidgets('画板预览原 Kafka 和进程并拆分权威状态关系',
      (tester) => _confirmMigration(tester, kafka: true));
}

Future<void> _confirmMigration(WidgetTester tester, {required bool kafka}) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final initial = (blueprint: _legacy(kafka: kafka), view: const <String, dynamic>{});
    var snapshot = initial;
    final history = BoardHistory()..synchronize(initial);
    final id = initial.blueprint.architecture.links.single.id;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (context, setState) => ArchitectureBoard(
        snapshot: snapshot,
        initialTarget: boardTarget(BoardSection.link, id),
        plan: const CompositionPlan(),
        readiness: const GenerationReadiness(),
        serviceAssembly: () => ServiceAssemblyPlan.resolve(snapshot.blueprint),
        canUndo: history.canUndo,
        canRedo: history.canRedo,
        onChanged: (next) {
          history.record(snapshot, next);
          setState(() => snapshot = next);
        },
        onServiceSelected: (_) {},
        onOpenReviewIssue: (_) {},
        onOpenForm: (_) {},
        onReview: () {},
        onUndo: () => setState(() => snapshot = history.undo()!),
        onRedo: () => setState(() => snapshot = history.redo()!),
      ),
    ))));
    await tester.pumpAndSettle();

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    final button = find.byKey(ValueKey('board-preview-state-call-migration:$id'));
    await tap(button);
    expect(find.textContaining('状态域 data.state1'), findsOneWidget);
    expect(find.text('提交原意图 · $id'), findsOneWidget);
    expect(find.text('查询原结果 · link.call2'), findsOneWidget);
    if (kafka) {
      expect(find.text('process.service1 → process.service2 · Kafka component.kafka1'), findsOneWidget);
      expect(find.textContaining('只读收据材料'), findsOneWidget);
    }
    await tap(find.widgetWithText(TextButton, '取消'));
    expect(snapshot, initial);
    await tap(button);
    await tap(find.byKey(const ValueKey('board-confirm-state-call-migration')));
    final migrated = snapshot;
    final expected = const LegacyStateCallMigration()
        .preview(initial.blueprint, linkId: id)
        .accept(initial.blueprint);
    expect(const BlueprintCodec().encode(migrated.blueprint),
        const BlueprintCodec().encode(expected));
    final calls = ServiceAssemblyPlan.resolve(migrated.blueprint).calls;
    expect(calls.map((call) => call.typedStateOwner?.operation), PortStateOperation.values);
    if (kafka) {
      expect(calls.map((call) => call.brokerRef).toSet(), {'component.kafka1'});
    }
    await tap(find.byTooltip('撤销画板编辑'));
    expect(snapshot, initial);
    await tap(find.byTooltip('重做画板编辑'));
    expect(snapshot, migrated);
}
