import 'config_monitor_test_java.dart';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'config_monitor_java.dart';
import 'monitor_java.dart';
import 'generated_project_quality.dart';
import 'foundation_files.dart';
import 'snapshot_validation.dart';
import 'config_csv_templates.dart';
import 'repository_source_snapshot.dart';
import 'runtime_design_files.dart';

/// schema 驱动的独立 Java 工程，每个输出关联需求及来源。
class ConfigMonitorProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  const ConfigMonitorProjectRenderer(this.snapshot);
  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final config = ConfigMonitorPlan.resolve(blueprint);
    if (config.blockers.isNotEmpty)
      throw ProjectGenerationException(config.blockers.first);
    final schema = config.config!;
    final schemaText = schema.toText();
    final hash = sha256.convert(utf8.encode(schemaText)).toString();
    final refs = blueprint.requirements.nodes.map((n) => n.id).toList();
    GeneratedProjectFile file(String path, String content,
            [String source = configMonitorProfileId]) =>
        GeneratedProjectFile(
            path: path,
            contents: content,
            sourceRef: source,
            requirementRefs: refs);
    const java = 'src/main/java/group/zn/zero/prototype/config';
    final files = [
      file(
          'pom.xml',
          configCsvPom(snapshot,
              artifactId: configMonitorProfileId, includeQuality: true)),
      file('README.md', '$configMonitorReadme\n$runtimeDesignReadme'),
      ...configCapabilityFiles(schema, file, startupProcessTest: false),
      file('$java/ConfigMonitorMain.java', configMonitorMain(config.monitor!)),
      file('monitor-schema.json', config.monitor!.toText()),
      ...monitorCapabilityFiles(config.monitor!, file),
      file(
          'src/test/java/group/zn/zero/prototype/monitor/MonitorContractTest.java',
          monitorContractTest),
      file(
          'src/test/java/group/zn/zero/prototype/config/ConfigMonitorContractTest.java',
          configMonitorContractTest),
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
      file(
          'reports/config-manifest.json',
          _json({
            'profile': configMonitorProfileId,
            'schemaSha256': hash,
            'schemaFile': 'config-schema.json',
            'contract': configMonitorContract,
            'quality': generatedQualityManifest,
            'monitor': config.monitor!.toJson(),
            'tables': schema.tables.map((t) => t.toJson()).toList(),
            'modules': snapshot.modules.map((m) => m.id).toList(),
            'gaps': [
              'online reload',
              'cluster publication',
              'filesystem transaction',
              'GM'
            ],
          })),
      ...runtimeDesignFiles(blueprint, plan, catalog, requirementRefs: refs),
      for (final f in snapshot.files) file(f.path, f.contents, f.sourceRef),
    ];
    appendGeneratedQualityFiles(files, file);
    files.add(file(
        'reports/file-ownership.json',
        _json({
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
          ],
        })));
    return GeneratedProject(
        projectId: blueprint.project.id,
        profileId: configMonitorProfileId,
        files: List.unmodifiable(files));
  }

  String _json(Object value) =>
      const JsonEncoder.withIndent('  ').convert(value);
}

const configMonitorReadme = '''# CSV启动配置与JVM本机监控（无GM）

Java21/Maven独立工程；来源见reports/repository-source.json。先运行 mvn -Pquality clean verify，quality复用Checkstyle/PMD/SpotBugs/JaCoCo，生成胶合LINE≥60%、BRANCH≥50%。

运行 mvn dependency:copy-dependencies，然后在运行环境设置ZERO_MONITOR_BEARER_TOKEN（32–128位URL-safe ASCII，勿写入命令参数或版本库）：

java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.config.ConfigMonitorMain config 0 0

参数为配置目录、端口（0自动）、可选运行秒数（0持续，最大3600）。POSIX classpath使用冒号。CSV完整加载且引用校验后才启动监控，失败无回退；修改CSV后重启。MONITOR_LISTEN输出实际回环端口；Ctrl+C关闭。

GET /metrics、/health、/ready均要求Authorization: Bearer凭据。ready表示启动配置已加载且JVM采样新鲜，不表示业务可接流量。采样异常/过期移除旧JVM值；恢复在下周期。关闭永久not-ready，停止HTTP及采样，然后累计3秒await执行器。绑定失败回滚。仅配置加载期间持有受管IO，不让业务创建线程池。

继续开发：在src/main/java的新包增加自己的入口，用try(var app = new ConfigMonitorMain(Path.of("config"), 0, token))管理，app.start()后通过app.config()捕获同一不可变GameConfig读取多表。用户新文件再生成保留；受管文件编辑会拒绝。显式生成独立CSV/独立monitor/本组合蓝图到同一目录可切换，移除已关闭能力的受管文件。旧两需求混合蓝图仍拒绝，请创建规范蓝图而非隐式转换。

observability下提供Prometheus示例、规则及Grafana dashboard；凭据文件放工程之外，替换target为实际端口。未自动部署或验证Grafana导入/通知。无GM、审批、审计、在线发布、数据库、RPC。监控预算：1采样线程、最多2HTTP线程/16排队/32连接、64KiB响应；JDK额外线程另计。无远程TLS或生产容量承诺。
''';
