import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';
import 'support/generation_profile_examples.dart';

void main() {
  test('六RPC入口非法参数只报告一次且保留作用服务与定位，修正后可生成', () {
    final examples = runtimeProfileReviewExamples();
    final consumers = <String, List<String> Function(BlueprintDocument)>{
      rpcQueryProfileId: (b) => RpcQueryPlan.resolve(b).blockers,
      rpcMonitorProfileId: (b) => RpcMonitorPlan.resolve(b).blockers,
      networkRpcQueryProfileId: (b) => NetworkRpcQueryPlan.resolve(b).blockers,
      networkRpcMonitorProfileId: (b) =>
          NetworkRpcMonitorPlan.resolve(b).blockers,
      networkRpcConfigProfileId: (b) =>
          NetworkRpcConfigPlan.resolve(b).blockers,
      networkRpcConfigMonitorProfileId: (b) =>
          NetworkRpcConfigMonitorPlan.resolve(b).blockers,
    };
    for (final entry in consumers.entries) {
      final base = examples[entry.key]!;
      for (final bad in [0, '', 'unknown']) {
        final json = base.toJson();
        json['configuration'] = [
          const ConfigValue(
            path: 'runtime.rpc.requestTimeoutMillis',
            type: 'int',
            unit: 'ms',
            value: 0,
            source: 'user',
            scope: ScopeKind.project,
          ).toJson()
            ..['value'] = bad
        ];
        final invalid = BlueprintDocument.fromJson(json);
        final plan = const PrototypeComposer().compose(
            CompositionInput(blueprint: invalid, catalog: builtInCatalog()));
        final readiness = const GenerationReadinessUseCase()
            .check(blueprint: invalid, plan: plan);
        final message = RpcRuntimeConfiguration.resolve(
                invalid, base.requirements.nodes.single.ownerRef!)
            .diagnostics
            .single
            .explanation;
        expect(entry.value(invalid), contains(message));
        final matches = readiness.blockers.where((b) => b.message == message);
        expect(matches, hasLength(1), reason: '${entry.key}: $bad');
        expect(matches.single.diagnostic?.relatedIds,
            [base.requirements.nodes.single.ownerRef]);
        expect(matches.single.diagnostic?.path,
            'configuration.runtime.rpc.requestTimeoutMillis');
        expect(readiness.ready, isFalse);
        // 调用方即使未预先组合，也不能绕过RPC参数准入。
        final withoutPlan = const GenerationReadinessUseCase()
            .check(blueprint: invalid, plan: const CompositionPlan());
        expect(withoutPlan.ready, isFalse);
        expect(withoutPlan.blockers.where((b) => b.message == message),
            hasLength(1));
      }
      expect(entry.value(base), isEmpty);
      expect(
          const GenerationReadinessUseCase()
              .check(
                  blueprint: base,
                  plan: const PrototypeComposer().compose(CompositionInput(
                      blueprint: base, catalog: builtInCatalog())))
              .ready,
          isTrue);
    }
  });

  test('同文案不同服务保留，完全相同诊断合并', () {
    final base = runtimeProfileReviewExamples()[rpcQueryProfileId]!;
    Diagnostic issue(String service) => Diagnostic(
        code: 'RPC-CONFIG-01',
        severity: DiagnosticSeverity.error,
        path: 'configuration.runtime.rpc.maxInflight',
        relatedIds: [service],
        explanation: '最大在途请求需要正整数。',
        blocking: true);
    final result = const GenerationReadinessUseCase().check(
        blueprint: base,
        plan: CompositionPlan(diagnostics: [
          issue('service.a'),
          issue('service.b'),
          issue('service.a')
        ]));
    expect(result.blockers, hasLength(2));
    expect(result.blockers.map((b) => b.diagnostic!.relatedIds.single),
        ['service.a', 'service.b']);
    expect(result.ready, isFalse);
  });

  test('未消费及未知参数保留具体路径，不因相同文案合并', () {
    final json = runtimeProfileReviewExamples()[rpcQueryProfileId]!.toJson();
    json['configuration'] = [
      for (final path in [
        'runtime.rpc.unknown',
        'runtime.other.a',
        'runtime.other.b'
      ])
        ConfigValue(
                path: path,
                type: 'int',
                value: 1,
                source: 'user',
                scope: ScopeKind.project)
            .toJson()
    ];
    final invalid = BlueprintDocument.fromJson(json);
    final direct = RpcQueryPlan.resolve(invalid);
    expect(direct.blockers, hasLength(3));
    expect(() => direct.blockers.clear(), throwsUnsupportedError);
    final result = const GenerationReadinessUseCase().check(
        blueprint: invalid,
        plan: const PrototypeComposer().compose(
            CompositionInput(blueprint: invalid, catalog: builtInCatalog())));
    expect(result.blockers.where((b) => b.diagnostic?.code == 'RPC-CONFIG-03'),
        hasLength(2));
    expect(result.blockers.where((b) => b.diagnostic?.code == 'RPC-CONFIG-01'),
        hasLength(1));
    expect(result.ready, isFalse);
  });
}
