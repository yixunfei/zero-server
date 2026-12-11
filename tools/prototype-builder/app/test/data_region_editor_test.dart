import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_builder_app/data_region_editor.dart';
import 'package:prototype_domain/prototype_domain.dart';

const _primary = BlueprintObject(
  id: 'realm.primary',
  kind: 'realm',
  name: '主区',
  scope: ScopeKind.realm,
);

const _secondary = BlueprintObject(
  id: 'realm.secondary',
  kind: 'realm',
  name: '备区',
  scope: ScopeKind.realm,
);

const _session = BlueprintObject(
  id: 'data.session',
  kind: 'dataDomain',
  name: '会话',
  scope: ScopeKind.dataDomain,
  attributes: {
    'ownerRef': 'role.auth',
    'deploymentRef': 'deployment.login',
    'regionScope': 'regional',
    'regions': ['realm.primary', 'realm.secondary'],
    'writeRegion': 'per-region',
  },
);

ArchitectureBlueprint _architecture({BlueprintObject domain = _session}) =>
    ArchitectureBlueprint(
      regions: const [_primary, _secondary],
      dataDomains: [domain],
      environments: const [
        BlueprintObject(
          id: 'environment.production',
          kind: 'environment',
          name: '生产环境',
          scope: ScopeKind.environment,
          attributes: {'regionCount': 2},
        ),
      ],
    );

/// 编辑器只是受控组件：测试持有最新蓝图并原样重绘，模拟真实页面的写回。
class _Harness extends StatefulWidget {
  final ArchitectureBlueprint initial;

  const _Harness({required this.initial});

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  late ArchitectureBlueprint current = widget.initial;

  BlueprintObject get domain => current.dataDomains.single;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: DataRegionEditor(
          architecture: current,
          onChanged: (value) => setState(() => current = value),
        ),
      ),
    ),
  );
}

Future<_HarnessState> _pump(
  WidgetTester tester,
  ArchitectureBlueprint plan,
) async {
  await tester.pumpWidget(_Harness(initial: plan));
  await tester.pumpAndSettle();
  return tester.state<_HarnessState>(find.byType(_Harness));
}

void main() {
  testWidgets('区域数据显示每区自写，并显示写 owner 与所属服务器', (tester) async {
    await _pump(tester, _architecture());
    expect(find.text('区域数据'), findsOneWidget);
    expect(find.text('写区域：每区自写（per-region）'), findsOneWidget);
    expect(
      find.text('写 owner：role.auth · 所属服务器：deployment.login'),
      findsOneWidget,
    );
  });

  testWidgets('切到全局数据时不替用户编造写区域', (tester) async {
    final harness = await _pump(tester, _architecture());
    await tester.tap(find.text('区域数据'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全局数据').last);
    await tester.pumpAndSettle();

    final domain = harness.domain;
    expect(domain.attributes['regionScope'], 'global');
    // `per-region` 不是真实区域；切换后留空，由 REGION-01 要求用户选择。
    expect(domain.attributes.containsKey('writeRegion'), isFalse);
    expect(domain.attributes['regions'], ['realm.primary', 'realm.secondary']);
    expect(find.text('未选择（REGION-01 会阻断）'), findsOneWidget);
  });

  testWidgets('选择写区域与复制策略后写回数据域属性', (tester) async {
    final harness = await _pump(
      tester,
      _architecture(
        domain: _session.copyWith(
          attributes: const {
            'ownerRef': 'role.auth',
            'regionScope': 'global',
            'regions': ['realm.primary', 'realm.secondary'],
          },
        ),
      ),
    );
    // 作用域下拉在前、写区域下拉在后：直接点下拉本身，不点提示文字。
    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('realm.primary').last);
    await tester.pumpAndSettle();
    expect(harness.domain.attributes['writeRegion'], 'realm.primary');

    await tester.enterText(find.byType(TextField), '主区写入+只读副本');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(harness.domain.attributes['replication'], '主区写入+只读副本');
  });

  testWidgets('取消覆盖区域后写回剩余区域', (tester) async {
    final harness = await _pump(tester, _architecture());
    await tester.tap(find.widgetWithText(FilterChip, 'realm.secondary'));
    await tester.pumpAndSettle();
    expect(harness.domain.attributes['regions'], ['realm.primary']);

    await tester.tap(find.widgetWithText(FilterChip, 'realm.primary'));
    await tester.pumpAndSettle();
    expect(harness.domain.attributes['regions'], isEmpty);
  });
}
