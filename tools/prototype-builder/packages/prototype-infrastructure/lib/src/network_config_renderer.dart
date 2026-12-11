import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'foundation_files.dart';
import 'generated_project_quality.dart';
import 'network_handler_files.dart';
import 'network_config_java.dart';
import 'network_config_test_java.dart';
import 'network_project_pom.dart';
import 'repository_source_snapshot.dart';
import 'runtime_design_files.dart';
import 'snapshot_validation.dart';

/// 只装配明确所选的业务传输和配置；不引入诊断/KCP或其他运行能力。
class NetworkConfigProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  const NetworkConfigProjectRenderer(this.snapshot);
  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final resolved = NetworkConfigPlan.resolve(blueprint);
    if (resolved.blockers.isNotEmpty) {
      throw ProjectGenerationException(resolved.blockers.first);
    }
    final refs = blueprint.requirements.nodes.map((n) => n.id).toList();
    GeneratedProjectFile file(String path, String contents,
            [String source = networkConfigProfileId]) =>
        GeneratedProjectFile(
            path: path,
            contents: contents,
            sourceRef: source,
            requirementRefs: refs);
    final files = [
      file(
          'pom.xml',
          withGeneratedQualityProfile(networkProjectPom(snapshot,
              hasHandler: true, artifactId: 'network-handler-config'))),
      file('README.md', '$networkConfigReadme\n$runtimeDesignReadme'),
      ...networkHandlerFiles(resolved.transports, (p, c) => file(p, c),
          diagnosticSelfTest: false),
      file('src/main/java/group/zn/zero/prototype/NetworkConfigMain.java',
          networkConfigMainJava),
      file(
          'src/test/java/group/zn/zero/prototype/NetworkConfigContractTest.java',
          networkConfigTestJava(resolved.config!)),
      ...configCapabilityFiles(resolved.config!, file,
          startupProcessTest: false),
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
      file(
          'reports/network-config-implementation.json',
          const JsonEncoder.withIndent('  ').convert({
            'profile': networkConfigProfileId,
            'transports': resolved.transports,
            'contract': networkConfigContract,
            'configSchema': jsonDecode(resolved.config!.toText()),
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
        profileId: networkConfigProfileId,
        files: List.unmodifiable(files));
  }
}

const networkConfigReadme = r'''# TCP/WebSocket业务与CSV启动配置

Java21/Maven独立工程。先运行 `mvn -Pquality clean verify dependency:copy-dependencies`，然后运行
`java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkConfigMain config`。
POSIX classpath使用冒号。完整加载所有CSV并校验类型/主键/引用后，创建业务实现，再开放所选回环监听。
BUSINESS_READY输出TCP/WS实际端口，未选为-1。回车/EOF或Ctrl+C关闭；配置修改后重启，不在线重载。
默认响应包含配置总行数；空表合法。schema/CSV样例及强类型Java记录均已生成。

继续开发：在自己的包增加入口，以
`new NetworkConfigMain(Path.of("config"), HandlerServer.SELECTED, config -> new MyGreetingService(config))`
创建应用，try-with-resources关闭；业务直接读取同一不可变GameConfig，不管理线程池或重复加载配置。
工厂仅在启动线程调用一次，返回线程安全的GreetingService；用户业务资源由用户拥有和关闭，框架借用。
构造完成表示监听已成功；配置/工厂失败不取得网络资源；监听绑定失败由HandlerServer回滚。
关闭幂等，先停止准入、最多排空3秒，再释放监听/IO/业务执行域；其他资源另有期限，3秒不是进程硬退出期限。
配置加载只有逐文件预算，没有整个启动IO的硬超时，加载期间目录必须保持静止。

业务协议910001/version1/flags0/无扩展，大端8字节关联号+严格UTF8；TCP四字节长度，WS binary路径/business。
完整帧8192字节，输入输出文本各4096字节。共享1接入/2IO线程、1业务域与64异步在途预算。
TCP顺序队列16帧/8192字节，超载关闭连接；无全局连接配额/空闲期限。超时可能已执行，不自动重试。
仅本机无状态样例；无UDP/KCP、业务认证/TLS、数据库/RPC/GM或监控监听/凭据。
zero-log/zero-monitor只是配置所需源码闭包，不会创建监控采样器。

新增用户文件再生成保留；修改受管文件会拒绝。向同一目录显式生成独立网络/CSV/本组合可切换并移除关闭能力的受管文件。
不隐式转换旧混合蓝图。quality保持Checkstyle/PMD/SpotBugs及生成胶合LINE≥60%、BRANCH≥50%。
''';
