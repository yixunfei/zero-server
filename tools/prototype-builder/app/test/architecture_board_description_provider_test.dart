import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/architecture_board_description.dart';
import 'package:prototype_domain/prototype_domain.dart';

const _base = BlueprintDocument(
  schemaVersion: '2.0.0',
  project: ProjectSpec(id: 'assistant-widget', name: 'Widget fixture'),
);
const _message =
    'port-edit {"op":"addMessagePayloadContract","id":"protocol.probe",'
    '"name":"技术消息","version":1,"message":"probe",'
    '"payload":[{"name":"note","type":"text"}]}';
final _valid = jsonEncode({
  'schema': 'architecture-description-v1',
  'suggestions': [
    {'line': 1, 'statement': 'runtime offline'},
    {'line': 1, 'statement': 'service role.probe local 技术探针'},
    {'line': 1, 'statement': _message},
  ],
});
const _source = '本地运行技术探针。\n外部资源待决定。';

class _Provider implements ArchitectureDescriptionProvider {
  final requests = <({String source, Completer<String> result})>[];
  int cancellations = 0;

  @override
  ArchitectureDescriptionRequest submit(String source) {
    final result = Completer<String>();
    requests.add((source: source, result: result));
    return ArchitectureDescriptionRequest(result.future, () => cancellations++);
  }
}

void main() {
  testWidgets('可选文字辅助忽略迟到响应并等候明确接受', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final provider = _Provider();
    var applied = _base;
    final selectedPorts = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final proposal = await showDialog<ArchitectureDraftProposal>(
                  context: context,
                  builder: (_) => ArchitectureBoardDescription(
                    blueprint: applied,
                    providerForPort: (port) {
                      selectedPorts.add(port);
                      return provider;
                    },
                  ),
                );
                if (proposal != null) applied = proposal.accept(applied);
              },
              child: const Text('打开架构描述'),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String label) async {
      final control = find.text(label);
      await tester.ensureVisible(control);
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    final sourceField = find.byKey(const ValueKey('board-description-source'));
    final portField = find.byKey(
      const ValueKey('board-description-provider-port'),
    );
    final accept = find.widgetWithText(FilledButton, '接受结构提议');
    bool canAccept() => tester.widget<FilledButton>(accept).onPressed != null;

    await tap('打开架构描述');
    await tester.enterText(sourceField, _source);
    await tap('预览结构');
    expect(provider.requests, isEmpty);
    expect(canAccept(), isFalse);
    await tap('本机文字辅助（可选）');
    await tester.enterText(portField, '45130');
    await tap('请求辅助提议');
    expect(provider.requests.single.source, _source);
    expect(selectedPorts, [45130]);
    const edited = '更改后的原文。\n外部资源待决定。';
    await tester.enterText(sourceField, edited);
    provider.requests.first.result.complete(_valid);
    await tester.pumpAndSettle();
    expect(provider.cancellations, 1);
    expect(canAccept(), isFalse);

    await tap('请求辅助提议');
    await tap('取消辅助请求');
    provider.requests[1].result.completeError(StateError('late'));
    await tester.pumpAndSettle();
    expect(provider.cancellations, 2);
    expect(canAccept(), isFalse);
    expect(find.textContaining('服务不可用'), findsNothing);

    await tap('请求辅助提议');
    provider.requests[2].result.complete(
      _valid.replaceFirst('runtime offline', 'run script.ps1'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('原文第 1 行的辅助建议未通过结构校验'), findsOneWidget);
    expect(canAccept(), isFalse);
    expect(applied, same(_base));

    await tap('请求辅助提议');
    expect(provider.requests.last.source, edited);
    provider.requests.last.result.complete(_valid);
    await tester.pumpAndSettle();
    expect(find.text('工具建议 · service role.probe local 技术探针'), findsOneWidget);
    expect(find.text('第 2 行待确认 · 该行没有经校验的结构建议。'), findsOneWidget);
    expect(applied, same(_base));
    await tap('接受结构提议');
    expect(applied.architecture.protocols.single.id, 'protocol.probe');
    expect(applied.architecture.roles.single.id, 'role.probe');
    expect(applied.requirements.rawDescription, edited);
  });
}
