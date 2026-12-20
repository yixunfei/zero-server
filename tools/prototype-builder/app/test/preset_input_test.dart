import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/architecture_board_inspector.dart';
import 'package:prototype_builder_app/architecture_board_operation_editor.dart';
import 'package:prototype_builder_app/architecture_board_port_editor.dart';
import 'package:prototype_builder_app/architecture_board_quick_edit.dart';
import 'package:prototype_builder_app/workbench_appearance.dart';
import 'package:prototype_domain/prototype_domain.dart';

const _source = BlueprintDocument(
  project: ProjectSpec(id: 'presets', name: '快捷填写'),
);

Finder _key(String id) => find.byKey(ValueKey(id));

Future<BuildContext> _show(
  WidgetTester tester, {
  Brightness mode = Brightness.light,
}) async {
  tester.view.physicalSize = const Size(800, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildWorkbenchTheme(mode),
      home: const Scaffold(body: SizedBox.shrink()),
    ),
  );
  return tester.element(find.byType(Scaffold));
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String id, String value) async {
  await tester.ensureVisible(_key(id));
  await tester.enterText(_key(id), value);
  await tester.pumpAndSettle();
}

Future<void> _pick(WidgetTester tester, String id, String value) async {
  await _tap(tester, _key('preset-menu:$id'));
  await _tap(tester, _key('preset-pick:$id:$value'));
}

String _value(WidgetTester tester, String id) => tester
    .widget<EditableText>(
      find.descendant(of: _key(id), matching: find.byType(EditableText)),
    )
    .controller
    .text;

void main() {
  testWidgets('契约模板补入缺少字段，保留手写类型，自定义字段和错误码可保存再关联', (tester) async {
    final context = await _show(tester);
    var draft = RuntimeStarter.custom.create(_source);
    void apply(PortEdit edit) {
      draft = const ArchitecturePortEditing().apply(draft, edit, base: draft);
    }

    editBoardOperation(context, null, apply);
    await tester.pumpAndSettle();
    await _type(tester, 'board-operation-id', 'protocol.list');
    await _type(tester, 'board-operation-name', '列表');
    await _type(tester, 'board-operation-operation', 'list');
    await _tap(tester, _key('board-operation-semantics'));
    await _tap(tester, find.text('只读查询').last);
    const request = 'board-operation-request';
    await _type(tester, request, 'page:text');
    await _pick(tester, request, 'page:integer\npageSize:integer');
    expect(_value(tester, request), 'page:text\npageSize:integer');
    await _tap(tester, _key('preset-menu:$request'));
    expect(
      tester
          .widget<PopupMenuItem<VoidCallback>>(
            _key('preset-pick:$request:page:integer\npageSize:integer'),
          )
          .enabled,
      isFalse,
    );
    await _tap(tester, _key('preset-add:$request'));
    await _type(tester, 'custom-field-name', 'page');
    await _tap(tester, _key('custom-field-add'));
    expect(find.textContaining('已有同名字段'), findsOneWidget);
    await _type(tester, 'custom-field-name', 'bad field');
    await _tap(tester, _key('custom-field-add'));
    expect(find.textContaining('用英文字母开头'), findsOneWidget);
    await _type(tester, 'custom-field-name', 'active');
    await _tap(tester, _key('custom-field-type'));
    await _tap(tester, find.text('布尔值 · boolean').last);
    await _tap(tester, _key('custom-field-add'));
    await _pick(
      tester,
      'board-operation-response',
      'success:boolean\nmessage:text',
    );
    await _type(tester, 'board-operation-errors', 'MY_ERROR');
    await _pick(tester, 'board-operation-errors', 'NOT_FOUND');
    await _tap(tester, _key('board-port-save'));
    final contract = OperationContract.read(
      draft.architecture.protocols.single,
    );
    expect(contract.request, [
      (name: 'page', type: OperationFieldType.text),
      (name: 'pageSize', type: OperationFieldType.integer),
      (name: 'active', type: OperationFieldType.boolean),
    ]);
    expect(contract.response.map((f) => f.name), ['success', 'message']);
    expect(contract.errors, ['MY_ERROR', 'NOT_FOUND']);
    editBoardPort(
      context,
      ownerRef: draft.architecture.roles.first.id,
      protocols: draft.architecture.protocols,
      onSave: apply,
    );
    await tester.pumpAndSettle();
    await _type(tester, 'board-port-id', 'port.list');
    await _type(tester, 'board-port-name', '发起列表查询');
    await _pick(tester, 'board-port-contract', 'protocol.list');
    await _tap(tester, _key('board-port-save'));
    expect(draft.architecture.ports.single.contractRef, contract.id);
    expect(tester.takeException(), isNull);
  });

  testWidgets('深色快改支持常用值、恢复自定义、清空校验、取消和保存', (tester) async {
    final context = await _show(tester, mode: Brightness.dark);
    final draft = RuntimeStarter.custom.create(_source);
    final service = ServiceDesign.read(draft.architecture.roles.first)!;
    final endpoint = draft.architecture.endpoints.first;
    final port = 'board-quick-port:${endpoint.id}';
    final host = 'board-quick-host:${endpoint.id}';
    final cancelled = quickEditService(context, draft, service);
    await tester.pumpAndSettle();
    await _pick(tester, port, '8080');
    await _tap(tester, find.text('取消'));
    expect(await cancelled, isNull);
    final result = quickEditService(context, draft, service);
    await tester.pumpAndSettle();
    await _type(tester, port, '');
    await _tap(tester, _key('board-quick-save'));
    expect(find.text('请填 0–65535'), findsOneWidget);
    await _pick(tester, port, '9000');
    expect(find.text('请填 0–65535'), findsNothing);
    await _type(tester, port, '17443');
    await _pick(tester, port, '8081');
    await _pick(tester, port, '0');
    await _tap(tester, _key('preset-menu:$port'));
    await _tap(tester, _key('preset-custom:$port'));
    expect(_value(tester, port), '17443');
    await _pick(tester, host, 'localhost');
    await _tap(tester, _key('board-quick-save'));
    final saved = (await result)!.architecture.endpoints.single;
    expect(saved.attributes['bind'], containsPair('port', 17443));
    expect(saved.attributes['bind'], containsPair('address', 'localhost'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('消息载荷一次追加多个字段，撤销和重新编辑保留原草稿', (tester) async {
    final context = await _show(tester);
    MessagePayloadContract? saved;
    editBoardOperations(context, const [], (edit) {
      saved = MessagePayloadContract.read(
        (edit as SaveMessagePayloadContract).protocol,
      );
    });
    await tester.pumpAndSettle();
    await _tap(tester, _key('board-add-message'));
    await _type(tester, 'board-message-id', 'protocol.event');
    await _type(tester, 'board-message-name', '事件');
    await _type(tester, 'board-message-message', 'event');
    const payload = 'board-message-payload';
    await _type(tester, payload, 'trace:text');
    await _pick(
      tester,
      payload,
      'eventId:text\neventType:text\ntimestamp:integer',
    );
    await _tap(tester, _key('preset-menu:$payload'));
    await _tap(tester, _key('preset-undo:$payload'));
    expect(_value(tester, payload), 'trace:text');
    await _pick(tester, payload, 'content:text');
    await _tap(tester, _key('board-port-save'));
    expect(saved!.object.attributes['payload'], [
      {'name': 'trace', 'type': 'text'},
      {'name': 'content', 'type': 'text'},
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('组件地址预设可以直接修改，保存仍经原有组件校验', (tester) async {
    final context = await _show(tester);
    final draft = const ArchitectureDependencyEditing().add(
      RuntimeStarter.custom.create(_source),
      ArchitectureDependency.redis,
    );
    final item = draft.architecture.components.last;
    BlueprintDocument? saved;
    ArchitectureBoardInspector.editDependency(
      context,
      draft,
      item,
      ArchitectureDependency.redis,
      (model) => saved = model,
    );
    await tester.pumpAndSettle();
    final id = 'redis-endpoint:${item.id}';
    await _pick(tester, id, '127.0.0.1:6379');
    expect(_value(tester, id), '127.0.0.1:6379');
    await _type(tester, id, '127.0.0.1:16379');
    await _tap(tester, find.text('保存配置'));
    final current = saved!.architecture.components.last;
    expect(
      current.attributes[ArchitectureDependency.redisEndpointField],
      '127.0.0.1:16379',
    );
    expect(tester.takeException(), isNull);
  });
}
