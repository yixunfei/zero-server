import 'rpc_runtime_configuration_files.dart';
import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'generated_project_quality.dart';
import 'network_rpc_query_files.dart';
import 'rpc_query_templates.dart';
import 'generated_diagnostic_logging.dart';
import 'network_project_pom.dart';
import 'repository_source_snapshot.dart';
import 'runtime_design_files.dart';
import 'snapshot_validation.dart';

/// 只装配明确所选的业务传输和认证RPC查询；不引入诊断/KCP或其他运行能力。
class NetworkRpcQueryProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  const NetworkRpcQueryProjectRenderer(this.snapshot);
  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final resolved = NetworkRpcQueryPlan.resolve(blueprint);
    if (resolved.blockers.isNotEmpty) {
      throw ProjectGenerationException(resolved.blockers.first);
    }
    final refs = blueprint.requirements.nodes.map((n) => n.id).toList();
    GeneratedProjectFile file(String path, String contents,
            [String source = networkRpcQueryProfileId]) =>
        GeneratedProjectFile(
            path: path,
            contents: contents,
            sourceRef: source,
            requirementRefs: refs);
    final files = [
      file(
          'pom.xml',
          withGeneratedQualityProfile(withDiagnosticLogging(networkProjectPom(
              snapshot,
              hasHandler: true,
              artifactId: 'network-handler-rpc-query')))),
      file('README.md', '$networkRpcQueryReadme\n$runtimeDesignReadme'),
      ...networkRpcQueryFiles(resolved.transports, (p, c) => file(p, c)),
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
      file(
          'reports/network-rpc-query-implementation.json',
          const JsonEncoder.withIndent('  ').convert({
            'profile': networkRpcQueryProfileId,
            'transports': resolved.transports,
            'contractBudgetSemantics': 'defaults-and-protocol-invariants',
            'effectiveRpcConfiguration':
                'reports/rpc-runtime-configuration.json',
            'contract': networkRpcQueryContract,
            'modules': snapshot.modules.map((m) => m.id).toList(),
            'quality': generatedQualityManifest,
            'runtimeDependencies': diagnosticLoggingDependencies,
            'configurationEnvironment': 'ZERO_RPC_CONFIG_FILE',
            'securityMaterials': 'external-files-only',
          })),
      ...runtimeDesignFiles(blueprint, plan, catalog, requirementRefs: refs),
      for (final source in snapshot.files)
        file(source.path, source.contents, source.sourceRef),
    ];
    appendRpcRuntimeConfigurationFiles(
        files,
        blueprint,
        networkRpcQueryOwner.id,
        (path, contents) => file(path, contents, 'runtime.rpc.configuration'));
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
        profileId: networkRpcQueryProfileId,
        files: List.unmodifiable(files));
  }
}

const networkRpcQueryReadme = r'''# TCP/WebSocket接入认证Kafka只读RPC

Java21/Maven精确network.handler-rpc-query-v1。运行 `mvn -B -ntp -Pquality clean verify dependency:copy-dependencies`。
本地协议/异步预算测试不依赖broker；外部组合测试需ZERO_RPC_CONFIG_FILE（caller绝对路径）与ZERO_RPC_PROVIDER_CONFIG_FILE（provider绝对路径），缺失会明确跳过，不以跳过代替完整验收。
分别设置各自ZERO_RPC_CONFIG_FILE，然后运行：
`java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkRpcQueryMain provider`
`java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkRpcQueryMain caller`
POSIX classpath用冒号。provider仅创建QueryRuntime，不取得业务网络，QUERY_REGISTERED仅本地注册；caller启动RPC后开放所选回环传输，BUSINESS_READY给实际端口，未选为-1；回车/EOF或Ctrl+C关闭。

TCP四字节长度前缀；WS binary路径/business；既有910001/version1/flags0/无扩展，payload大端int64关联号+严格UTF8。请求文本直接作为EchoRequest，最多4096UTF8字节；响应文本前3字节为`OK\n`，余下全部为结果（可含换行）；失败为`ERROR\nZERO-RPC-*`。客户端按首个换行分隔状态，不根据正文推断成功。
成功正文最多4093UTF8字节，以容纳状态前缀；远端合法4094–4096字节结果返回ZERO-RPC-CODEC-FAILED，不截断、不自动重试。完整帧8192字节，返回关联号保持。仅输出已知RPC错误码，不透出远端message/stack/trace/认证材料；协议头/UTF8等无效输入仍关闭连接。

网络业务接口直接复用QueryService的CompletionStage<RpcResult<EchoResponse>>。NetworkQueryHandler异步映射结果，没有同步get/join，也不创建线程。可新建用户包和main：
`new NetworkRpcQueryMain(callerSettings, QueryHandlerServer.SELECTED, borrowed -> request -> borrowed.echo(request).thenApply(result -> result))`
工厂启动线程调用一次，借用只读接口，无RPC关闭权限；实现须线程安全/只读/允许重复/快速返回非空阶段，响应变换仍遵守预算。不要在完成回调同步关闭组合。用户自有资源自行管理，组合关闭后不得再使用借用接口。provider用户服务用`new QueryRuntime(providerSettings, new MyQueryService())`或自有入口调用QueryMain.main(args, service)。默认EchoQueryService仅回显。

网络未认证/TLS，所有请求借用同一部署caller身份，不是玩家主体透传/租户隔离；只在可信本机运行，不开放到公网。caller仅接受caller设置，provider设置不能误用启动网络。完整配置/端口/工厂先校验，再启动唯一RPC、调用工厂并监听；RPC/工厂/绑定失败反向释放。provider不创建第二套网络或caller。
RPC保持SASL_SSL、CA/hostname校验、PLAIN账户、topic ACL、HMAC身份与方法权限，静态namespace；外部配置和资源预算见下方原RPC组件参考。所有密码/CA/HMAC/主体期限在外部文件，不生成凭据。QueryRuntime初始注册/启动不证明真实链路健康，应以真实请求验收。

网络共享1接入/2IO线程、唯一受管业务域与64异步在途，RPC最多64pending；异步等待保持预算，观察future取消或断开不会提前释放真实工作额度。TCP顺序队列16帧/8192字节，超载关闭，无全局连接配额/空闲期限。RPC期限3秒、Kafka至少一次且provider保持分区内有序执行；慢阶段可能阻塞同分区后续查询，不承诺跨连接独立进展或全局顺序。超时/取消/关闭不证明远端未执行，provider可能继续只读工作，无自动重试/本地回退。
关闭先永久停止网络准入并最多排空3秒，关监听/IO/业务域，再释放RPC；失败聚合且保留中断，RPC及线程另有期限。排空失败仍关闭RPC使本地pending结束，不承诺硬取消远端。provider保持原5秒排空语义。启动失败不撤销已执行的远端工作。

新增用户文件再生成保留，受管修改拒绝，显式切换按ownership移除旧文件。旧网络接口和生成模板保持；Kafka RPC来源因期限修复变化，旧已绑定蓝图须显式审查后重建，不能自动更新快照。SLF4J API/simple1.7.36单binding、默认WARN/stderr，勿启DEBUG/TRACE泄漏配置。无PG/CSV/监控/GM/发现/owner，productionReady=false，无容量/长稳/SLO承诺。quality保留Checkstyle/PMD/SpotBugs与胶合LINE≥60%/BRANCH≥50%。

以下为随工程交付的底层RPC组件参考；其中RpcQueryMain仍是独立单次RPC入口，本组合启动使用上方NetworkRpcQueryMain：
''' +
    rpcQueryReadme;
