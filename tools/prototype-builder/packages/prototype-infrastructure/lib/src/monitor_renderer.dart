import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'monitor_assets.dart';
import 'foundation_files.dart';
import 'snapshot_validation.dart';
import 'monitor_java.dart';
import 'repository_source_snapshot.dart';
import 'runtime_design_files.dart';

/// 固定监控 profile 的独立源码供应、资产与所有权清单。
class MonitorProjectRenderer implements ProjectRendererPort {
  /// 写入前固定的真实生产源码及 POM 来源。
  final RepositorySourceSnapshot snapshot;
  const MonitorProjectRenderer(this.snapshot);
  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final monitor = MonitorPlan.resolve(blueprint);
    if (monitor.blockers.isNotEmpty)
      throw ProjectGenerationException(monitor.blockers.first);
    final s = monitor.schema!;
    final text = s.toText();
    GeneratedProjectFile file(String path, String content,
            [String source = monitorProfileId]) =>
        GeneratedProjectFile(
            path: path,
            contents: content,
            sourceRef: source,
            requirementRefs: const [monitorRequirementId]);
    final files = [
      file('pom.xml', _pom()),
      file('README.md', '${_readme(s)}\n$runtimeDesignReadme'),
      file('monitor-schema.json', text),
      file('src/main/java/group/zn/zero/prototype/monitor/MonitorMain.java',
          monitorMain(s)),
      file(
          'src/test/java/group/zn/zero/prototype/monitor/MonitorContractTest.java',
          monitorContractTest),
      ...monitorCapabilityFiles(s, file),
      file('observability/README.md', _observabilityReadme),
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
      file(
          'reports/monitor-manifest.json',
          _json({
            'profile': monitorProfileId,
            'schemaFile': 'monitor-schema.json',
            'schemaSha256': sha256.convert(utf8.encode(text)).toString(),
            'schema': s.toJson(),
            'contract': monitorContract,
            'modules': snapshot.modules.map((m) => m.id).toList(),
            'job': monitorJob,
            'scrapeIntervalSeconds': 5,
            'scrapeTimeoutSeconds': 2,
            'evaluationIntervalSeconds': 5,
            'rules': monitorExpressions(s),
            'httpJvmProperties': {
              'jdk.httpserver.maxConnections': 32,
              'sun.net.httpserver.maxReqHeaders': 32,
              'sun.net.httpserver.maxReqTime': 5,
              'sun.net.httpserver.maxRspTime': 5,
              'sun.net.httpserver.idleInterval': 5,
              'sun.net.httpserver.clockTick': 1000,
              'sun.net.httpserver.timerMillis': 1000
            },
            'gaps': [
              'business metrics',
              'profile composition',
              'remote exposure/TLS/RBAC',
              'runtime provider auto activation',
              'deployment/notifications',
              'long duration capacity/SLO'
            ],
          })),
      ...runtimeDesignFiles(blueprint, plan, catalog,
          requirementRefs: const [monitorRequirementId]),
      for (final f in snapshot.files) file(f.path, f.contents, f.sourceRef),
    ];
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
          ]
        })));
    return GeneratedProject(
        projectId: blueprint.project.id,
        profileId: monitorProfileId,
        files: List.unmodifiable(files));
  }

  String _pom() {
    final roots = snapshot.modules
        .map((m) => '<source>vendor/${m.id}/src/main/java</source>')
        .join();
    return '''<project xmlns="http://maven.apache.org/POM/4.0.0">
  <modelVersion>4.0.0</modelVersion><groupId>group.zn.zero.prototype</groupId><artifactId>monitor-jvm-local</artifactId><version>0.1.0-SNAPSHOT</version>
  <properties><maven.compiler.release>21</maven.compiler.release><project.build.sourceEncoding>UTF-8</project.build.sourceEncoding></properties>
  <dependencies><dependency><groupId>org.junit.jupiter</groupId><artifactId>junit-jupiter</artifactId><version>5.11.4</version><scope>test</scope></dependency></dependencies>
  <build><plugins>
    <plugin><groupId>org.codehaus.mojo</groupId><artifactId>build-helper-maven-plugin</artifactId><version>3.6.1</version><executions><execution><id>vendor</id><phase>generate-sources</phase><goals><goal>add-source</goal></goals><configuration><sources>$roots</sources></configuration></execution></executions></plugin>
    <plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-compiler-plugin</artifactId><version>3.14.0</version></plugin>
    <plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-surefire-plugin</artifactId><version>3.2.5</version></plugin>
    <plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-dependency-plugin</artifactId><version>3.8.1</version></plugin>
  </plugins></build>
</project>
''';
  }
}

String _json(Object v) => const JsonEncoder.withIndent('  ').convert(v);
String _readme(MonitorSchema s) => '''# JVM 本机监控

Java 21 / Maven 独立工程，来源闭包见 reports/repository-source.json。监控当前 JVM，自身 ready 不代表游戏或外部依赖可接流量。

1. mvn test package
2. 在运行环境设置 ZERO_MONITOR_BEARER_TOKEN：32–128 个 ASCII 字母、数字、下划线或减号。不要写入本目录、命令参数或版本库。
3. java -cp target/classes group.zn.zero.prototype.monitor.MonitorMain 0

输出 MONITOR_LISTEN 127.0.0.1:实际端口。端口可指定0–65535；可选第二个参数1–3600为运行秒数，省略或0持续运行。Ctrl+C关闭。非法输入/绑定失败以固定 MONITOR_ERROR ZERO-MONITOR-* 非零退出，关闭自有资源。

GET /metrics、/health、/ready 全部需要 Authorization: Bearer 运行凭据。query、编码路径、其他方法及重复认证拒绝；Cache-Control: no-store。

采样固定延迟 ${s.sampleIntervalMillis}ms；超过 ${3 * s.sampleIntervalMillis}ms移除JVM数据并not-ready。内存/线程必需，GC/CPU不支持允许ready；异常组不复用旧值，下周期恢复。无样本显式timestamp。固定11定义/最多17series，64KiB响应预算。

资源：1采样线程、最多2HTTP线程/16排队/32连接；JDK dispatcher/timer和JVM线程另计。HTTP全局实现参数只适用于本独立JDK21入口；秒级超时配合1秒检查，非精确硬期限、非请求总字节上限。关闭先永久not-ready，再cancel/stop，最后累计3秒await；不可中断native读取不能被强杀保证。

外部规则/导入步骤见 observability/README.md。heap比率 ${s.heapWarningRatio}、持续 ${s.alertHoldSeconds}s。修改schema后重新生成，不提供在线修改。

本地Bearer不是操作系统隔离，无TLS。远程、业务指标、其他profile组合、部署和通知延后；不装配进程内告警器，也不自动启用旧MonitorRuntimeComponent provider。
''';
const _observabilityReadme = '''# 外部观测资产

将 prometheus.yml.example 复制到本机私有配置目录，将 target 替换为运行输出的127.0.0.1端口，credentials_file替换为产物目录以外的私有token文件（与进程环境凭据一致，限制文件权限）。同步 rules.yml，并按配置文件位置修正rule_files。不提交token文件。

在本目录运行 promtool check rules rules.yml 和 promtool test rules rules-test.yml；替换示例配置占位后运行 promtool check config。抓取/评估均5秒、抓取超时2秒。规则覆盖target down、not-ready、采样过期和heap高；前三个for10秒，heap持续时间由schema生成。max缺失/0不触发heap。GC counter随进程/bean集合变化可reset，rate按reset解释。

文本解析及基数检查可用 promtool check metrics --extended --lint=none（stdin传入原始LF指标文本）。默认lint会对契约固定的zero_jvm_thread_count和zero_jvm_loaded_class_count两个gauge提出_count后缀命名建议；保留名称，不将默认lint告警宣称为全部通过。

启动独立Prometheus并查看Targets/up。Grafana Import dashboard.json，选择Prometheus datasource；六面板固定job，平台不支持显示No data，不用0冒充。模板校验不等于已部署，实际导入需自己的Grafana实例。

规则可能同时触发；抑制、通知/恢复消息、路由和Alertmanager未配置。不能检测Prometheus自身停机或所有target配置被删除。无通知凭据、不发送消息、不自动部署。
''';
