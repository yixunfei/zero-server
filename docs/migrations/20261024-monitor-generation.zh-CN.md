# 0.x 本机 JVM 监控生成迁移（2026-10-24）

本轮新增独立 `monitor.jvm-local-v1`，不自动把现有监控对象provider变成运行中的服务，也不把旧业务工程转换为监控工程。操作见[指南](../guides/monitor-generation.zh-CN.md)，精确边界见[契约](../../tasks/archive/20261024-monitor-generation/CONTRACT.md)，验证见[VERIFY](../../tasks/archive/20261024-monitor-generation/VERIFY.md)。

## Java 公共入口

- `JvmMetricSampler` 同步读取固定JVM探针；`MonitorSnapshot` 防御复制不可变有序帧，失败探针不得携带对应数据。
- `MonitorService` 显式start/snapshot/ready/address/close，注入scheduler/http executor并借用；关闭永久not-ready且拒绝迟到发布。
- `MonitoringExecutors` 是组合根的专用lazy受管资源，HTTP2线程/队列16、sampler1、累计3秒await；超时/中断明确失败。bootstrap仍只沿runtime/core依赖，不反向依赖monitor。
- `MonitorErrorCode` 新增配置、启动、调度、导出和关闭稳定码。生成入口只输出固定码，不回显凭据、路径、异常栈。

没有修改 `SystemMetricCollector` 为固定JVM sampler，`InMemoryMetricRegistry` 仍是历史窗口；独立profile不从历史窗口推导counter。旧 `MonitorRuntimeComponent.module()` 仍为对象供应，多profile/GameRuntime自动装配延后。

## Prometheus exporter 与旧 HTTP 用户

`PrometheusExporter.export(registry)` 将每个family的HELP/TYPE和该family样本连续排列，仍输出显式毫秒timestamp，仍选每序列最新样本。依赖旧文本排列的脚本需按family读取，不能依赖所有TYPE行集中在开头。

新增 `exportCurrent(definitions,samples)` 无显式timestamp，定义/输入样本最多64、UTF-8输出最多64KiB；固定JVM帧使用该入口。旧collector的类计数标签不迁移为新profile标签：新 `zero_jvm_loaded_class_count` 无area标签，请使用独立job `zero-monitor-jvm-local` 的查询，避免合并两种schema。

HTTP旧registry构造入口保留其绑定/凭据用途，但统一收紧为精确GET路径，拒绝query、编码/额外路径、其他方法和重复Authorization；原来依赖这些宽松请求的调用方必须改成规范请求。新snapshot入口强制127.0.0.1及32–128字符URL安全token，三个端点均认证。没有新增匿名health例外。

默认promtool3.15.1 lint对两个固定_count gauge报命名建议，exit3；保留既定契约名。`--extended --lint=none`解析/基数、规则测试及真实Prometheus抓取通过，不宣称默认lint零告警。

## 蓝图与生成规则

蓝图版本继续1.2.0，新增唯一confirmed需求 `monitor.jvm-local`、stateless `role.monitor-local` 和observability component `monitor.jvm-local`。attributes固定profile/contract/schema及引用，固定六验收kind；binding provider=`repository.zero-monitor.jvm-local`、module=`zero-monitor`、template=`monitor.jvm-local-v1`。

schema只接收三键，原始蓝图未知字段也拒绝；不会静默丢弃未知设计。混合业务/CSV/RPC/显式架构/选项/策略在写文件前失败，无自动双格式转换或兼容层。重新应用遇到同ID但形状冲突时拒绝覆盖。token仅在运行环境，不能放入蓝图/schema/report。

源码供应为core/monitor/runtime/runtime-bootstrap，无starter/log/net/RPC；独立POM供应生产源码和固定JUnit依赖。生成物含schema、Java入口/真实HTTP测试、四条规则/七情景fixture、六面板及来源/ownership报告。SafeProjectWriter保留手改冲突拒绝。

## 验证与边界

Java受影响四模块quality verify共156 tests通过，Checkstyle/PMD/SpotBugs/JaCoCo通过；Dart/domain、shared admission、renderer、Flutter编辑及工作台生成均有本轮日志。两套不同schema工程在独立空Maven缓存首次在线构建，预热clean插件后离线clean verify通过。

独立Java/Prometheus真实进程验证认证/路由、并发、周期变化、连接与线程观察、启动失败、自然退出/重启/端口复用、来源和token扫描；规则parser和firing/recovery通过。Grafana仅JSON/datasource和真实PromQL查询验证，未实例导入；无部署、通知、长稳/SLO或远程安全承诺。
