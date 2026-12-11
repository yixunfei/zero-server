import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

const owner = BlueprintObject(
    id: 'service.custom-query',
    kind: 'role',
    name: '自定义查询',
    scope: ScopeKind.role);
BlueprintDocument design(List<ConfigValue> values) => BlueprintDocument(
    project: const ProjectSpec(id: 'custom', name: '自定义'),
    architecture: const ArchitectureBlueprint(roles: [owner]),
    configuration: values);
ConfigValue value(String path, Object value,
    {bool role = false, bool allow = false}) {
  final p = rpcRuntimeParameters.singleWhere((p) => p.path == path);
  return ConfigValue(
      path: path,
      type: p.type,
      unit: p.unit,
      value: value,
      source: 'user',
      scope: role ? ScopeKind.role : ScopeKind.project,
      scopeRef: role ? owner.id : null,
      allowOverride: allow);
}

void main() {
  test('自定义服务ID使用共享覆盖链，零采样与关闭分开', () {
    final configured = RpcRuntimeConfiguration.resolve(
        design([
          value('runtime.rpc.requestTimeoutMillis', 8000, allow: true),
          value('runtime.rpc.requestTimeoutMillis', 750, role: true),
          value('runtime.rpc.trace.enabled', true),
          value('runtime.rpc.trace.samplePerMille', 0),
        ]),
        owner.id);
    expect(configured.diagnostics, isEmpty);
    expect(configured.values['runtime.rpc.requestTimeoutMillis']!.value, 750);
    expect(configured.values['runtime.rpc.requestTimeoutMillis']!.sourceChain, [
      'catalog.default',
      'project:custom:user',
      'role:service.custom-query:user'
    ]);
    expect(configured.toProperties(),
        contains('runtime.rpc.trace.enabled=true\n'));
    expect(configured.toProperties(),
        contains('runtime.rpc.trace.samplePerMille=0\n'));
    expect(configured.toProperties().trim().split('\n'), hasLength(22));
  });
  test('连接预算覆盖、范围和跨字段错误使用同一来源与定位', () {
    final settings = RpcRuntimeConfiguration.resolve(
        design([
          value('runtime.rpc.connection.connectTimeoutMillis', 500,
              allow: true),
          value('runtime.rpc.connection.connectTimeoutMillis', 250, role: true),
          value('runtime.rpc.connection.brokerRequestTimeoutMillis', 700),
          value('runtime.rpc.connection.deliveryTimeoutMillis', 800),
        ]),
        owner.id);
    expect(settings.valid, isTrue);
    expect(
        settings.values['runtime.rpc.connection.connectTimeoutMillis']!.value,
        250);
    expect(
        settings.values['runtime.rpc.connection.connectTimeoutMillis']!
            .sourceChain.last,
        'role:service.custom-query:user');
    expect(
        settings.applyToContractBudget(
            {})['runtime.rpc.connection.connectTimeoutMillis'],
        250);
    for (final suffix in ['startupTimeoutMillis', 'deliveryTimeoutMillis']) {
      final invalid = RpcRuntimeConfiguration.resolve(
          design([
            value('runtime.rpc.connection.$suffix', 999),
          ]),
          owner.id);
      expect(invalid.valid, isFalse);
      expect(invalid.diagnostics.single.code, 'RPC-CONFIG-05');
      expect(invalid.diagnostics.single.path,
          'configuration.runtime.rpc.connection.$suffix');
      expect(invalid.toProperties, throwsStateError);
    }
    for (final bad in [
      value('runtime.rpc.connection.bufferBytes', 16383),
      value('runtime.rpc.connection.pollMillis', 0),
      value('runtime.rpc.connection.maxPollRecords', 1025),
    ]) {
      expect(RpcRuntimeConfiguration.resolve(design([bad]), owner.id).valid,
          isFalse);
    }
  });
  test('安全重试显式选择，跨字段冲突保留结构化定位', () {
    final enabled = RpcRuntimeConfiguration.resolve(
        design([
          value('runtime.rpc.retry.enabled', true),
          value('runtime.rpc.retry.maxAttempts', 2),
          value('runtime.rpc.retry.initialBackoffMillis', 70),
        ]),
        owner.id);
    expect(enabled.valid, isTrue);
    expect(enabled.toProperties(), contains('runtime.rpc.retry.enabled=true'));
    expect(enabled.applyToContractBudget({})['rpcRetryMaxAttempts'], 2);
    expect(enabled.applyToFailurePolicy({})['unknownResult'],
        'attempt-summary-preserves-unknown-outcomes');
    final invalid = RpcRuntimeConfiguration.resolve(
        design([
          value('runtime.rpc.retry.initialBackoffMillis', 70),
          value('runtime.rpc.retry.maxBackoffMillis', 60),
        ]),
        owner.id);
    expect(invalid.diagnostics.single.code, 'RPC-CONFIG-04');
    expect(invalid.diagnostics.single.path,
        'configuration.runtime.rpc.retry.maxBackoffMillis');
    expect(invalid.toProperties, throwsStateError);
  });
  test('未知字段、错类型和禁止覆盖不会生成伪有效配置', () {
    for (final values in <List<ConfigValue>>[
      [value('runtime.rpc.maxInflight', 0)],
      [value('runtime.rpc.trace.enabled', 1)],
      [value('runtime.rpc.requestTimeoutMillis', 300001)],
      [value('runtime.rpc.trace.retainedSpans', 4097)],
      [
        value('runtime.rpc.maxInflight', 2),
        value('runtime.rpc.maxInflight', 3, role: true)
      ],
      [
        value('runtime.rpc.maxInflight', 2),
        value('runtime.rpc.maxInflight', 3)
      ],
      [
        const ConfigValue(
            path: 'runtime.rpc.unknown',
            type: 'int',
            value: 1,
            source: 'user',
            scope: ScopeKind.project)
      ],
    ]) {
      final result = RpcRuntimeConfiguration.resolve(design(values), owner.id);
      expect(result.valid, isFalse);
      expect(result.toProperties, throwsStateError);
    }
    expect(
        RpcRuntimeConfiguration.resolve(design([]), 'missing').valid, isFalse);
  });
  test('计划预算读取有效RPC值并保留网络执行器预算，非法值不冒充默认', () {
    const empty =
        BlueprintDocument(project: ProjectSpec(id: 'budget', name: '预算'));
    for (final original in [
      const RpcQueryRequirementUseCase().apply(empty),
      const NetworkRpcQueryRequirementUseCase().apply(empty, ['tcp']),
    ]) {
      final json = original.toJson();
      json['configuration'] = [
        value('runtime.rpc.requestTimeoutMillis', 700).toJson(),
        value('runtime.rpc.maxInflight', 2).toJson(),
        value('runtime.rpc.trace.enabled', true).toJson(),
        value('runtime.rpc.trace.samplePerMille', 0).toJson(),
      ];
      CompositionPlan plan(Map<String, dynamic> json) =>
          const PrototypeComposer().compose(CompositionInput(
              blueprint: BlueprintDocument.fromJson(json),
              catalog: builtInCatalog()));
      final budget = plan(json).contracts.single.resourceBudget;
      expect(budget['deadlineMs'], 700);
      expect(budget['rpcCallerInflight'], 2);
      expect(budget['rpcProviderInflight'], 2);
      expect(budget['handlerInflight'], usesNetworkRpcQuery(original) ? 64 : 2);
      expect(budget['traceSamplePerMille'], 0);
      json['configuration'] = [value('runtime.rpc.maxInflight', 0).toJson()];
      final invalid = plan(json);
      expect(
          invalid.diagnostics
              .any((d) => d.code == 'RPC-CONFIG-01' && d.blocking),
          isTrue);
      expect(
          invalid.contracts.single.resourceBudget
              .containsKey('rpcCallerInflight'),
          isFalse);
      expect(invalid.contracts.single.resourceBudget.containsKey('deadlineMs'),
          isFalse);
    }
  });
}
