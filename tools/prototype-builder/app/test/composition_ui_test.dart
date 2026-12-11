import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/architecture_editor_step.dart';
import 'package:prototype_builder_app/architecture_overview.dart';
import 'package:prototype_builder_app/blueprint_editing.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_builder_app/message_contract_draft.dart';
import 'package:prototype_builder_app/quick_start_panel.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

QuickStartRequest _request({
  List<String> capabilities = const [],
  ArchitectureScale scale = ArchitectureScale.singleRegion,
}) => QuickStartRequest(
  archetype: GameArchetype.turnBasedRoom,
  scale: scale,
  includePersistence: true,
  includeObservability: true,
  capabilities: capabilities,
);

Future<void> _pumpPanel(
  WidgetTester tester, {
  required QuickStartRequest initial,
  required ValueChanged<QuickStartRequest> onChanged,
  Size size = const Size(1280, 1800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: QuickStartPanel(
              initialRequest: initial,
              onChanged: onChanged,
              onApply: (_) {},
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapText(WidgetTester tester, String text) async {
  final target = find.text(text).first;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// 同一份放置投放基线：controlPlane 下至少有两个部署，供重复放置/重复
/// 活跃写 owner 的反例使用。
BlueprintDocument _placementStarter() =>
    const ArchitectureStarterUseCase().apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'placement-editor', name: '放置编辑'),
      ),
      catalog: builtInCatalog(),
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includePersistence: true,
        capabilities: [],
      ),
    );

class _PlacementHarness {
  _PlacementHarness(this.current);

  BlueprintDocument current;
}

Future<_PlacementHarness> _pumpPlacementEditor(
  WidgetTester tester,
  BlueprintDocument initial,
) async {
  tester.view.physicalSize = const Size(1280, 1800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final harness = _PlacementHarness(initial);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: StatefulBuilder(
            builder: (context, setState) => RolePlacementEditor(
              blueprint: harness.current,
              onChanged: (architecture) => setState(
                () => harness.current = BlueprintEditing.copy(
                  harness.current,
                  architecture: architecture,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return harness;
}

Future<void> _selectDropdown(
  WidgetTester tester,
  int index,
  String label,
) async {
  await tester.tap(find.byType(DropdownButtonFormField<String>).at(index));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('quick start placement roles match the selected archetype', (
    tester,
  ) async {
    for (final archetype in GameArchetype.values) {
      final request = QuickStartRequest(
        archetype: archetype,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includeOperations: true,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpPanel(tester, initial: request, onChanged: (_) {});
      final expected = const ArchitectureStarterUseCase().previewRoles(
        request: request,
      );
      expect(expected, isNotEmpty);
      for (final role in expected) {
        expect(
          find.byKey(ValueKey('role-placement-plan-${role.id}')),
          findsOneWidget,
          reason: '${archetype.name}: ${role.id}',
        );
      }
      expect(
        find.byKey(const ValueKey('role-placement-plan-role.game')),
        findsNothing,
      );
      if (archetype == GameArchetype.asyncService) {
        expect(
          find.byKey(const ValueKey('role-placement-plan-role.api')),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('placement editor preserves explicit empty data access ranges', (
    tester,
  ) async {
    final starter = _placementStarter();
    final existing = starter.architecture.placements.first;
    final prepared = BlueprintEditing.copy(
      starter,
      architecture: BlueprintEditing.replaceObjects(
        starter.architecture,
        ArchitectureCollection.placements,
        [
          existing.copyWith(
            attributes: {
              ...existing.attributes,
              'writeDataRefs': <String>[],
              'readDataRefs': <String>[],
            },
          ),
          ...starter.architecture.placements.skip(1),
        ],
      ),
    );
    final harness = await _pumpPlacementEditor(tester, prepared);
    await tester.tap(find.byTooltip('编辑角色放置').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('保存放置'));
    await tester.tap(find.text('保存放置'));
    await tester.pumpAndSettle();
    final updated = harness.current.architecture.placements.first;
    expect(updated.attributes['writeDataRefs'], isEmpty);
    expect(updated.attributes.containsKey('writeDataRefs'), isTrue);
    expect(updated.attributes['readDataRefs'], isEmpty);
    expect(updated.attributes.containsKey('readDataRefs'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'placement editor preserves shard ownership identity when saving',
    (tester) async {
      final starter = _placementStarter();
      final original = starter.architecture.placements.first;
      final otherDeployment = starter.architecture.deployments.firstWhere(
        (deployment) => deployment.id != original.attributes['deploymentRef'],
      );
      final shard = original.copyWith(
        attributes: {
          ...original.attributes,
          'stateOwnerMode': 'shard',
          'shardKey': 'partition.a',
        },
      );
      final second = shard.copyWith(
        id: 'placement.second-shard',
        attributes: {
          ...shard.attributes,
          'deploymentRef': otherDeployment.id,
          'shardKey': 'partition.b',
        },
      );
      final prepared = BlueprintEditing.copy(
        starter,
        architecture: BlueprintEditing.replaceObjects(
          starter.architecture,
          ArchitectureCollection.placements,
          [shard, ...starter.architecture.placements.skip(1), second],
        ),
      );
      final harness = await _pumpPlacementEditor(tester, prepared);
      await tester.tap(find.byTooltip('编辑角色放置').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('保存会被拒绝'), findsNothing);
      await tester.ensureVisible(find.text('保存放置'));
      await tester.tap(find.text('保存放置'));
      await tester.pumpAndSettle();
      expect(find.text('保存放置'), findsNothing);
      expect(
        harness.current.architecture.placements.first.attributes['shardKey'],
        'partition.a',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'quick start normalizes full deployment refs and removes hidden plans',
    (tester) async {
      QuickStartRequest? last;
      await _pumpPanel(
        tester,
        initial: _request(capabilities: const ['global.userActor']).copyWith(
          topology: ServerTopology.custom,
          serverSlots: const [
            ServerSlot(
              key: 'game',
              name: '游戏逻辑',
              position: ServerPosition.business,
              required: true,
            ),
            ServerSlot(
              key: 'other',
              name: '辅助逻辑',
              position: ServerPosition.business,
            ),
          ],
          rolePlacementPlans: const {
            'role.globalActor': ['deployment.game', 'deployment.other'],
          },
        ),
        onChanged: (request) => last = request,
      );
      expect(
        tester
            .widget<FilterChip>(
              find.byKey(
                const ValueKey('role-placement-role.globalActor-game'),
              ),
            )
            .selected,
        isTrue,
      );
      expect(
        tester
            .widget<FilterChip>(
              find.byKey(
                const ValueKey('role-placement-role.globalActor-other'),
              ),
            )
            .selected,
        isTrue,
      );
      await tester.ensureVisible(find.byTooltip('删除服务器'));
      await tester.tap(find.byTooltip('删除服务器'));
      await tester.pumpAndSettle();
      expect(last!.rolePlacementPlans['role.globalActor'], ['game']);
      expect(
        last!.rolePlacementPlans.values.expand((refs) => refs),
        isNot(contains('other')),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'quick start expands capability detail inside the selected card',
    (tester) async {
      await _pumpPanel(tester, initial: _request(), onChanged: (_) {});

      expect(find.textContaining('中心职责与业务功能'), findsOneWidget);
      expect(find.text('空白中心'), findsWidgets);

      await _tapText(tester, '全局 Actor');

      expect(find.textContaining('流程关系：'), findsOneWidget);
      expect(find.textContaining('UserCommand'), findsWidgets);
      expect(find.textContaining('运行时缺口：'), findsWidgets);
      expect(find.textContaining('全局用户 Actor · 设计级派生'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('blank center clears the capability ids in the emitted request', (
    tester,
  ) async {
    QuickStartRequest? last;
    await _pumpPanel(
      tester,
      initial: _request(capabilities: const ['global.userActor']),
      onChanged: (request) => last = request,
    );
    expect(find.textContaining('全局用户 Actor · 设计级派生'), findsOneWidget);

    await _tapText(tester, '空白中心');

    expect(last, isNotNull);
    expect(last!.capabilities, isEmpty);
    expect(find.textContaining('全局用户 Actor · 设计级派生'), findsNothing);
    expect(find.textContaining('将派生 0 个角色'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('room state owner center is emitted in the quick start request', (
    tester,
  ) async {
    QuickStartRequest? last;
    await _pumpPanel(
      tester,
      initial: _request(capabilities: const ['room.own']),
      onChanged: (request) => last = request,
    );
    expect(find.text('房间状态写 owner'), findsOneWidget);

    await _tapText(tester, '中心（高级）');

    expect(last, isNotNull);
    expect(last!.roomStateOwner, RoomStateOwner.center);
    expect(find.textContaining('中心故障、容量上限和网络跳数'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('quick start emits an explicit multi-deployment role plan', (
    tester,
  ) async {
    QuickStartRequest? last;
    await _pumpPanel(
      tester,
      initial: _request(
        capabilities: const ['global.userActor'],
        scale: ArchitectureScale.singleRegion,
      ),
      onChanged: (request) => last = request,
    );

    final planCard = find.byKey(
      const ValueKey('role-placement-plan-role.globalActor'),
    );
    expect(planCard, findsOneWidget);
    expect(find.text('角色放置计划'), findsOneWidget);
    final gamePlacement = find.byKey(
      const ValueKey('role-placement-role.globalActor-game'),
    );
    await tester.ensureVisible(gamePlacement);
    await tester.tap(gamePlacement);
    await tester.pumpAndSettle();

    expect(last, isNotNull);
    expect(last!.rolePlacementPlans['role.globalActor'], isNotNull);
    expect(last!.rolePlacementPlans['role.globalActor'], isNotEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('capability section renders at 900px without overflow', (
    tester,
  ) async {
    await _pumpPanel(
      tester,
      initial: _request(
        capabilities: const [
          'global.userActor',
          'match.queue',
          'room.allocate',
          'room.own',
        ],
      ),
      onChanged: (_) {},
      size: const Size(900, 1800),
    );

    expect(find.textContaining('中心职责与业务功能'), findsOneWidget);
    expect(find.text('房间状态写 owner'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('workbench can open advanced capabilities at 900px', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const PrototypeBuilderApp());
    expect(find.text('快速开局'), findsOneWidget);
    expect(find.textContaining('中心职责与业务功能'), findsNothing);
    final advanced = find.text('高级拓扑规划');
    await tester.ensureVisible(advanced);
    await tester.tap(advanced);
    await tester.pumpAndSettle();
    expect(find.textContaining('中心职责与业务功能'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'overview counts placements and messages without claiming center duties',
    (tester) async {
      final catalog = builtInCatalog();
      final blueprint = const ArchitectureStarterUseCase().apply(
        blueprint: const BlueprintDocument(
          project: ProjectSpec(id: 'blank-center', name: '空白中心'),
        ),
        catalog: catalog,
        request: const QuickStartRequest(
          archetype: GameArchetype.turnBasedRoom,
          scale: ArchitectureScale.singleRegion,
          topology: ServerTopology.controlPlane,
          includePersistence: true,
          capabilities: [],
        ),
      );
      final plan = const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: catalog),
      );
      final readiness = const GenerationReadinessUseCase().check(
        blueprint: blueprint,
        plan: plan,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ArchitectureOverviewDialog(
              blueprint: blueprint,
              plan: plan,
              readiness: readiness,
              catalog: catalog,
              onOpenStep: (_) {},
              onOpenReview: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final placements = blueprint.architecture.placements.length;
      final messages = blueprint.architecture.messageContracts.length;
      expect(placements, greaterThan(0));
      expect(messages, greaterThan(0));
      expect(find.textContaining('角色放置（$placements）'), findsOneWidget);
      expect(find.textContaining('消息契约（$messages）'), findsOneWidget);
      expect(find.textContaining('空白部署 · 中心协调'), findsOneWidget);
      expect(find.textContaining('等待选择业务职责'), findsWidgets);
      expect(find.textContaining('协调已覆盖'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'placement editor blocks a duplicate active owner before saving',
    (tester) async {
      final starter = _placementStarter();
      final harness = await _pumpPlacementEditor(tester, starter);
      final before = starter.architecture.placements.length;

      await tester.tap(find.byTooltip('添加角色放置'));
      await tester.pumpAndSettle();
      // 同一角色放到另一个部署、同一作用域：保存前就应判定为重复活跃写 owner。
      await _selectDropdown(tester, 0, '房间状态');
      await _selectDropdown(tester, 1, '中心协调');

      expect(find.textContaining('保存会被拒绝'), findsOneWidget);
      expect(find.textContaining('已有活跃写 owner'), findsOneWidget);

      await tester.tap(find.text('保存放置'));
      await tester.pumpAndSettle();

      // 对话框留在原地，蓝图没有写入新的活跃 owner。
      expect(find.text('保存放置'), findsOneWidget);
      expect(harness.current.architecture.placements.length, before);
      expect(find.textContaining('OWNER-03'), findsNothing);

      // 改成备副本后冲突消失，同一条放置可以保存。
      await _selectDropdown(tester, 3, '备副本 / 只读 · passive');
      expect(find.textContaining('保存会被拒绝'), findsNothing);

      await tester.tap(find.text('保存放置'));
      await tester.pumpAndSettle();

      expect(harness.current.architecture.placements.length, before + 1);
      expect(find.textContaining('OWNER-03'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'placement editor refuses to overwrite an existing placement silently',
    (tester) async {
      final starter = _placementStarter();
      final harness = await _pumpPlacementEditor(tester, starter);
      final before = starter.architecture.placements.length;
      final existing = starter.architecture.placements.first;
      final roleId = existing.attributes['roleRef'] as String;
      final deploymentId = existing.attributes['deploymentRef'] as String;
      final scopeId = existing.attributes['scopeRef'] as String;
      final roleName = starter.architecture.roles
          .firstWhere((role) => role.id == roleId)
          .name;
      final deploymentName = starter.architecture.deployments
          .firstWhere((deployment) => deployment.id == deploymentId)
          .name;
      final scope = starter.architecture.allObjects.firstWhere(
        (object) => object.id == scopeId,
      );

      await tester.tap(find.byTooltip('添加角色放置'));
      await tester.pumpAndSettle();
      await _selectDropdown(tester, 0, roleName);
      await _selectDropdown(tester, 1, deploymentName);
      await _selectDropdown(tester, 2, '${scope.name} · ${scope.id}');

      expect(find.textContaining('保存会被拒绝'), findsOneWidget);
      expect(find.textContaining('再保存会覆盖它'), findsOneWidget);
      expect(find.textContaining(existing.id), findsWidgets);

      await tester.tap(find.text('保存放置'));
      await tester.pumpAndSettle();

      expect(find.text('保存放置'), findsOneWidget);
      expect(harness.current.architecture.placements.length, before);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('existing placement can change role, deployment, and scope', (
    tester,
  ) async {
    final starter = _placementStarter();
    final harness = await _pumpPlacementEditor(tester, starter);
    final existing = starter.architecture.placements.first;
    final scopeCandidates = starter.architecture.regions;
    final candidates = [
      for (final role in starter.architecture.roles)
        for (final deployment in starter.architecture.deployments)
          for (final scope in scopeCandidates)
            (role: role, deployment: deployment, scope: scope),
    ];
    final target = candidates.firstWhere((candidate) {
      final sameIdentity = starter.architecture.placements.any((placement) {
        if (placement.id == existing.id) return false;
        return placement.attributes['roleRef'] == candidate.role.id &&
            placement.attributes['deploymentRef'] == candidate.deployment.id &&
            placement.attributes['scopeRef'] == candidate.scope.id;
      });
      return !sameIdentity &&
          (candidate.role.id != existing.attributes['roleRef'] ||
              candidate.deployment.id != existing.attributes['deploymentRef'] ||
              candidate.scope.id != existing.attributes['scopeRef']);
    });

    await tester.tap(find.byTooltip('编辑角色放置').first);
    await tester.pumpAndSettle();
    await _selectDropdown(tester, 0, target.role.name);
    await _selectDropdown(tester, 1, target.deployment.name);
    await _selectDropdown(
      tester,
      2,
      '${target.scope.name} · ${target.scope.id}',
    );
    await _selectDropdown(tester, 3, '备副本 / 只读 · passive');
    await tester.tap(find.text('保存放置'));
    await tester.pumpAndSettle();

    expect(
      harness.current.architecture.placements.length,
      starter.architecture.placements.length,
    );
    final updated = harness.current.architecture.placements.firstWhere(
      (placement) => placement.id == existing.id,
    );
    expect(updated.attributes['roleRef'], target.role.id);
    expect(updated.attributes['deploymentRef'], target.deployment.id);
    expect(updated.attributes['scopeRef'], target.scope.id);
    final updatedRole = harness.current.architecture.roles.firstWhere(
      (role) => role.id == target.role.id,
    );
    expect(updatedRole.attributes['placements'], contains(existing.id));
    expect(
      updatedRole.attributes['deploymentRef'],
      harness.current.architecture.placements
          .where(
            (placement) => placement.attributes['roleRef'] == target.role.id,
          )
          .first
          .attributes['deploymentRef'],
    );
    final placementViewDiagnostics = const BlueprintValidator()
        .validate(harness.current)
        .where(
          (diagnostic) =>
              diagnostic.code == 'PLACEMENT-04' ||
              diagnostic.code == 'PLACEMENT-07',
        );
    expect(placementViewDiagnostics, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('placement scope menu only offers regions', (tester) async {
    final starter = _placementStarter();
    await _pumpPlacementEditor(tester, starter);

    await tester.tap(find.byTooltip('编辑角色放置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).at(2));
    await tester.pumpAndSettle();

    expect(find.text('主区服 · realm.primary'), findsWidgets);
    expect(find.text('接入网关 · deployment.gateway'), findsNothing);
    expect(find.text('游戏逻辑 · deployment.game'), findsNothing);
  });

  testWidgets('deleting a placement also removes inline role references', (
    tester,
  ) async {
    final starter = _placementStarter();
    final placement = starter.architecture.placements.first;
    final roleRef = placement.attributes['roleRef'] as String;
    final role = starter.architecture.roles.firstWhere(
      (item) => item.id == roleRef,
    );
    final inlineRefs = {
      ...((role.attributes['placements'] as List? ?? const []).map(
        (value) => value.toString(),
      )),
      placement.id,
    }.toList(growable: false);
    final prepared = BlueprintEditing.copy(
      starter,
      architecture: BlueprintEditing.replaceObjects(
        starter.architecture,
        ArchitectureCollection.roles,
        [
          for (final item in starter.architecture.roles)
            if (item.id == role.id)
              item.copyWith(
                attributes: {...item.attributes, 'placements': inlineRefs},
              )
            else
              item,
        ],
      ),
    );
    final harness = await _pumpPlacementEditor(tester, prepared);

    await tester.tap(find.byTooltip('删除角色放置').first);
    await tester.pumpAndSettle();
    expect(find.text('删除角色放置？'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();

    expect(
      harness.current.architecture.placements.any(
        (item) => item.id == placement.id,
      ),
      isFalse,
    );
    final updatedRole = harness.current.architecture.roles.firstWhere(
      (item) => item.id == role.id,
    );
    expect(
      (updatedRole.attributes['placements'] as List).map(
        (value) => value.toString(),
      ),
      isNot(contains(placement.id)),
    );
    expect(updatedRole.attributes['placements'], isEmpty);
    expect(updatedRole.attributes.containsKey('deploymentRef'), isFalse);
    expect(updatedRole.refs, isNot(contains(placement.id)));
    expect(
      updatedRole.refs,
      isNot(contains(placement.attributes['deploymentRef'])),
    );
    final allDiagnostics = const BlueprintValidator().validate(harness.current);
    expect(allDiagnostics.where((item) => item.code == 'RULE-01'), isEmpty);
    expect(
      allDiagnostics
          .where((item) => item.code == 'PLACEMENT-06')
          .expand((item) => item.relatedIds),
      contains(roleRef),
    );
    final placementViewDiagnostics = const BlueprintValidator()
        .validate(harness.current)
        .where(
          (diagnostic) =>
              diagnostic.code == 'PLACEMENT-04' ||
              diagnostic.code == 'PLACEMENT-07',
        );
    expect(placementViewDiagnostics, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('deleting a malformed placement cleans stale role references', (
    tester,
  ) async {
    final starter = _placementStarter();
    final placement = starter.architecture.placements.first;
    final roleRef = placement.attributes['roleRef'] as String;
    final role = starter.architecture.roles.firstWhere(
      (item) => item.id == roleRef,
    );
    final malformed = placement.copyWith(
      attributes: {...placement.attributes, 'roleRef': null},
    );
    final prepared = BlueprintEditing.copy(
      starter,
      architecture: BlueprintEditing.replaceMany(starter.architecture, {
        ArchitectureCollection.roles: [
          for (final item in starter.architecture.roles)
            if (item.id == role.id)
              item.copyWith(
                attributes: {
                  ...item.attributes,
                  'placements': [placement.id],
                },
              )
            else
              item,
        ],
        ArchitectureCollection.placements: [
          malformed,
          ...starter.architecture.placements.skip(1),
        ],
      }),
    );
    final harness = await _pumpPlacementEditor(tester, prepared);

    await tester.tap(find.byTooltip('删除角色放置').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();

    final updatedRole = harness.current.architecture.roles.firstWhere(
      (item) => item.id == role.id,
    );
    expect(updatedRole.attributes['placements'], isEmpty);
    expect(updatedRole.attributes.containsKey('deploymentRef'), isFalse);
    expect(
      const BlueprintValidator()
          .validate(harness.current)
          .where((diagnostic) => diagnostic.code == 'PLACEMENT-07'),
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'validator still reports a duplicate active owner saved outside the dialog',
    (tester) async {
      final starter = _placementStarter();
      final source = starter.architecture.placements.first;
      // 归一化到“活跃写 owner”，再复制一份到另一个部署：这正是 OWNER-03
      // 定义的双写 owner 场景，不由对话框产生。
      final normalized = source.copyWith(
        attributes: {
          ...source.attributes,
          'stateOwnerMode': 'active',
          'active': true,
        },
      );
      final otherDeployment = starter.architecture.deployments.firstWhere(
        (deployment) => deployment.id != normalized.attributes['deploymentRef'],
      );
      final duplicate = normalized.copyWith(
        id: '${source.id}.copy',
        name: '${source.name} · 副本',
        attributes: {
          ...normalized.attributes,
          'deploymentRef': otherDeployment.id,
        },
      );
      final blueprint = BlueprintEditing.copy(
        starter,
        architecture: BlueprintEditing.replaceObjects(
          starter.architecture,
          ArchitectureCollection.placements,
          [normalized, ...starter.architecture.placements.skip(1), duplicate],
        ),
      );

      await _pumpPlacementEditor(tester, blueprint);

      expect(find.textContaining('OWNER-03'), findsOneWidget);
      expect(find.textContaining('两个活跃写 owner'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('message contract editor updates deadline and retry owner', (
    tester,
  ) async {
    final starter = const ArchitectureStarterUseCase().apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'message-editor', name: '消息编辑'),
      ),
      catalog: builtInCatalog(),
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includePersistence: true,
        capabilities: [],
      ),
    );
    var current = starter;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) => MessageContractEditor(
                blueprint: current,
                onChanged: (architecture) {
                  setState(
                    () => current = BlueprintEditing.copy(
                      current,
                      architecture: architecture,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('编辑消息契约').first);
    await tester.pumpAndSettle();
    final deadline = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(deadline.first, '4500');
    await tester.tap(find.text('保存契约'));
    await tester.pumpAndSettle();

    expect(
      current.architecture.messageContracts.first.attributes['deadlineMs'],
      4500,
    );
    expect(
      current.architecture.placements,
      hasLength(starter.architecture.placements.length),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('message contract editor creates a manual contract end to end', (
    tester,
  ) async {
    final starter = _starterBlueprint('message-create');
    var current = starter;
    await _pumpMessageEditor(tester, () => current, (architecture) {
      current = BlueprintEditing.copy(current, architecture: architecture);
    });

    final role = starter.architecture.roles.first;
    final consumer = starter.architecture.roles.last;
    final link = starter.architecture.links.first;

    await tester.tap(find.byTooltip('添加消息契约'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('message-draft-name')),
      '自定义通知',
    );
    await tester.enterText(
      find.byKey(const ValueKey('message-draft-family')),
      'chat_hint',
    );

    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('${role.name} · ${role.id}').last);
    await tester.pumpAndSettle();
    for (final key in [
      'message-producer-${role.id}',
      'message-consumer-${consumer.id}',
      'message-link-${link.id}',
    ]) {
      final chip = find.byKey(ValueKey(key));
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('创建契约'));
    await tester.pumpAndSettle();

    final contract = current.architecture.messageContracts.firstWhere(
      (item) => item.id == 'message.chat_hint',
    );
    expect(contract.attributes['manual'], isTrue);
    expect(contract.attributes['ownerRef'], role.id);
    expect(contract.attributes['producers'], [role.id]);
    expect(contract.attributes['consumers'], [consumer.id]);
    expect(contract.attributes['linkRefs'], [link.id]);
    expect(
      current.architecture.links
          .firstWhere((item) => item.id == link.id)
          .attributes['messageRefs'],
      contains('message.chat_hint'),
    );
    expect(find.textContaining('message.chat_hint'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('manual contract can be edited and deleted with its link index', (
    tester,
  ) async {
    final starter = _starterBlueprint('message-lifecycle');
    final role = starter.architecture.roles.first;
    final link = starter.architecture.links.first;
    final creation = MessageContractDraftBuilder.build(
      draft: MessageContractDraft(
        family: 'chat_hint',
        name: '自定义通知',
        ownerRef: role.id,
        producers: [role.id],
        consumers: [starter.architecture.roles.last.id],
        linkRefs: [link.id],
        semantic: 'event',
        delivery: 'at-least-once',
        deadlineMs: 1000,
        retryOwner: 'producer',
        schemaRef: 'protocol.internal@1',
      ),
      architecture: starter.architecture,
    ).creation!;
    var current = BlueprintEditing.copy(
      starter,
      architecture: BlueprintEditing.replaceMany(starter.architecture, {
        ArchitectureCollection.messageContracts: [
          ...starter.architecture.messageContracts,
          creation.contract,
        ],
        ArchitectureCollection.links: creation.links,
      }),
    );
    await _pumpMessageEditor(tester, () => current, (architecture) {
      current = BlueprintEditing.copy(current, architecture: architecture);
    });

    await tester.tap(find.byTooltip('编辑手写消息契约'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('message-draft-schema')),
      'protocol.internal@2',
    );
    await tester.tap(find.text('保存契约'));
    await tester.pumpAndSettle();
    expect(
      current.architecture.messageContracts
          .firstWhere((item) => item.id == 'message.chat_hint')
          .attributes['schemaRef'],
      'protocol.internal@2',
    );

    await tester.tap(find.byTooltip('删除手写消息契约'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();

    expect(
      current.architecture.messageContracts.where(
        (item) => item.id == 'message.chat_hint',
      ),
      isEmpty,
    );
    expect(
      current.architecture.links
          .firstWhere((item) => item.id == link.id)
          .attributes['messageRefs'],
      isNot(contains('message.chat_hint')),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('creation is disabled when the blueprint has no roles or links', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MessageContractEditor(
            blueprint: BlueprintDocument(
              project: ProjectSpec(id: 'no-links', name: '没有角色'),
            ),
            onChanged: _ignoreArchitecture,
          ),
        ),
      ),
    );

    final button = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.add_circle_outline),
    );
    expect(button.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'server slot edits external exposure, restriction and hot update',
    (tester) async {
      QuickStartRequest? last;
      await _pumpPanel(
        tester,
        initial: _request(),
        onChanged: (request) => last = request,
      );
      await _tapText(tester, '自定义拆分');
      expect(find.textContaining('对外服务与职能'), findsWidgets);
      expect(
        find.byKey(const ValueKey('server-slot-hot-update-gateway')),
        findsOneWidget,
      );

      final exposure = find.byKey(
        const ValueKey('server-slot-exposure-gateway-外部可达'),
      );
      await tester.ensureVisible(exposure);
      await tester.pumpAndSettle();
      await tester.tap(exposure);
      await tester.pumpAndSettle();
      await tester.tap(find.text('仅内部').last);
      await tester.pumpAndSettle();

      expect(last, isNotNull);
      final gateway = last!.serverSlots.firstWhere(
        (slot) => slot.key == 'gateway',
      );
      expect(gateway.exposure, ServerExposure.internal);
      expect(gateway.restriction, 'mTLS');
      expect(find.textContaining('仅内部：只接受内网服务间调用'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('overview shows the server matrix with transport and ports', (
    tester,
  ) async {
    final catalog = builtInCatalog();
    final blueprint = _starterBlueprint('server-matrix');
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    final readiness = const GenerationReadinessUseCase().check(
      blueprint: blueprint,
      plan: plan,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: ArchitectureOverviewDialog(
            blueprint: blueprint,
            plan: plan,
            readiness: readiness,
            catalog: catalog,
            onOpenStep: (_) {},
            onOpenReview: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('服务器连接矩阵'), findsOneWidget);
    expect(find.textContaining('外部客户端 → 接入网关'), findsWidgets);
    expect(find.textContaining('gRPC'), findsWidgets);
    expect(find.textContaining('TLS+鉴权'), findsWidgets);
    expect(find.textContaining('职能：'), findsWidgets);
    // 服务器卡片列出完整监听：内部监听不再只能从某条链路的端口上推断。
    expect(find.textContaining('监听：'), findsWidgets);
    expect(find.textContaining('内部 gRPC:'), findsWidgets);
    // 模块组件与服务器间关系是同一份蓝图事实的两个视图：组件回答
    // “这台服务器上有什么”，关系回答“跨服务器靠什么连”。
    expect(find.text('服务器模块组件'), findsOneWidget);
    expect(find.text('服务器间关系'), findsOneWidget);
    expect(find.textContaining('角色与放置'), findsWidgets);
    expect(find.textContaining('消息路由'), findsWidgets);
    expect(find.textContaining('数据依赖'), findsWidgets);
    expect(find.textContaining('接入网关 → 游戏逻辑 · 服务器调用'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('overview resolves role assignment from top-level placements', (
    tester,
  ) async {
    final catalog = builtInCatalog();
    final starter = _starterBlueprint('overview-placement-authority');
    final placement = starter.architecture.placements.firstWhere((candidate) {
      final roleRef = candidate.attributes['roleRef'];
      return starter.architecture.placements
              .where((item) => item.attributes['roleRef'] == roleRef)
              .length ==
          1;
    });
    final role = starter.architecture.roles.firstWhere(
      (item) => item.id == placement.attributes['roleRef'],
    );
    final authoritativeDeploymentRef =
        placement.attributes['deploymentRef'] as String;
    final staleDeployment = starter.architecture.deployments.firstWhere(
      (item) => item.id != authoritativeDeploymentRef,
    );
    final blueprint = BlueprintEditing.copy(
      starter,
      architecture: BlueprintEditing.replaceObjects(
        starter.architecture,
        ArchitectureCollection.roles,
        [
          for (final item in starter.architecture.roles)
            if (item.id == role.id)
              item.copyWith(
                attributes: {
                  ...item.attributes,
                  'deploymentRef': staleDeployment.id,
                },
              )
            else
              item,
        ],
      ),
    );
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: catalog),
    );
    final readiness = const GenerationReadinessUseCase().check(
      blueprint: blueprint,
      plan: plan,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: ArchitectureOverviewDialog(
            blueprint: blueprint,
            plan: plan,
            readiness: readiness,
            catalog: catalog,
            onOpenStep: (_) {},
            onOpenReview: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final authoritativeRow = find.byKey(
      ValueKey('overview-server-row-$authoritativeDeploymentRef'),
    );
    final staleRow = find.byKey(
      ValueKey('overview-server-row-${staleDeployment.id}'),
    );
    final authoritativeSummary = find.descendant(
      of: authoritativeRow,
      matching: find.textContaining('$authoritativeDeploymentRef ·'),
    );
    final staleSummary = find.descendant(
      of: staleRow,
      matching: find.textContaining('${staleDeployment.id} ·'),
    );
    expect(authoritativeSummary, findsOneWidget);
    expect(staleSummary, findsOneWidget);
    expect(tester.widget<Text>(authoritativeSummary).data, contains(role.name));
    expect(tester.widget<Text>(staleSummary).data, isNot(contains(role.name)));
    expect(tester.takeException(), isNull);
  });
}

BlueprintDocument _starterBlueprint(String id) =>
    const ArchitectureStarterUseCase().apply(
      blueprint: BlueprintDocument(
        project: ProjectSpec(id: id, name: id),
      ),
      catalog: builtInCatalog(),
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        topology: ServerTopology.controlPlane,
        includePersistence: true,
        capabilities: [],
      ),
    );

Future<void> _pumpMessageEditor(
  WidgetTester tester,
  BlueprintDocument Function() read,
  ValueChanged<ArchitectureBlueprint> onChanged,
) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: StatefulBuilder(
            builder: (context, setState) => MessageContractEditor(
              blueprint: read(),
              onChanged: (architecture) {
                setState(() => onChanged(architecture));
              },
            ),
          ),
        ),
      ),
    ),
  );
}

void _ignoreArchitecture(ArchitectureBlueprint _) {}
