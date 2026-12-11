# 本机 JVM 监控工程生成

`monitor.jvm-local-v1` 从已确认的独立需求生成 Java 21/Maven 工程，监控当前进程 JVM。Flutter 和 Dart CLI 共用 schema 与严格准入；其他 profile、目录选择和额外架构对象混入时阻断。完整契约见[确认契约](../../tasks/archive/20261024-monitor-generation/CONTRACT.md)，本轮证据见[验收记录](../../tasks/archive/20261024-monitor-generation/VERIFY.md)。

## 创建工程

Flutter 工作台在“项目与需求”展开“本机 JVM 监控”，编辑 JSON 草稿并应用；应用后可以保存/导出蓝图，重新导入继续生成。在“组合审查”选择 zeroServer 源码目录和一个独立输出目录。不要在已有业务原型上叠加该独立 profile。

CLI 从 `tools/prototype-builder/packages/prototype-infrastructure` 运行：

```powershell
dart run tool/generate_monitor.dart <zeroServer源码目录> <输出目录> <schema.json>
```

最小 schema 为 `{}`，也可以显式填写：

```json
{"sampleIntervalMillis":2500,"heapWarningRatio":0.9,"alertHoldSeconds":5}
```

| 键 | 默认 | 范围 |
| --- | --- | --- |
| sampleIntervalMillis | 1000 | 整数1000–10000毫秒 |
| heapWarningRatio | 0.8 | 有限数0.5–0.95 |
| alertHoldSeconds | 30 | 整数5–300秒 |

schema 最多16KiB；未知键、错误类型及越界输入拒绝。token 不属于 schema；生成器不读取运行凭据。规范化 schema 及其 SHA-256 进入报告。

## 构建与启动

在输出目录执行 `mvn test package`。生产源码以 vendor 快照提供，POM 不依赖父 checkout 或仓库 SNAPSHOT；首次需要联网下载固定 Maven 依赖与插件。执行过在线 `mvn clean verify` 后可用同一缓存 `mvn -o clean verify` 重建。

通过自己的安全渠道设置运行环境变量 `ZERO_MONITOR_BEARER_TOKEN`，值为32–128个 ASCII 字母、数字、下划线或减号，不放进输出目录、命令参数或版本库。然后运行：

```powershell
java -cp target/classes group.zn.zero.prototype.monitor.MonitorMain 0
```

输出 `MONITOR_LISTEN 127.0.0.1:实际端口`。第一个参数端口0–65535，0由系统分配；第二个可选参数为运行秒数1–3600，省略或0持续运行，Ctrl+C关闭。输入或启动失败非零退出，只输出固定错误码。

GET `/metrics`、`/health`、`/ready` 全部需要 `Authorization: Bearer <运行凭据>`。错误或重复认证401、非GET405、query400、其他/编码路径404，响应no-store。health 仅说明HTTP存活；ready200说明当前JVM必需探针和帧新鲜，不能证明游戏或外部依赖可接流量。

## 指标与生命周期

固定11定义、最多17序列：heap/non_heap used/max、live/daemon线程、已加载类、GC次数/秒累计、进程CPU、四探针状态、ready、采样age与失败周期数。无自由标签或显式timestamp。未知max/不支持CPU等样本省略，不用0代替；GC所有bean聚合，集合变化可能导致counter reset。

固定延迟采样，完整不可变帧原子发布，HTTP只读内存。内存/线程必需；GC/CPU不支持允许ready，实际异常使当前ready=false、异常组不沿用旧值，下周期恢复。距最近完整尝试超过3倍interval时移除JVM数据，保留服务状态、age和失败计数。

受管资源为1采样线程、最多2HTTP线程、队列16、连接32；JDK dispatcher/timer与JVM线程另计。入口固定JDK21 HTTP全局实现参数：header数32、request/response/idle为5秒、检查周期1秒，不能解释成精确硬期限或请求总字节上限。

关闭先永久not-ready、取消后续任务、停止HTTP，再对全部自有池shutdown，以累计3秒预算await。超时请求中断并报告；不保证强杀不可中断native调用，迟到结果不能重新发布。service不关闭注入池，组合根负责自有资源，旧runtime provider不会自动启用。

## Prometheus 与 Grafana

输出 `observability/prometheus.yml.example`、`rules.yml`、`rules-test.yml`、`dashboard.json` 和说明。将示例配置复制到产物外私有目录，替换target为实际端口，将credentials_file指向产物外受限token文件，修正rule_files。生成器不创建真实token文件。

```text
promtool check config <私有配置文件>
promtool check rules rules.yml
promtool test rules rules-test.yml
```

抓取/评估5秒、抓取timeout2秒。TargetDown、NotReady、SampleStale持续10秒；HeapHigh采用schema比率/持续时间，max缺失或0不触发。前三规则可能并发触发，通知、抑制、恢复消息和Alertmanager未配置。不能检测Prometheus自身停机或全部target配置被删除。

对原始LF文本执行 `promtool check metrics --extended --lint=none` 可验解析和基数。Prometheus3.15.1默认lint对契约保留的两个gauge `zero_jvm_thread_count`、`zero_jvm_loaded_class_count` 提出_count后缀建议，默认lint退出3；这与文本解析、真实抓取通过分别记录。

Grafana导入dashboard.json时选择Prometheus datasource。六面板为heap、threads、GC rate、CPU、ready、age；不支持的值显示No data。本轮校验JSON/datasource并在真实Prometheus执行所有查询，未在Grafana实例导入。

输出的 `reports/repository-source.json` 记录源码/POM摘要，`monitor-manifest.json` 记录schema、规则与HTTP预算，`file-ownership.json` 记录需求归属；SafeProjectWriter拒绝覆盖手改文件。修改schema后重新生成；修改生成源码后应自行维护或选择新目录。

业务指标、多profile组合、远程/TLS/RBAC/轮换、全仓自动埋点、部署通知、长稳容量和SLO仍延后。本机Bearer不构成同权限进程之间的操作系统隔离。
