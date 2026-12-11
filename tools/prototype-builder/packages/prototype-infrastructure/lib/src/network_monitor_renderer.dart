import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'foundation_files.dart';
import 'generated_project_quality.dart';
import 'monitor_java.dart';
import 'network_handler_files.dart';
import 'network_monitor_java.dart';
import 'network_monitor_test_java.dart';
import 'network_project_pom.dart';
import 'repository_source_snapshot.dart';
import 'runtime_design_files.dart';
import 'snapshot_validation.dart';

/// 只装配明确所选的业务传输和监控；不引入诊断/KCP或其他运行能力。
class NetworkMonitorProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  const NetworkMonitorProjectRenderer(this.snapshot);
  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final resolved = NetworkMonitorPlan.resolve(blueprint);
    if (resolved.blockers.isNotEmpty) {
      throw ProjectGenerationException(resolved.blockers.first);
    }
    final refs = blueprint.requirements.nodes.map((n) => n.id).toList();
    GeneratedProjectFile file(String path, String contents,
            [String source = networkMonitorProfileId]) =>
        GeneratedProjectFile(
            path: path,
            contents: contents,
            sourceRef: source,
            requirementRefs: refs);
    final files = [
      file(
          'pom.xml',
          withGeneratedQualityProfile(networkProjectPom(snapshot,
              hasHandler: true, artifactId: 'network-handler-monitor'))),
      file('README.md', '$networkMonitorReadme\n$runtimeDesignReadme'),
      ...networkHandlerFiles(resolved.transports, (p, c) => file(p, c),
          diagnosticSelfTest: false),
      file('src/main/java/group/zn/zero/prototype/NetworkMonitorMain.java',
          networkMonitorJava(resolved.monitor!)),
      file(
          'src/test/java/group/zn/zero/prototype/NetworkMonitorContractTest.java',
          networkMonitorTestJava),
      file(
          'src/test/java/group/zn/zero/prototype/monitor/MonitorContractTest.java',
          monitorContractTest),
      file('monitor-schema.json', resolved.monitor!.toText()),
      ...monitorCapabilityFiles(resolved.monitor!, file),
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
      file(
          'reports/network-monitor-implementation.json',
          const JsonEncoder.withIndent('  ').convert({
            'profile': networkMonitorProfileId,
            'transports': resolved.transports,
            'contract': networkMonitorContract,
            'monitorSchema': resolved.monitor!.toJson(),
            'modules': snapshot.modules.map((m) => m.id).toList(),
            'quality': generatedQualityManifest,
          })),
      ...runtimeDesignFiles(blueprint, plan, catalog, requirementRefs: refs),
      for (final source in snapshot.files)
        file(source.path, source.contents, source.sourceRef),
    ];
    appendGeneratedQualityFiles(files, (p, c) => file(p, c));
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
                'conflictPolicy': 'fail',
              }
          ],
        })));
    return GeneratedProject(
        projectId: blueprint.project.id,
        profileId: networkMonitorProfileId,
        files: List.unmodifiable(files));
  }
}

const networkMonitorReadme = r'''# TCP/WebSocket业务接入与JVM监控

Java21/Maven独立工程；先运行 `mvn -Pquality clean verify dependency:copy-dependencies`。
设置外部 ZERO_MONITOR_BEARER_TOKEN（32–128位URL-safe ASCII，勿写入工程或命令），运行：
`java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkMonitorMain 0`。
POSIX classpath使用冒号。BUSINESS_READY和MONITOR_LISTEN给出实际回环端口，未选传输为-1。
回车/EOF或Ctrl+C退出。三个监控端点 /metrics、/health、/ready 均要求 Authorization: Bearer 凭据。
ready只表示JVM样本新鲜，不表示业务就绪；观测资产不自动部署，无远程TLS或生产容量承诺。

业务协议910001/version1/flags0/无扩展，payload为大端8字节关联号+严格UTF8文本；响应保持关联号。
TCP四字节长度前缀，WS binary frame路径/business；完整帧8192字节，输入/输出文本各4096字节。
仅启动生成时选择的TCP/WS，不含UDP/KCP、诊断服务、业务认证、重连、数据库/RPC/GM。
共享1个Netty IO owner（1接入/2工作线程）、1个受管业务域和64个异步在途预算；超载关闭连接。
TCP顺序队列16帧/8192字节；尚无全局连接配额或空闲期限，适用于本机无状态接入样例。

组合根先完整校验输入，再启监控和业务监听，任一失败反向回滚；关闭先停止业务准入并最多排空3秒，
再关闭监听/IO/业务域、监控/监控执行器，汇总失败并保留中断。各资源另有关闭期限，3秒不是进程硬退出期限。
超时或关闭可能出现业务已执行但响应未送达，不自动重试。监控使用1采样线程、2 HTTP线程/16排队/32连接及64KiB响应预算。
监控HTTP预算通过JDK进程级属性配置，组合根应在其他JDK HTTP server创建前使用。

继续开发：在自己的包实现线程安全 GreetingService，使用
`new NetworkMonitorMain(HandlerServer.SELECTED, new MyGreetingService(), 0, token)`，不自行创建线程池。
用户拥有业务资源；组合根只借用service。用户新文件再生成保留，修改受管文件会拒绝。
生成独立网络/独立监控/本组合规范蓝图到同一目录可切换，删除已关闭能力的受管文件；旧混合蓝图仍拒绝。
quality沿用Checkstyle/PMD/SpotBugs及生成胶合LINE≥60%、BRANCH≥50%。
''';
