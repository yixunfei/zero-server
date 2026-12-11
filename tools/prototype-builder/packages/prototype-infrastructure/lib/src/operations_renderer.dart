import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'gm_java.dart';
import 'gm_capability_java.dart';
import 'gm_application_java.dart';
import 'gm_main_java.dart';
import 'monitor_assets.dart';
import 'operations_java.dart';
import 'operations_test_java.dart';
import 'gm_test_java.dart';
import 'repository_source_snapshot.dart';
import 'snapshot_validation.dart';
import 'generated_project_quality.dart';
import 'runtime_design_files.dart';

/// 本机运维组合 renderer；GM 与监控源码共享一个明确的文件所有权清单。
class LocalOperationsProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  const LocalOperationsProjectRenderer(this.snapshot);

  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    final resolved = LocalOperationsPlan.resolve(blueprint);
    _validateSnapshot();
    if (resolved.blockers.isNotEmpty)
      throw ProjectGenerationException(resolved.blockers.first);
    final schema = resolved.schema!;
    final monitorSchema = MonitorSchema.parse(jsonEncode({
      'sampleIntervalMillis': schema.sampleIntervalMillis,
      'heapWarningRatio': schema.heapWarningRatio,
      'alertHoldSeconds': schema.alertHoldSeconds,
    }));
    GeneratedProjectFile file(String path, String contents,
            [String source = localOperationsProfileId]) =>
        GeneratedProjectFile(
            path: path,
            contents: contents,
            sourceRef: source,
            requirementRefs: const [localOperationsRequirementId]);
    const gm = 'src/main/java/group/zn/zero/prototype/gm';
    final files = <GeneratedProjectFile>[
      file('pom.xml', _pom()),
      file('README.md', '${_readme()}\n$runtimeDesignReadme'),
      file('local-operations-schema.json', schema.toText()),
      file('src/main/java/group/zn/zero/prototype/ops/LocalOperationsMain.java',
          localOperationsMainJava(schema)),
      file('$gm/MaintenanceState.java', gmMaintenanceStateJava),
      file('$gm/GmCapability.java', gmCapabilityJava),
      file('$gm/MaintenanceApprovals.java', gmMaintenanceApprovalJava),
      file('$gm/LocalGmIdentity.java', gmMaintenanceIdentityJava),
      file('$gm/GmAuditFileStore.java', gmMaintenanceAuditJava),
      file('$gm/GmApplication.java', gmApplicationJava),
      file('$gm/MaintenanceCommand.java', gmCommandsJava),
      file('$gm/TimedGmAuditStore.java', gmTimedAuditJava),
      file('$gm/GmComponent.java', gmComponentJava),
      file(
          'src/test/java/group/zn/zero/prototype/ops/LocalOperationsContractTest.java',
          localOperationsContractTest),
      file('src/test/java/group/zn/zero/prototype/gm/GmContractTest.java',
          gmContractTestJava(componentType: 'GmComponent')),
      file('observability/prometheus.yml.example', monitorPrometheus),
      file('observability/rules.yml', monitorRules(monitorSchema)),
      file('observability/rules-test.yml', monitorRuleTests(monitorSchema)),
      file('observability/dashboard.json', monitorDashboard()),
      file('observability/README.md', _observabilityReadme),
      ...runtimeDesignFiles(blueprint, plan, catalog,
          requirementRefs: const [localOperationsRequirementId]),
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
      file('reports/ops-manifest.json', _manifest(schema)),
      for (final f in snapshot.files) file(f.path, f.contents, f.sourceRef),
    ];
    appendGeneratedQualityFiles(files, file);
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
        profileId: localOperationsProfileId,
        files: List.unmodifiable(files));
  }

  String _manifest(LocalOperationsSchema schema) =>
      const JsonEncoder.withIndent('  ').convert({
        'profile': localOperationsProfileId,
        'schema': schema.toJson(),
        'schemaSha256': sha256.convert(utf8.encode(schema.toText())).toString(),
        'sourceManifestSha256':
            sha256.convert(utf8.encode(snapshot.manifest)).toString(),
        'contract': localOperationsContract,
        'capabilities': {
          'ops.local.gm': {
            'profile': gmMaintenanceProfileId,
            'contract': gmMaintenanceContract
          },
          'ops.local.monitor': {
            'profile': monitorProfileId,
            'contract': monitorContract
          },
        },
        'modules': snapshot.modules.map((m) => m.id).toList(),
        'quality': generatedQualityManifest,
        'gaps': [
          'persistence',
          'remote/TLS/SSO',
          'arbitrary profile composition',
          'deployment'
        ]
      });

  String _pom() {
    final roots = snapshot.modules
        .map((m) => '<source>vendor/${m.id}/src/main/java</source>')
        .join();
    final deps = {
      for (final m in snapshot.modules)
        for (final d in m.externalDependencies)
          '<dependency><groupId>${d.group}</groupId><artifactId>${d.artifact}</artifactId><version>${d.version}</version></dependency>'
    }.join();
    return '''<project xmlns="http://maven.apache.org/POM/4.0.0"><modelVersion>4.0.0</modelVersion><groupId>group.zn.zero.prototype</groupId><artifactId>ops-local</artifactId><version>0.1.0-SNAPSHOT</version><properties><maven.compiler.release>21</maven.compiler.release><project.build.sourceEncoding>UTF-8</project.build.sourceEncoding></properties><dependencies>$deps<dependency><groupId>org.junit.jupiter</groupId><artifactId>junit-jupiter</artifactId><version>5.11.4</version><scope>test</scope></dependency></dependencies><build><plugins><plugin><groupId>org.codehaus.mojo</groupId><artifactId>build-helper-maven-plugin</artifactId><version>3.6.1</version><executions><execution><id>vendor</id><phase>generate-sources</phase><goals><goal>add-source</goal></goals><configuration><sources>$roots</sources></configuration></execution></executions></plugin><plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-compiler-plugin</artifactId><version>3.14.0</version></plugin><plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-surefire-plugin</artifactId><version>3.2.5</version></plugin></plugins></build><profiles><profile><id>quality</id>$generatedQualityBuild</profile></profiles></project>''';
  }

  void _validateSnapshot() => validateCompositionSnapshot(snapshot);

  String _readme() => '''# 本机运维组合

Java 21 / Maven。同一 JVM 启动 GM 维护开关与 JVM 监控；无需数据库或消息队列。
在本工程目录执行（PowerShell；其他系统将 classpath 分隔符 ; 改为 :）：

```powershell
mvn -B -ntp -Pquality clean verify dependency:copy-dependencies "-DincludeScope=runtime"
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.ops.LocalOperationsMain 0
```

启动前在运行环境设置 ZERO_GM_OPERATOR_TOKEN、ZERO_GM_REVIEWER_TOKEN、ZERO_MONITOR_BEARER_TOKEN，三者互异且各为32–128位 URL-safe ASCII。不要将秘密写入命令参数、工程或版本库。
参数为运行秒数0–3600，省略或0持续运行；Ctrl+C关闭，验收可传12自然退出。监听端口来自 local-operations-schema.json 的生成值，修改schema需重新生成构建。OPS_LISTEN 只表示两个监听已绑定；monitor /ready 表示采样就绪，不代表 GM 业务准入。GET /gm/maintenance 使用 operator Bearer；monitor /health、/ready、/metrics 使用 monitor Bearer。审计固定写本工程 var/gm-audit.jsonl；重启保留审计，维护/审批状态不持久化。

启动失败输出 OPS_ERROR ZERO-OPS-START-OR-RUN-FAILED 并非零退出；关闭先停止GM准入，再关闭monitor/执行域及GM，聚合清理失败，保留中断。关闭失败码 ZERO-OPS-CLOSE-FAILED；Ctrl+C由JVM hook记录失败，自然返回路径的失败非零退出。等待预算不是进程硬退出期限。

继续开发可在 src/main/java 的新包添加业务类，并在用户自己的 main 中通过 LocalOperationsMain 构造、start、try-with-resources 管理组件；无需自建线程池。维护和监控生命周期由组合根独占；跨线程业务状态由用户明确同步，不把 monitor ready 当作业务授权。受管主类不能直接手改后覆盖生成。

普通 mvn clean verify 运行编译/JUnit；quality 增加 Checkstyle/PMD/SpotBugs/JaCoCo。LINE ≥60%、BRANCH ≥50% 约束生成胶合聚合，vendored 源码保留完整报告。
''';
  static const _observabilityReadme =
      'Prometheus 只抓取 monitor 地址；凭据文件置于产物目录外。维护 ON 不改变 JVM monitor ready。\n';
}
