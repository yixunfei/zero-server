import 'requirements_progressive_helpers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_builder_app/composition_review_step.dart';
import 'package:prototype_builder_app/main.dart';
import 'package:prototype_builder_app/account_room_assembly_editor.dart';
import 'package:prototype_domain/prototype_domain.dart';

const _reviewStep = WorkflowStep(
  id: 'review',
  title: '组合审查',
  purpose: '确认能生成什么',
  guidance: '先看缺口，再看能生成什么。',
  icon: Icons.fact_check_outlined,
  phase: WorkflowPhase.review,
  kind: StepKind.review,
);

Future<void> _pumpReview(WidgetTester tester, String profileId) async {
  tester.view.physicalSize = const Size(1280, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: CompositionReviewStep(
            step: _reviewStep,
            stepIndex: 0,
            plan: const CompositionPlan(),
            blueprint: const BlueprintDocument(
              project: ProjectSpec(id: 'probe', name: 'probe'),
            ),
            readiness: GenerationReadiness(profileId: profileId),
            onGenerate: () {},
            onGeneratePlanOnly: () {},
            onOpenStep: (_) {},
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  _reviewTests();
  testWidgets(
    'account/room composition button adds the fixed runtime and room rules table',
    (tester) async {
      await tester.pumpWidget(const PrototypeBuilderApp());
      await openPrototypeExamples(tester);
      final button = find.text('应用账号/房间组合');
      await tester.scrollUntilVisible(
        button,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.textContaining('读取启动 CSV 的房间上限'), findsOneWidget);
    },
  );

  for (final profile in [
    accountRoomCoreProfileId,
    accountRoomConfigProfileId,
  ]) {
    testWidgets('review does not promise disabled monitoring for $profile', (
      tester,
    ) async {
      await _pumpReview(tester, profile);
      expect(find.textContaining('监控未启用，无需监控凭据'), findsWidgets);
      expect(find.textContaining('+ 本机 JVM 监控'), findsNothing);
      expect(
        find.textContaining('启动 CSV 容量与重连窗口'),
        profile == accountRoomConfigProfileId ? findsWidgets : findsNothing,
      );
    });
  }

  testWidgets(
    'independent controls restore imported blueprint and apply both off',
    (tester) async {
      final account = const AccountAccessRequirementUseCase().addTo(
        const RoomLifecycleRequirementUseCase().addTo(
          const BlueprintDocument(
            project: ProjectSpec(id: 'ui-assembly', name: 'UI assembly'),
          ),
        ),
      );
      final blueprint = const AccountRoomCompositionRequirementUseCase().apply(
        account,
        config: true,
        monitoring: false,
      );
      AccountRoomFeatures? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AccountRoomAssemblyEditor(
              blueprint: blueprint,
              onApply: (value) => selected = value,
            ),
          ),
        ),
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const Key('account-room-monitor')),
            )
            .value,
        false,
      );
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const Key('account-room-config')),
            )
            .value,
        true,
      );
      await tester.tap(find.byKey(const Key('account-room-config')));
      await tester.pump();
      await tester.tap(find.text('应用账号/房间组合'));
      expect(selected!.profileId, accountRoomCoreProfileId);
    },
  );
}

void _reviewTests() {
  // 组合审查的“运行工程”一行必须说出启动配置、监控与质量门禁，
  // 否则用户要生成后翻 README 才知道工程带门禁。
  testWidgets(
    'config composition review names startup config and quality gate',
    (tester) async {
      await _pumpReview(tester, accountRoomConfigMonitorProfileId);
      expect(find.textContaining('启动 CSV 容量与重连窗口'), findsWidgets);
      expect(find.textContaining('本机 JVM 监控'), findsWidgets);
      expect(
        find.textContaining('质量门禁（-Pquality：LINE ≥ 60%、BRANCH ≥ 50%）'),
        findsWidgets,
      );
      expect(find.textContaining('房间状态在进程内存，重启不可恢复'), findsWidgets);
    },
  );

  testWidgets('monitor-only composition review omits startup config claim', (
    tester,
  ) async {
    await _pumpReview(tester, accountRoomMonitorProfileId);
    expect(find.textContaining('双人房间'), findsWidgets);
    expect(find.textContaining('启动 CSV 容量与重连窗口'), findsNothing);
    expect(
      find.textContaining('质量门禁（-Pquality：LINE ≥ 60%、BRANCH ≥ 50%）'),
      findsWidgets,
    );
  });
}
