import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'repository_source_snapshot.dart';
import 'gm_sources.dart';
import 'foundation_sources.dart';
import 'gm_java.dart';
import 'gm_capability_java.dart';
import 'gm_application_java.dart';
import 'gm_main_java.dart';
import 'foundation_files.dart';
import 'config_csv_templates.dart';
import 'config_live_java.dart';
import 'config_live_gm_java.dart';
import 'config_live_test_java.dart';
import 'config_operations_test_java.dart';
import 'config_audit_test_java.dart';
import 'gm_test_java.dart';
import 'operations_java.dart';
import 'snapshot_validation.dart';
import 'generated_project_quality.dart';
import 'runtime_design_files.dart';

/// 明确去重的固定闭包；不引入 Kafka 或数据库。
const configOperationsModules = [
  ...gmMaintenanceRepositoryModules,
  foundationConfig,
];

/// 共享配置及 GM 模板，通过明确能力接缝装配；无生成文本替换。
class ConfigOperationsProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  const ConfigOperationsProjectRenderer(this.snapshot);
  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final resolved = ConfigOperationsPlan.resolve(blueprint);
    if (resolved.blockers.isNotEmpty)
      throw ProjectGenerationException(resolved.blockers.first);
    final config = resolved.config!;
    final ops = resolved.operations!;
    final hash = sha256.convert(utf8.encode(config.toText())).toString();
    final monitor = MonitorSchema.parse(jsonEncode({
      'sampleIntervalMillis': ops.sampleIntervalMillis,
      'heapWarningRatio': ops.heapWarningRatio,
      'alertHoldSeconds': ops.alertHoldSeconds
    }));
    GeneratedProjectFile file(String path, String contents,
            [String source = configOperationsProfileId]) =>
        GeneratedProjectFile(
            path: path,
            contents: contents,
            sourceRef: source,
            requirementRefs: const [configOperationsRequirementId]);
    const gm = 'src/main/java/group/zn/zero/prototype/gm';
    const cfg = 'src/main/java/group/zn/zero/prototype/config';
    final files = <GeneratedProjectFile>[
      file(
          'pom.xml',
          configCsvPom(snapshot,
              artifactId: configOperationsProfileId, includeQuality: true)),
      file('README.md', '$configOperationsReadme\n$runtimeDesignReadme'),
      ...configCapabilityFiles(config, file, live: true),
      file('local-operations-schema.json', ops.toText()),
      file(
          'src/main/java/group/zn/zero/prototype/ops/ConfigOperationsMain.java',
          localOperationsMainJava(ops, configLive: true)),
      file('$gm/MaintenanceState.java', gmMaintenanceStateJava),
      file('$gm/MaintenanceApprovals.java', gmMaintenanceApprovalJava),
      file('$gm/LocalGmIdentity.java', gmMaintenanceIdentityJava),
      file('$gm/GmAuditFileStore.java', gmMaintenanceAuditJava),
      file('$gm/GmApplication.java', gmApplicationJava),
      file('$gm/MaintenanceCommand.java', gmCommandsJava),
      file('$gm/TimedGmAuditStore.java', gmTimedAuditJava),
      file('$gm/GmComponent.java', gmComponentJava),
      file('$gm/GmCapability.java', gmCapabilityJava),
      file('$cfg/ConfigView.java', configViewJava),
      file('$cfg/ConfigLiveService.java', configLiveServiceJava),
      file('$cfg/ConfigGmCapability.java', configLiveGmJava),
      file('src/test/java/group/zn/zero/prototype/gm/GmContractTest.java',
          gmContractTestJava(componentType: 'GmComponent')),
      file(
          'src/test/java/group/zn/zero/prototype/config/ConfigLiveContractTest.java',
          configLiveTestJava),
      file(
          'src/test/java/group/zn/zero/prototype/ops/ConfigOperationsContractTest.java',
          configOperationsTestJava),
      file(
          'src/test/java/group/zn/zero/prototype/gm/ConfigAuditContractTest.java',
          configAuditTestJava),
      ...monitorCapabilityFiles(monitor, file),
      ...runtimeDesignFiles(blueprint, plan, catalog,
          requirementRefs: const [configOperationsRequirementId]),
      file('reports/config-ops-manifest.json', _manifest(hash, ops)),
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
      for (final f in snapshot.files) file(f.path, f.contents, f.sourceRef),
    ];
    appendGeneratedQualityFiles(files, file);
    if (files.map((f) => f.path).toSet().length != files.length)
      throw const ProjectGenerationException('配置运维生成文件所有权冲突。');
    files.add(file('reports/file-ownership.json', _ownership(files)));
    return GeneratedProject(
        projectId: blueprint.project.id,
        profileId: configOperationsProfileId,
        files: List.unmodifiable(files));
  }

  String _manifest(String hash, LocalOperationsSchema ops) => _json({
        'profile': configOperationsProfileId,
        'contract': configOperationsContract,
        'configSchemaSha256': hash,
        'operationsSchemaSha256':
            sha256.convert(utf8.encode(ops.toText())).toString(),
        'sourceManifestSha256':
            sha256.convert(utf8.encode(snapshot.manifest)).toString(),
        'modules': snapshot.modules.map((m) => m.id).toList(),
        'quality': generatedQualityManifest,
        'gaps': [
          'cluster',
          'online schema changes',
          'filesystem transaction',
          'persistent publication',
          'deployment'
        ]
      });
  String _ownership(List<GeneratedProjectFile> files) => _json({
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
      });
  String _json(Object value) =>
      const JsonEncoder.withIndent('  ').convert(value);
}

const configOperationsReadme = '''# 配置在线重载与本机运维

Java 21，普通运行验证使用 mvn clean verify，交付质量门禁使用 mvn -Pquality clean verify，随后使用 dependency:build-classpath 构造独立工程 classpath。quality profile 执行 Checkstyle/PMD/SpotBugs/JaCoCo，生成胶合 LINE ≥60%、BRANCH ≥50%，vendored 源码保留完整报告。入口 group.zn.zero.prototype.ops.ConfigOperationsMain，参数为 [configRoot] [runSeconds]，默认 config 与 0。凭据仅从 ZERO_GM_OPERATOR_TOKEN、ZERO_GM_REVIEWER_TOKEN、ZERO_MONITOR_BEARER_TOKEN 环境变量读取，三者必须互异且为32–128位 URL-safe ASCII。

在本工程目录执行（PowerShell；其他系统将 classpath 分隔符 ; 改为 :）：

```powershell
mvn -B -ntp -Pquality clean verify dependency:copy-dependencies "-DincludeScope=runtime"
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.ops.ConfigOperationsMain config 0
```

配置根目录必须包含schema声明的全部CSV。runSeconds为0–3600，0持续运行，Ctrl+C关闭；验收传 config 12 可自然退出。端口来自 local-operations-schema.json 的生成值。OPS_LISTEN仅表示监听已绑定；monitor /health、/ready、/metrics 均使用monitor Bearer，/ready只表示采样就绪。审计写本工程 var/gm-audit.jsonl，不含运行凭据；不要把秘密写入命令参数或工程。启动失败输出 OPS_ERROR ZERO-OPS-START-OR-RUN-FAILED 并非零退出。关闭停止GM准入、释放各自受管资源并聚合失败；自然返回失败非零退出，JVM hook的关闭失败记录 ZERO-OPS-CLOSE-FAILED。

用户在 src/main/java 的新包添加自己的业务类/入口，通过 ConfigOperationsMain 构造、start、try-with-resources 管理组件；使用 configView() 捕获一次不可变视图读取多表，不编辑vendor或自建线程池。视图可跨线程只读，业务可变状态由用户同步；发布/审计结果未知时先查询事实，不自动重试写入。

认证 GET /gm/config 查看当前集合与各表摘要；GET /gm/config/tasks 查看最多256项状态，任务ID也是候选ID。查询在审计写故障时仍可确认业务事实。所有写入使用 POST /gm/operation，复用严格 JSON 字段 command、traceId、correlationId、target、idempotencyKey、dryRun、approvalToken、secondReviewer（以 GM REST 契约为准）。target 固定 server。

operator: config prepare；返回 taskId 后轮询任务。READY 后 reviewer: config approve <taskId> <contentDigest> <baselineRevision> <publicationKey>；operator: config publish <taskId> <contentDigest> <baselineRevision>，携带审核得到的 approvalToken、secondReviewer，idempotencyKey 必须等于 publicationKey。发布前通过 maintenance approve / maintenance set 将维护设为 ON；配置与维护审批不能互换。config discard <taskId> 丢弃候选。dry-run 不创建任务、签发审批或发布。

一次业务操作只捕获一次 ConfigView，再从 view.config() 读取多张表。完整候选只发布一次，不在审核后重新读取文件。准备期间保持目录静止；这不提供磁盘多文件事务。失败保持旧集合，NO_CHANGE 不生成候选或递增revision。一个在途任务、一个候选；候选10分钟过期，历史满256条拒绝新任务，重启清空。

重启重新加载磁盘并从revision=1开始；不恢复内存发布指针、候选、审批或幂等记录。回退应恢复旧CSV，再准备/审批/发布。提交后审计失败不会回滚，必须先查询状态再决定后续操作。关闭等待预算总和14秒不是进程硬退出期限。Monitor ready仅表示JVM采样状态。
''';
