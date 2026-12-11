import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'gm_java.dart';
import 'gm_capability_java.dart';
import 'gm_application_java.dart';
import 'gm_main_java.dart';
import 'gm_test_java.dart';
import 'repository_source_snapshot.dart';
import 'runtime_design_files.dart';

/// GM 固定 profile 的来源闭包、运行资产与文件所有权。
class GmMaintenanceProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  const GmMaintenanceProjectRenderer(this.snapshot);
  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    final gm = GmMaintenancePlan.resolve(blueprint);
    if (gm.blockers.isNotEmpty)
      throw ProjectGenerationException(gm.blockers.first);
    GeneratedProjectFile file(String path, String content,
            [String source = gmMaintenanceProfileId]) =>
        GeneratedProjectFile(
            path: path,
            contents: content,
            sourceRef: source,
            requirementRefs: const [gmMaintenanceRequirementId]);
    const base = 'src/main/java/group/zn/zero/prototype/gm';
    final files = [
      file('pom.xml', _pom()),
      file('README.md', '$gmReadme\n$runtimeDesignReadme'),
      file('gm-schema.json', gm.schema!.toText()),
      file('$base/MaintenanceState.java', gmMaintenanceStateJava),
      file('$base/GmCapability.java', gmCapabilityJava),
      file('$base/MaintenanceApprovals.java', gmMaintenanceApprovalJava),
      file('$base/LocalGmIdentity.java', gmMaintenanceIdentityJava),
      file('$base/GmAuditFileStore.java', gmMaintenanceAuditJava),
      file('$base/GmApplication.java', gmApplicationJava),
      file('$base/MaintenanceCommand.java', gmCommandsJava),
      file('$base/TimedGmAuditStore.java', gmTimedAuditJava),
      file('$base/GmMain.java', gmMainJava(gm.schema!)),
      file('$base/GmComponent.java', gmComponentJava),
      file('src/test/java/group/zn/zero/prototype/gm/GmContractTest.java',
          gmContractTestJava()),
      // Independent GM retains its own main; ops injects GmComponent instead.

      ...runtimeDesignFiles(blueprint, plan, catalog,
          requirementRefs: const [gmMaintenanceRequirementId]),
      file(
          'reports/gm-manifest.json',
          _json({
            'profile': gmMaintenanceProfileId,
            'schema': gm.schema!.toJson(),
            'contract': gmMaintenanceContract,
            'modules': snapshot.modules.map((m) => m.id).toList(),
            'deferred': [
              'remote/TLS/SSO',
              'persistence',
              'players/assets',
              'Kafka',
              'deployment',
              'profile composition'
            ]
          })),
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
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
        profileId: gmMaintenanceProfileId,
        files: List.unmodifiable(files));
  }

  String _pom() {
    final roots = snapshot.modules
        .map((m) => '<source>vendor/${m.id}/src/main/java</source>')
        .join();
    final dependencies = <String>{
      for (final m in snapshot.modules)
        for (final d in m.externalDependencies)
          '<dependency><groupId>${d.group}</groupId><artifactId>${d.artifact}</artifactId><version>${d.version}</version></dependency>'
    }.join();
    return '''<project xmlns="http://maven.apache.org/POM/4.0.0">
  <modelVersion>4.0.0</modelVersion><groupId>group.zn.zero.prototype</groupId><artifactId>gm-maintenance-local</artifactId><version>0.1.0-SNAPSHOT</version>
  <properties><maven.compiler.release>21</maven.compiler.release><project.build.sourceEncoding>UTF-8</project.build.sourceEncoding></properties>
  <dependencies>$dependencies<dependency><groupId>org.junit.jupiter</groupId><artifactId>junit-jupiter</artifactId><version>5.11.4</version><scope>test</scope></dependency></dependencies>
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

String _json(Object value) => const JsonEncoder.withIndent('  ').convert(value);
const gmReadme = '''# 本机维护开关

Java 21 / Maven 独立工程。执行 mvn test package dependency:copy-dependencies，然后在本工程目录启动：
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.gm.GmMain 0
Unix 将 classpath 分隔符改成冒号。可选第二参数为1–3600运行秒数，省略或0持续运行。

运行环境必须提供两个不同的 ZERO_GM_OPERATOR_TOKEN / ZERO_GM_REVIEWER_TOKEN，均为32–128个ASCII字母、数字、下划线或减号。不写入蓝图、命令参数、产物或日志。启动输出 GM_LISTEN 127.0.0.1:端口。

所有端点需要 Authorization: Bearer 运行凭据。GET /gm/maintenance 查看 mode/revision；GET /probe/traffic 在OFF返回200 TRAFFIC_ACCEPTED，在ON返回503 MAINTENANCE_ACTIVE。GET /gm/audit?offset=0&limit=20 查询按time/eventId排序的脱敏记录，limit 1–50。无query时默认20条。

POST /gm/operation 使用 Content-Type: application/json，必填字符串 traceId、correlationId、idempotencyKey、command、target及布尔dryRun。target固定server。禁止未知/重复字段、身份声明和隐式布尔转换。

1. reviewer请求 command=/maintenance approve ON reason 0 change-1，使用独立idempotencyKey=approval-1、dryRun=false；取得result.data.approvalToken和secondReviewer。reason可用双引号包含空格，仅接受1–120个ASCII字母数字、空格及 .,_-，不可全空白。
2. operator请求 command=/maintenance set ON reason 0，idempotencyKey=change-1，携带上一步approvalToken和secondReviewer，先dryRun=true再false。预演无维护变更、不核销、不完成幂等。
3. GET probe观察拒绝。关闭维护时重新审批OFF、当前revision及新的幂等键，再执行；probe恢复接受。

审批引用绑定主体local-operator、reviewer、server、解析命令、完整参数、revision和幂等键，10分钟有效，4096条上限，成功CAS时一次核销。验证不消费，可在有效期内重放同请求。幂等终态10分钟，4096容量；过期/重启不保证重放，客户端禁止对UNKNOWN盲重试。审批结果有副作用（签发引用），其dry-run不签发。

重启维护回OFF/revision0，旧审批和幂等失效。审计var/gm-audit.jsonl恢复只读查询索引，不恢复业务。最多10000条/10MiB/每行16KiB，损坏或尾部部分行启动失败；满容量不轮转，需停服并明确保管旧审计后才能另开工程。该文件不是防操作系统管理员篡改的存储。前置审计失败阻断业务，后置失败保留COMMITTED和auditFailed；IO超时后隔离写入。

资源：32连接、每连接16排队且总排队body不超过64KiB、请求body64KiB、HTTP输入/响应5秒、全局32在途任务、1boss+1worker；业务及文件IO使用统一受管虚拟线程。审计等待3秒，超时不能保证强杀文件系统调用。关闭先永久拒绝业务，再关闭HTTP（框架5秒预算）和受管域（累计3秒）；不宣称跨层总耗时严格3秒。

仅本机原型，无TLS/SSO、跨进程幂等/持久业务、玩家资产、Kafka、部署或其他profile组合。来源与文件所有权见reports，构建不依赖来源checkout或本地zero工件。
''';
