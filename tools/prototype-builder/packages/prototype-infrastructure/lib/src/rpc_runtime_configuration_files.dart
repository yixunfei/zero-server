import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 各RPC组合根共用的启动快照；在文件所有权清单之前追加。
void appendRpcRuntimeConfigurationFiles(
    List<GeneratedProjectFile> files,
    BlueprintDocument blueprint,
    String serviceId,
    GeneratedProjectFile Function(String, String) file) {
  final resolved = RpcRuntimeConfiguration.resolve(blueprint, serviceId);
  if (!resolved.valid) {
    throw ProjectGenerationException(
        resolved.diagnostics.firstWhere((d) => d.blocking).explanation);
  }
  files.addAll([
    file('src/main/resources/rpc-runtime.properties', resolved.toProperties()),
    file(
        'reports/rpc-runtime-configuration.json',
        const JsonEncoder.withIndent('  ').convert({
          'schema': 'zero.prototype.rpc-runtime-configuration',
          'schemaVersion': '1.0.0',
          'serviceId': serviceId,
          'application': 'startup',
          'resource': '/rpc-runtime.properties',
          'verification': 'not-run',
          'values': resolved.toJson(),
          'retryMode':
              resolved.values['runtime.rpc.retry.enabled']!.value == true
                  ? 'explicit-bounded-idempotent-transient-retry'
                  : 'disabled',
          'effectiveFailurePolicy': resolved.applyToFailurePolicy({}),
          'traceMode':
              resolved.values['runtime.rpc.trace.enabled']!.value == true
                  ? 'bounded-memory-diagnostics-on-close'
                  : 'disabled',
          'productionReady': false,
        })),
    file('RUNTIME-CONFIGURATION.md', '''# 远程调用运行参数

这组参数应用到服务 `$serviceId` 的调用端和接收端，各进程独立持有资源。
生成入口在取得 Kafka 资源之前严格读取 `src/main/resources/rpc-runtime.properties`。
缺失、重复、未知字段和非法值会拒绝启动。外部身份材料仍由
`ZERO_RPC_CONFIG_FILE` 指定，不写入该文件、报告或源码。

| 参数 | 最终值 | 默认值 | 来源 |
| --- | --- | --- | --- |
${resolved.values.values.map((v) => '| ${v.parameter.label} | ${v.value}${v.parameter.unit == null ? '' : ' ${v.parameter.unit}'} | ${v.parameter.defaultValue} | `${v.source}` |').join('\n')}

在工具的配置与策略中修改项目默认或服务覆盖，再生成并重新构建；完整覆盖链见
`reports/rpc-runtime-configuration.json`。受管配置文件不直接手改，以免再生成冲突。
程序化自有入口可将 `QueryRuntimeOptions` 传给 `QuerySettings.load`；使用旧重载仍取默认值。
历史契约报告中的预算数字表示默认值，协议文本大小、认证和权限约束继续有效。

请求期限控制整个逻辑调用，默认不启用自动重试。显式启用后，只有已声明可安全重复的请求响应方法
才对超时或传输明确分类的暂时发送失败有限重试；不安全写、单向、过载、关闭、业务/权限/编解码失败均不自动重发。
通用“传输不可用”可能表示预算耗尽或永久错误，不视为可重试；Kafka只在原生producer发送边界识别暂时错误类别。
每次尝试期限取配置上限与总期限剩余值的较小值，退避占用逻辑在途名额；剩余期限不足时返回最后失败。
幂等声明不提供去重记录；业务写需要自己实现稳定操作键、幂等存储和结果查询，不能直接套用只读示例。
超时或取消不证明远端没有执行；RpcResult.attempts() 保留实际尝试数和未知结果次数，后续成功不清除历史未知结果。
调用快照只编码一次，身份/父上下文保持；每次尝试有独立关联号。重试owner借用受管执行器，关闭后禁止新尝试。
调用端等待请求和接收端实际业务分别受在途上限约束；取消等待不提前释放实际业务名额。
排空先停止准入，等待真实业务完成；资源关闭按每个资源的预算依次观察，
不是整个进程的墙钟期限。关闭失败后重复关闭仍报告首次失败，同时允许晚完成的追踪出口补清理；
每次报告保留原原因，不把历史失败清除为成功。未选择或借用的追踪资源不会由该入口关闭。
普通CLI和监控CLI共用 QueryAwait 按最终请求总期限等待；等待器本身不发请求，取消的是观察者。
连接与资源细节按需展开：连接建立含TLS/SASL握手，broker单次请求、发布提交等待和发布完成是不同阶段。
请求主题检查与实例回复主题创建共用启动总期限；SDK管理API也使用此预算，Admin关闭另按资源关闭预算计费。
启动与发布完成期限不能小于broker单次请求上限（固定linger为0）。发布提交可能仍在等待元数据或缓冲时，
逻辑调用总期限已经结束；不能因此认为消息没有发送。逻辑重试名额一直保留到实际提交动作返回。
Kafka客户端内部的协议重发受发布完成期限限制，保持producer幂等、acks=all、最多5个协议在途请求；
它不是业务幂等记录，也不意味着逻辑重试开关开启。严格身份/权限、16KiB消息边界和有限接收字节预算不开放为普通覆盖。
发送缓冲不是进程总内存，拉取条数与观察间隔不改变业务执行期限或分区顺序；过短间隔可能增加CPU成本。
旧14字段资源需通过工具重新生成并重新构建，不能混用新的Java源码与缺字段资源；旧蓝图未声明新字段时使用有名默认。

启用调用链诊断才创建有界内存记录和导出器，不启动额外线程或外部平台。
采样比例是本地上限；零表示只传播不记录，上游未采样时本地不会重新开启。
关闭时向标准错误输出固定的 QUERY_TRACE/QUERY_TRACE_SUMMARY 字段，包括父子上下文、
开始与结束时间和结果分类，不输出业务载荷、身份材料或异常正文。
容量耗尽记录遗漏或淘汰计数，最多一次未完成报告和一次完成报告；相同 span ID 可重复出现。
活跃记录和导出各自有界；追踪关闭的两个阶段各有关闭预算。
标准错误流属于调用环境，操作系统输出阻塞不受资源观察预算硬性截断。
这不是外部 OTLP 接入，也不是完整历史；跨进程和所选配置的实际行为仍须运行验收。
'''),
  ]);
}
