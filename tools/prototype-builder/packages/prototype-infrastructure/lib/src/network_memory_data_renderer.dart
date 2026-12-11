import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'generated_project_quality.dart';
import 'network_handler_files.dart';
import 'network_memory_data_java.dart';
import 'network_memory_data_test_java.dart';
import 'network_project_pom.dart';
import 'repository_source_snapshot.dart';
import 'runtime_design_files.dart';
import 'snapshot_validation.dart';

/// 只装配明确所选的业务传输和内存文档；不引入诊断/KCP或其他运行能力。
class NetworkMemoryDataProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  const NetworkMemoryDataProjectRenderer(this.snapshot);
  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final resolved = NetworkMemoryDataPlan.resolve(blueprint);
    if (resolved.blockers.isNotEmpty) {
      throw ProjectGenerationException(resolved.blockers.first);
    }
    final refs = blueprint.requirements.nodes.map((n) => n.id).toList();
    GeneratedProjectFile file(String path, String contents,
            [String source = networkMemoryDataProfileId]) =>
        GeneratedProjectFile(
            path: path,
            contents: contents,
            sourceRef: source,
            requirementRefs: refs);
    final files = [
      file(
          'pom.xml',
          withGeneratedQualityProfile(networkProjectPom(snapshot,
              hasHandler: true, artifactId: 'network-handler-memory-data'))),
      file('README.md', '$networkMemoryDataReadme\n$runtimeDesignReadme'),
      ...networkHandlerFiles(resolved.transports, (p, c) => file(p, c),
          diagnosticSelfTest: false),
      file('src/main/java/group/zn/zero/prototype/NetworkMemoryDataMain.java',
          networkMemoryDataMainJava),
      file(
          'src/test/java/group/zn/zero/prototype/NetworkMemoryDataContractTest.java',
          networkMemoryDataTestJava),
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
      file(
          'reports/network-memory-data-implementation.json',
          const JsonEncoder.withIndent('  ').convert({
            'profile': networkMemoryDataProfileId,
            'transports': resolved.transports,
            'contract': networkMemoryDataContract,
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
        profileId: networkMemoryDataProfileId,
        files: List.unmodifiable(files));
  }
}

const networkMemoryDataReadme = r'''# TCP/WebSocket业务与有界内存JSON文档

Java21/Maven独立工程。构建 `mvn -Pquality clean verify dependency:copy-dependencies`，运行
`java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkMemoryDataMain`。
POSIX classpath用冒号。BUSINESS_READY输出实际端口，未选为-1；回车/EOF或Ctrl+C关闭。

默认业务在既有910001/version1/flags0/无扩展帧的文本字段执行JsonDocumentApi请求：
`{"operation":"create","domain":"documents","id":"one","expectedVersion":"0","operationId":"create-one","document":{"message":"你好"}}`
随后发送 `{"operation":"read","domain":"documents","id":"one"}`。
update/delete需expectedVersion与新operationId；delete不带document，read无写参数。
响应为ok/result或ok/errorCode，版本为十进制字符串。TCP四字节长度，WS binary路径/business；
载荷为大端8字节关联号+严格UTF8；完整帧8192、输入输出文本各4096字节。复用GreetingService文本接口，名称不改变请求语义。

单域documents只创建一次，跨连接/TCP/WS共享；每个应用实例隔离，重启全部丢失。
1000条记录包含墓碑，每信封2048字节，JSON元数据同样占预算；默认成功响应小于4096字节。
删除写墓碑且不复用id、不回收容量；单文档CAS，不保证跨文档事务。
只回放最后一次相同operationId与相同意图；相同ID不同意图冲突，历史写不保证回放。
存储容量/字节超限遵守现有WRITE_UNKNOWN错误，查询原文档确认；不得自动重试或解读为未执行。

继续开发：自己的包和入口使用
`new NetworkMemoryDataMain(HandlerServer.SELECTED, api -> new MyGreetingService(api))`。
工厂在启动线程调用一次，先于监听；借用线程安全JsonDocumentApi，业务运行在受管IO域。
用户不创建线程池或重复创建store；工厂失败不监听，绑定失败回滚。
框架拥有内存状态及网络/执行资源；内存store无外部关闭动作，GC回收，关闭后不得使用借用API。
用户业务资源由用户关闭；外部数据库需要独立装配和验收，本组合不提供持久性。

共享1接入/2IO线程、1业务域与64在途预算；TCP顺序队列16帧/8192字节，超载关闭连接。
无全局连接配额/空闲期限；超时可能已执行。关闭幂等，封准入、最多排空3秒，再释放监听/IO/业务域；
其他资源有独立期限，3秒不是进程硬退出期限。仅可信本机示例，无业务认证/TLS或外部provider。
不取得监控/GM/CSV/RPC资源。productionReady=false，不承诺容量或生产SLO。

新增用户文件再生成保留；受管文件被修改时拒绝。可显式切换独立网络/本组合并移除旧受管文件。
quality保持Checkstyle/PMD/SpotBugs及生成胶合LINE≥60%、BRANCH≥50%。
''';
