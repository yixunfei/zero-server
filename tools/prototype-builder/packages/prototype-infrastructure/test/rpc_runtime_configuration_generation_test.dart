import 'dart:convert';
import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

void main() {
  const empty =
      BlueprintDocument(project: ProjectSpec(id: 'query', name: 'Query'));
  final monitor = MonitorSchema.parse('{}');
  final config = ConfigCsvSchema.parse(configCsvExample);
  final designs = [
    const RpcQueryRequirementUseCase().apply(empty),
    const RpcMonitorRequirementUseCase().apply(empty, monitor),
    const NetworkRpcQueryRequirementUseCase().apply(empty, ['tcp']),
    const NetworkRpcMonitorRequirementUseCase().apply(empty, ['tcp'], monitor),
    const NetworkRpcConfigRequirementUseCase().apply(empty, ['tcp'], config),
    const NetworkRpcConfigMonitorRequirementUseCase()
        .apply(empty, ['tcp'], config, monitor),
  ];
  for (final original in designs) {
    test(
        '${original.requirements.nodes.single.id} consumes startup values before resources',
        () async {
      final service = original.architecture.roles.single.id;
      ConfigValue setting(String path, Object value, {bool local = false}) {
        final p = rpcRuntimeParameters.singleWhere((p) => p.path == path);
        return ConfigValue(
            path: path,
            type: p.type,
            unit: p.unit,
            value: value,
            source: 'test.user',
            scope: local ? ScopeKind.role : ScopeKind.project,
            scopeRef: local ? service : null,
            allowOverride: true);
      }

      final json = original.toJson();
      json['configuration'] = [
        setting('runtime.rpc.requestTimeoutMillis', 9000),
        setting('runtime.rpc.requestTimeoutMillis', 700, local: true),
        setting('runtime.rpc.trace.enabled', true),
        setting('runtime.rpc.maxInflight', 2),
        setting('runtime.rpc.retry.enabled', true),
        setting('runtime.rpc.retry.maxAttempts', 2),
        setting('runtime.rpc.retry.initialBackoffMillis', 25),
        setting('runtime.rpc.connection.connectTimeoutMillis', 321),
        setting('runtime.rpc.connection.brokerRequestTimeoutMillis', 456),
        setting('runtime.rpc.connection.startupTimeoutMillis', 2345),
        setting('runtime.rpc.connection.publishWaitMillis', 678),
        setting('runtime.rpc.connection.deliveryTimeoutMillis', 1234),
        setting('runtime.rpc.connection.bufferBytes', 32768),
        setting('runtime.rpc.connection.pollMillis', 45),
        setting('runtime.rpc.connection.maxPollRecords', 7),
      ].map((v) => v.toJson()).toList();
      final writer = _Writer();
      Future<void> generate(BlueprintDocument b, {String? root}) =>
          RepositoryGenerationService(writer: writer)
              .generate(
                  repositoryRoot:
                      root ?? Directory('../../../..').absolute.path,
                  outputDirectory:
                      '${Directory.systemTemp.path}/rpc-runtime-render-test',
                  blueprint: b,
                  catalog: builtInCatalog())
              .then((_) {});
      await generate(BlueprintDocument.fromJson(json));
      final files = {for (final f in writer.project!.files) f.path: f.contents};
      expect(files['src/main/resources/rpc-runtime.properties'],
          contains('runtime.rpc.requestTimeoutMillis=700\n'));
      expect(files['src/main/resources/rpc-runtime.properties'],
          contains('runtime.rpc.trace.enabled=true\n'));
      final report =
          jsonDecode(files['reports/rpc-runtime-configuration.json']!);
      expect(
          report['values']['runtime.rpc.requestTimeoutMillis']['sourceChain'], [
        'catalog.default',
        'project:query:test.user',
        'role:$service:test.user'
      ]);
      expect(report['verification'], 'not-run');
      final budgets = (jsonDecode(files['blueprint.json']!)['composition']
              ['contracts'] as List)
          .single['resourceBudget'];
      expect(budgets['rpcRequestTimeoutMillis'], 700);
      expect(budgets['rpcCallerInflight'], 2);
      expect(budgets['rpcProviderInflight'], 2);
      expect(budgets['rpcRetryMaxAttempts'], 2);
      expect(budgets['rpcRetryInitialBackoffMillis'], 25);
      expect(budgets['runtime.rpc.connection.startupTimeoutMillis'], 2345);
      expect(
          report['values']['runtime.rpc.connection.publishWaitMillis']['value'],
          678);
      expect(files['src/main/resources/rpc-runtime.properties'],
          contains('runtime.rpc.connection.bufferBytes=32768\n'));
      expect(files['src/main/resources/rpc-runtime.properties'],
          contains('runtime.rpc.connection.maxPollRecords=7\n'));
      expect(files['src/main/resources/rpc-runtime.properties'],
          contains('runtime.rpc.retry.enabled=true'));
      expect(files['reports/rpc-runtime-configuration.json'],
          contains('explicit-bounded-idempotent-transient-retry'));
      expect(
          budgets['handlerInflight'],
          original.requirements.nodes.single.id.startsWith('network.')
              ? 64
              : 2);
      expect(files['RUNTIME-CONFIGURATION.md'], contains('零表示只传播不记录'));

      expect(
          files.entries
              .where((e) =>
                  e.key.startsWith('src/main/java/') &&
                  e.key.endsWith('Main.java'))
              .any((e) => e.value.contains('"/rpc-runtime.properties"')),
          isTrue);
      final ownership =
          jsonDecode(files['reports/file-ownership.json']!)['files'] as List;
      for (final path in [
        'src/main/resources/rpc-runtime.properties',
        'reports/rpc-runtime-configuration.json',
        'RUNTIME-CONFIGURATION.md'
      ]) {
        expect(ownership.where((v) => v['path'] == path).single['sourceRef'],
            'runtime.rpc.configuration');
      }
      for (final bad in [
        setting('runtime.rpc.maxInflight', 0),
        const ConfigValue(
            path: 'unknown',
            type: 'int',
            value: 1,
            source: 'test',
            scope: ScopeKind.project),
      ]) {
        final invalid = original.toJson();
        invalid['configuration'] = [bad.toJson()];
        writer.project = null;
        await expectLater(
            generate(BlueprintDocument.fromJson(invalid),
                root: 'missing-source'),
            throwsA(isA<ProjectGenerationException>()));
        expect(writer.project, isNull);
      }
    });
  }
}

class _Writer implements ProjectWriterPort {
  GeneratedProject? project;
  @override
  Future<ProjectWriteReport> write(
      String outputDirectory, GeneratedProject project) async {
    this.project = project;
    return ProjectWriteReport(outputDirectory: outputDirectory);
  }
}
