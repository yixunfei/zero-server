import 'rpc_runtime_configuration_files.dart';
import 'network_rpc_monitor_files.dart';
import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'generated_project_quality.dart';
import 'rpc_query_templates.dart';
import 'generated_diagnostic_logging.dart';
import 'network_project_pom.dart';
import 'repository_source_snapshot.dart';
import 'runtime_design_files.dart';
import 'snapshot_validation.dart';

/// 只装配明确所选的业务传输和认证RPC查询；不引入诊断/KCP或其他运行能力。
class NetworkRpcMonitorProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  const NetworkRpcMonitorProjectRenderer(this.snapshot);
  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final resolved = NetworkRpcMonitorPlan.resolve(blueprint);
    if (resolved.blockers.isNotEmpty) {
      throw ProjectGenerationException(resolved.blockers.first);
    }
    final refs = blueprint.requirements.nodes.map((n) => n.id).toList();
    GeneratedProjectFile file(String path, String contents,
            [String source = networkRpcMonitorProfileId]) =>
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
              artifactId: 'network-handler-rpc-query-monitor')))),
      file('README.md', '$networkRpcMonitorReadme\n$runtimeDesignReadme'),
      ...networkRpcMonitorFiles(
          resolved.transports, resolved.monitor!, (p, c) => file(p, c)),
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
      file(
          'reports/network-rpc-monitor-implementation.json',
          const JsonEncoder.withIndent('  ').convert({
            'profile': networkRpcMonitorProfileId,
            'transports': resolved.transports,
            'monitorSchema': resolved.monitor!.toJson(),
            'contractBudgetSemantics': 'defaults-and-protocol-invariants',
            'effectiveRpcConfiguration':
                'reports/rpc-runtime-configuration.json',
            'contract': networkRpcMonitorContract,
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
        networkRpcMonitorOwner.id,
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
        profileId: networkRpcMonitorProfileId,
        files: List.unmodifiable(files));
  }
}

const networkRpcMonitorReadme = r'''# 异步网络RPC与认证JVM监控

Java21/Maven精确network.handler-rpc-query-monitor-v1，支持TCP/WS/双传输。外部提供ZERO_RPC_CONFIG_FILE（与角色匹配的绝对properties路径）与ZERO_MONITOR_BEARER_TOKEN（32–128位URL-safe）。凭据不写工程、schema或命令。构建 `mvn -B -ntp -Pquality clean verify dependency:copy-dependencies`；完整生命周期测试须caller及provider配置，缺前置明确跳过。
在各自终端提供环境后运行：
`java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkRpcMonitorMain provider 0`
`java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkRpcMonitorMain caller 0`
POSIX用冒号。两个参数为角色和回环监控端口，0自动分配；MONITOR_LISTEN给监控端口，caller另给BUSINESS_READY，未选为-1；provider仅QUERY_REGISTERED。回车/EOF或Ctrl+C关闭。本地注册/业务监听不证明远端就绪，应以真实只读健康查询确认。

全部角色/配置/工厂/端口/token先校验，再由原RpcMonitorMain启动唯一采样器与监控HTTP；其会话工厂仅创建一个原NetworkRpcQueryMain或一个QueryRuntime。caller唯一RPC与网络，provider没有业务网络。工厂/认证/绑定失败反向回滚；旧网络RPC、原监控组合入口与输出保留。
/metrics、/health、/ready均需Authorization: Bearer。ready仅JVM样本新鲜；Kafka暂停、断开或业务超时时仍可能200，不代表broker/业务健康。observability为外部Prometheus/Grafana资产，不自动部署，使用者提供实际token/端口。

用户自有文件可用
`NetworkRpcMonitorMain.caller(settings, QueryHandlerServer.SELECTED, borrowed -> request -> borrowed.echo(request), 0, token)`
或 `NetworkRpcMonitorMain.provider(settings, new MyQueryService(), 0, token)`。
caller工厂启动线程调用一次，仅借用原QueryService；须线程安全、只读、快速返回非空异步阶段，用户自有资源不转移。不要同步等待future或从回调同步关闭组合，不新建RPC/线程池；关闭后不再使用借用接口。

网络保持910001/v1/无扩展、关联号与严格UTF8；TCP四字节长度，WS binary路径/business。输入4096字节，响应OK加换行再跟正文（4093字节），失败ERROR加换行和允许的RPC错误码；按首个换行分隔状态。超大结果CODEC_FAILED不截断，未知结果不自动重试。SASL_SSL/ACL/HMAC保护RPC链路，网络本身未鉴权，所有请求借用部署caller身份，仅可信本机使用，不是玩家/租户隔离。
共享64业务在途、64RPC pending、3秒RPC期限、1接入/2网络IO线程，TCP队列16帧/8192字节；取消观察/断开不提前释放真实业务额度。provider保持分区内有序，慢阶段可阻塞同分区后续请求；无全局连接配额/空闲期限或生产容量承诺。监控独立受管采样器和2HTTP线程/16队列，不占用业务执行域。

关闭先停网络准入/最多排空3秒、关网络/业务域并释放RPC，再关监控及其执行器；provider先原5秒RPC排空再关监控。聚合失败、幂等并保留中断，各资源另有期限，非进程硬退出期限。排空失败仍关RPC使本地pending结束，不能硬取消远端；超时/关闭不证明远端未执行。计时轮沿用plan022固定速率修复，本批不改协议、runtime或身份格式。
新增用户文件再生成保留，受管修改拒绝，显式切换按ownership移除旧文件。SLF4J API/simple1.7.36单binding、默认WARN/stderr，勿打开第三方配置dump。无PG/CSV/GM/发现/owner/在线配置/混合ready；productionReady=false，不承诺容量/长稳/SLO。quality保留Checkstyle/PMD/SpotBugs及胶合LINE≥60%/BRANCH≥50%。
底层网络RPC与RpcMonitorMain同时交付用于组件测试，组合运行使用上方NetworkRpcMonitorMain，不拼接多个main。

原RPC安全配置和组件说明如下：
''' +
    rpcQueryReadme;
