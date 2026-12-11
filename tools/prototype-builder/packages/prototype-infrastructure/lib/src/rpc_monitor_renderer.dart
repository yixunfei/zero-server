import 'rpc_runtime_configuration_files.dart';
import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'foundation_files.dart';
import 'generated_diagnostic_logging.dart';
import 'generated_project_quality.dart';
import 'monitor_java.dart';
import 'repository_source_snapshot.dart';
import 'rpc_monitor_java.dart';
import 'rpc_monitor_test_java.dart';
import 'rpc_query_templates.dart';
import 'runtime_design_files.dart';
import 'snapshot_validation.dart';

/// 精确组合的源码、资产与受管文件。
class RpcMonitorProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  const RpcMonitorProjectRenderer(this.snapshot);

  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final resolved = RpcMonitorPlan.resolve(blueprint);
    if (resolved.blockers.isNotEmpty)
      throw ProjectGenerationException(resolved.blockers.first);
    final refs = blueprint.requirements.nodes.map((n) => n.id).toList();
    GeneratedProjectFile file(String path, String contents,
            [String source = rpcMonitorProfileId]) =>
        GeneratedProjectFile(
            path: path,
            contents: contents,
            sourceRef: source,
            requirementRefs: refs);
    final files = [
      file(
          'pom.xml',
          withGeneratedQualityProfile(
              withDiagnosticLogging(rpcQueryPom(snapshot)))),
      file('README.md', '$rpcMonitorReadme\n$runtimeDesignReadme'),
      file('rpc-query-setup.md',
          '# RPC 外部配置与安全边界\n\n${rpcQueryReadme.substring(rpcQueryReadme.indexOf('外部 UTF-8 properties')).replaceAll('完整配置表/监控', '完整配置表')}'),
      file(
          'src/main/resources/simplelogger.properties',
          diagnosticLoggingProperties
              .replaceFirst('defaultLogLevel=info', 'defaultLogLevel=warn')
              .replaceFirst('business logging stays with zero-log.',
                  'application outcomes use RPC_MONITOR_* markers.')),
      file('src/main/java/group/zn/zero/prototype/RpcMonitorMain.java',
          rpcMonitorJava(resolved.monitor!)),
      file('src/main/java/group/zn/zero/prototype/EchoQueryService.java',
          rpcQueryService),
      file('src/test/java/group/zn/zero/prototype/QueryContractTest.java',
          rpcQueryTest),
      file('src/test/java/group/zn/zero/prototype/RpcMonitorContractTest.java',
          rpcMonitorTest),
      file(
          'src/test/java/group/zn/zero/prototype/monitor/MonitorContractTest.java',
          monitorContractTest),
      file('monitor-schema.json', resolved.monitor!.toText()),
      ...monitorCapabilityFiles(resolved.monitor!, file),
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
      file(
          'reports/rpc-monitor-implementation.json',
          const JsonEncoder.withIndent('  ').convert({
            'profile': rpcMonitorProfileId,
            'contractBudgetSemantics': 'defaults-and-protocol-invariants',
            'effectiveRpcConfiguration':
                'reports/rpc-runtime-configuration.json',
            'contract': rpcMonitorContract,
            'monitorSchema': resolved.monitor!.toJson(),
            'quality': generatedQualityManifest,
            'runtimeDependencies': diagnosticLoggingDependencies,
            'modules': snapshot.modules.map((m) => m.id).toList(),
          })),
      ...runtimeDesignFiles(blueprint, plan, catalog, requirementRefs: refs),
      for (final source in snapshot.files)
        file(source.path, source.contents, source.sourceRef),
    ];
    appendRpcRuntimeConfigurationFiles(files, blueprint, rpcMonitorOwner.id,
        (path, contents) => file(path, contents, 'runtime.rpc.configuration'));
    appendGeneratedQualityFiles(
        files, (path, contents) => file(path, contents));
    files.add(file(
        'reports/file-ownership.json',
        const JsonEncoder.withIndent('  ').convert({
          'schema': 'zero.prototype.file-ownership',
          'schemaVersion': '1.0.0',
          'files': [
            for (final f in files)
              {
                'path': f.path,
                'owner': f.owner.name,
                'sourceRef': f.sourceRef,
                'requirementRefs': f.requirementRefs,
                'conflictPolicy': 'fail'
              }
          ]
        })));
    return GeneratedProject(
        projectId: blueprint.project.id,
        profileId: rpcMonitorProfileId,
        files: List.unmodifiable(files));
  }
}

const rpcMonitorReadme = '''# 认证 Kafka 查询与 JVM 监控

Java 21 / Maven；运行 `mvn -Pquality clean verify dependency:copy-dependencies -DincludeScope=runtime`。
分别为 provider 和 caller 设置外部 `ZERO_RPC_CONFIG_FILE`，并设置独立的
`ZERO_MONITOR_BEARER_TOKEN`（32–128 位 URL-safe 字符，不放入命令或工程）。
运行 `java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.RpcMonitorMain provider 0`
和 `java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.RpcMonitorMain caller 0 input.txt`。
POSIX 使用冒号分隔 classpath。provider 标准输入一行或 EOF 关闭；caller 一次查询后关闭，
监控仅覆盖 caller 存续期。MONITOR_LISTEN 输出回环端口；/metrics、/health、/ready 均须 bearer。
ready 只表示 JVM 样本新鲜，不表示 Kafka 连接或业务就绪。关闭先排空查询再关闭监控和受管线程。
要替换业务，在用户文件实现 QueryService 并使用 RpcMonitorMain 的构造器；自行拥有业务资源。
外部 RPC 配置、SASL_SSL、ACL、期限、未知结果及重试边界见本工程 rpc-query-setup.md；不得记录材料或 payload。
observability 包含外部 Prometheus/Grafana 示例，不自动部署；没有公网 TLS 或生产容量承诺。
''';
