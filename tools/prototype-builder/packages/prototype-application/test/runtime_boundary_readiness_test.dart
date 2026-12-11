import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  test('同一装配诊断只计一次，解释与稳定技术定位分开', () {
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'missing', name: '未完成职责'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline().copyWith(
          onlineCapabilities: [
            OnlineCapability.userData,
            OnlineCapability.statePush
          ],
        ).toJson(),
      },
    );
    final plan = const PrototypeComposer().compose(CompositionInput(
      blueprint: blueprint,
      catalog: builtInCatalog(),
    ));
    final result = const GenerationReadinessUseCase().check(
      blueprint: blueprint,
      plan: CompositionPlan(
          diagnostics: [...plan.diagnostics, ...plan.diagnostics]),
    );
    expect(plan.diagnostics.where((item) => item.blocking), hasLength(4));
    expect(result.blockers, hasLength(4));
    expect(result.ready, isFalse);
    expect(result.blockers.every((issue) => issue.diagnostic != null), isTrue);
    for (final issue in result.blockers) {
      expect(issue.message, issue.diagnostic!.explanation);
      expect(issue.message, isNot(contains(issue.diagnostic!.code)));
      expect(issue.message, isNot(contains(issue.diagnostic!.path)));
    }
  });

  test('同样文案的不同对象和同位置的不同原因不能被去重隐藏', () {
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'objects', name: '不同对象'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson()
      },
    );
    const first = Diagnostic(
        code: 'CHECK',
        severity: DiagnosticSeverity.error,
        path: 'architecture.roles.one',
        explanation: '缺少服务配置',
        blocking: true);
    const second = Diagnostic(
        code: 'CHECK',
        severity: DiagnosticSeverity.error,
        path: 'architecture.roles.two',
        explanation: '缺少服务配置',
        blocking: true);
    const otherReason = Diagnostic(
        code: 'CHECK',
        severity: DiagnosticSeverity.error,
        path: 'architecture.roles.one',
        explanation: '缺少运行位置',
        blocking: true);
    final result = const GenerationReadinessUseCase().check(
        blueprint: blueprint,
        plan: const CompositionPlan(
            diagnostics: [first, first, second, otherReason]));
    expect(result.blockers.where((issue) => issue.diagnostic?.code == 'CHECK'),
        hasLength(3));
    expect(result.ready, isFalse);
  });

  test('损坏的新运行边界保留阻断，不能回落房间方案或当成就绪', () {
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'invalid', name: '损坏边界'),
      extensions: {RuntimeBoundary.extensionKey: null},
    );
    final result = const GenerationReadinessUseCase().check(
        blueprint: blueprint,
        plan: const PrototypeComposer().compose(
            CompositionInput(blueprint: blueprint, catalog: builtInCatalog())));
    expect(result.ready, isFalse);
    expect(
        result.blockers.any((item) => item.message.contains('运行边界')), isTrue);
    expect(
        result.blockers.any((item) => item.message.contains('双玩家房间')), isFalse);
  });

  test('在线能力需求不能被旧运行方案忽略', () {
    final existing = const RoomLifecycleRequirementUseCase().addTo(
      const BlueprintDocument(project: ProjectSpec(id: 'test', name: 'test')),
    );
    final blueprint = BlueprintDocument.fromJson({
      ...existing.toJson(),
      'extensions': {
        RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline()
            .copyWith(onlineCapabilities: [OnlineCapability.chat]).toJson()
      },
    });
    final plan = const PrototypeComposer().compose(CompositionInput(
      blueprint: blueprint,
      catalog: builtInCatalog(),
    ));
    final result = const GenerationReadinessUseCase()
        .check(blueprint: blueprint, plan: plan);
    expect(result.ready, isFalse);
    expect(
        result.blockers.any((item) =>
            item.message.contains('聊天') &&
            item.area == GenerationReadinessArea.requirementCoverage),
        isTrue);
  });

  test('新增无房间或离线边界不能被可生成的旧房间方案忽略', () {
    final existing = const RoomLifecycleRequirementUseCase().addTo(
      const BlueprintDocument(project: ProjectSpec(id: 'test', name: 'test')),
    );
    GenerationReadiness check(BlueprintDocument blueprint) =>
        const GenerationReadinessUseCase().check(
          blueprint: blueprint,
          plan: const PrototypeComposer().compose(CompositionInput(
            blueprint: blueprint,
            catalog: builtInCatalog(),
          )),
        );
    expect(check(existing).ready, isTrue);
    for (final boundary in [
      RuntimeBoundary.localOnline(),
      RuntimeBoundary.offline()
    ]) {
      final revised = BlueprintDocument.fromJson({
        ...existing.toJson(),
        'extensions': {RuntimeBoundary.extensionKey: boundary.toJson()},
      });
      expect(check(revised).ready, isFalse);
      expect(
          check(revised).blockers.any((item) =>
              item.area == GenerationReadinessArea.requirementCoverage),
          isTrue);
    }
  });
}
