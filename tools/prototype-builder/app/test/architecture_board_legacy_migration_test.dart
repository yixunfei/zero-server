import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/architecture_board.dart';
import 'package:prototype_builder_app/architecture_board_model.dart';
import 'package:prototype_domain/prototype_domain.dart';

BlueprintDocument _legacyCall({
  bool kafka = false,
  bool discover = false,
  bool http = false,
  bool grpc = false,
  bool https = false,
}) {
  const editing = ServiceDesignEditing();
  final crossProcess = kafka || http || grpc;
  var source = BlueprintDocument(
    schemaVersion: ModuleInstanceSpec.schemaVersion,
    project: const ProjectSpec(id: 'legacy-inspect', name: '旧调用'),
    extensions: {
      RuntimeBoundary.extensionKey: RuntimeBoundary.serverOnly()
          .copyWith(
            deployment: crossProcess
                ? ServerDeployment.singleMachine
                : ServerDeployment.singleProcess,
          )
          .toJson(),
    },
  );
  for (final name in ['发起职责', '接收职责']) {
    source = editing.add(source, ServiceRuntimeLocation.server, name: name);
    source = editing.placeInProcess(
      source,
      roleId: source.architecture.roles.last.id,
      processId: crossProcess && source.architecture.roles.length == 2
          ? 'process.receiver'
          : 'process.main',
    );
  }
  source = editing.configureEndpoint(
    source,
    roleId: 'role.service1',
    transport: 'tcp',
    enabled: true,
  );
  if (discover) {
    source = editing.configureEndpoint(
      source,
      roleId: 'role.service2',
      transport: 'tcp',
      enabled: true,
    );
    for (final id in ['role.service1', 'role.service2']) {
      source = editing.configureNacosDiscovery(
        source,
        roleId: id,
        enabled: true,
      );
    }
  }
  final encrypted = grpc || https;
  source = http || grpc
      ? const ArchitectureDependencyEditing().saveInterface(
          source,
          type: grpc ? ArchitectureInterface.grpc : ArchitectureInterface.http,
          source: 'role.service1',
          target: 'role.service2',
          name: '旧接口读取',
          protocol: grpc
              ? 'TLS'
              : https
              ? 'HTTPS'
              : 'HTTP',
          method: grpc ? 'Inspect' : 'POST',
          path: '/technical/inspect',
          service: 'technical.Legacy',
          listenAddress: encrypted ? '127.0.0.1' : '',
          destination: encrypted ? 'localhost' : '',
          outboundMaterial: encrypted ? 'inspect-client' : '',
          inboundMaterial: encrypted ? 'inspect-server' : '',
          port: 41844,
          timeoutMillis: 2500,
          assemble: true,
          operation: 'inspect',
          returnDirectly: http,
        )
      : const ServiceCallEditing().add(
          source,
          source: 'role.service1',
          target: 'role.service2',
          operations: ['inspect'],
          transport: kafka
              ? ServiceCallTransport.kafka
              : ServiceCallTransport.inProcess,
          semantics: ServiceOperationSemantics.readOnly,
          discoverTarget: discover,
          retryReadOnly: discover,
        );
  return const ArchitecturePortEditing().apply(
    source,
    SaveOperationContract(
      const BlueprintObject(
        id: 'protocol.inspect',
        kind: 'protocol',
        name: '检查',
        scope: ScopeKind.project,
        attributes: {
          'kind': 'operationContract',
          'version': 1,
          'operation': 'inspect',
          'semantics': 'readOnly',
          'request': [],
          'response': [],
          'errors': [],
        },
      ),
    ),
    base: source,
  );
}

void main() {
  for (final (kafka, discover, http, grpc, https) in [
    (false, false, false, false, false),
    (true, false, false, false, false),
    (true, true, false, false, false),
    (false, false, true, false, false),
    (false, false, true, false, true),
    (false, false, false, true, false),
  ]) {
    final label = grpc
        ? 'gRPC TLS '
        : http
        ? (https ? 'HTTPS ' : '回环 HTTP ')
        : discover
        ? '发现和重试 Kafka '
        : kafka
        ? '固定 Kafka '
        : '';
    testWidgets('画板$label旧调用显式选择契约，取消保留，确认可撤销重做', (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final initial = (
        blueprint: _legacyCall(
          kafka: kafka,
          discover: discover,
          http: http,
          grpc: grpc,
          https: https,
        ),
        view: const <String, dynamic>{},
      );
      var snapshot = initial;
      final history = BoardHistory()..synchronize(initial);
      final link = initial.blueprint.architecture.links.single.id;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ArchitectureBoard(
                snapshot: snapshot,
                initialTarget: boardTarget(BoardSection.link, link),
                plan: const CompositionPlan(),
                readiness: const GenerationReadiness(),
                serviceAssembly: () =>
                    ServiceAssemblyPlan.resolve(snapshot.blueprint),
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
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Future<void> preview() async {
        await tap(find.byKey(ValueKey('board-preview-call-migration:$link')));
        final confirm = find.byKey(
          const ValueKey('board-confirm-call-migration'),
        );
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        await tap(find.byKey(const ValueKey('board-call-migration-contract')));
        await tap(find.text('protocol.inspect · v1').last);
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey('board-call-migration-ports')),
              )
              .data,
          'port.role.service1.consume → port.role.service2.provide',
        );
        if (kafka) {
          expect(
            find.textContaining('Kafka 节点 component.kafka1'),
            findsOneWidget,
          );
        }
        if (discover) {
          expect(find.text('继续按两端既有 Nacos 发现设置选路。'), findsOneWidget);
          expect(find.text('保留调用职责的只读安全重试预算。'), findsOneWidget);
        }
        if (http) {
          expect(
            find.textContaining(
              '${https ? 'HTTPS' : 'HTTP'} /technical/inspect、端口 41844',
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byType(AlertDialog),
              matching: find.text(ServiceCallLink.returnDirectlyDescription),
            ),
            findsOneWidget,
          );
        }
        if (grpc) {
          expect(
            find.textContaining('gRPC TLS /technical.Legacy/Inspect'),
            findsOneWidget,
          );
        }
        if (grpc || https) {
          expect(find.text('监听 127.0.0.1，目标 localhost。'), findsOneWidget);
          expect(find.text('出站材料 inspect-client'), findsOneWidget);
          expect(find.text('入站材料 inspect-server'), findsOneWidget);
        }
      }

      await preview();
      await tap(find.widgetWithText(TextButton, '取消'));
      expect(snapshot, initial);
      await preview();
      await tap(find.byKey(const ValueKey('board-confirm-call-migration')));
      final migrated = snapshot;
      final route = ServiceAssemblyPlan.resolve(
        migrated.blueprint,
      ).calls.single;
      expect(route.id, link);
      expect(route.operationContract?.id, 'protocol.inspect');
      expect(route.source, 'role.service1');
      expect(route.target, 'role.service2');
      expect(route.brokerRef, kafka ? 'component.kafka1' : null);
      expect(route.discoverTarget, discover);
      expect(route.retryReadOnly, discover);
      expect(route.returnsDirectly, http);
      if (grpc) {
        expect(route.direct?.transport, ServiceCallTransport.grpcTls);
        expect(route.direct?.destination, 'localhost');
      }
      if (https) {
        expect(route.direct?.transport, ServiceCallTransport.https);
        expect(route.direct?.destination, 'localhost');
      }
      await tap(find.byTooltip('撤销画板编辑'));
      expect(snapshot, initial);
      await tap(find.byTooltip('重做画板编辑'));
      expect(snapshot, migrated);
      if (https) {
        await tap(find.byKey(ValueKey('configure-board-request:$link')));
        final terminal = find.byKey(const ValueKey('board-request-http-terminal'));
        expect(tester.widget<SwitchListTile>(terminal).value, isTrue);
        final deadline = find.byKey(const ValueKey('board-port-request-deadline'));
        await tester.ensureVisible(deadline);
        await tester.enterText(deadline, '2400');
        await tap(find.byKey(const ValueKey('board-port-save')));
        final edited = ServiceAssemblyPlan.resolve(snapshot.blueprint).calls.single;
        expect(edited.direct?.transport, ServiceCallTransport.https);
        expect(edited.direct?.timeoutMillis, 2400);
        expect(edited.returnsDirectly, isTrue);
      }
    });
  }
}
