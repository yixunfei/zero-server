# 0.x：可替换服务查询与独立工程装配

2026-10-31，未发布。继续 `rpc.kafka-query-v1`，不更改 Kafka envelope、topic、权限、3 秒期限、静态路由、64 pending/handler 或至少一次投递契约；不新增模块或外部依赖。

## 使用与行为变化

- `new QueryRuntime(providerSettings, service)` 注入 `QueryService`；caller 可继续用单参数构造。两参数构造要求 provider 提供实现、caller 传 null，不匹配在取得资源前拒绝。原单参数 provider 仍为只读回显。
- `QueryMain.main(args, service)` 供用户自有 CLI 入口注入实现。生成 `RpcQueryMain` 使用独立 `EchoQueryService` 样本。实现只接 DTO/结果，不管理 Kafka、关联 ID、身份或线程。
- 实现须线程安全、只读、允许重复执行、快速返回非空异步阶段；不得自行创建线程或在 handler/完成回调同步关闭自身 runtime。用户拥有实现及其借用资源，须在 runtime 关闭后释放。错误按既有 RPC 结果传播，无自动业务重试。
- 修复 QueryGuard 返回阶段取消可能跳过容量释放回调的问题。现在真实业务完成才释放容量；取消观察结果既不提前释放，也不泄漏额度。`inFlight()` 提供 provider 真实业务数量，caller 为零；传输统计继续通过 `snapshot()` 获取。
- provider 关闭先停止准入并等待真实业务最多 5 秒，再关闭绑定、adapter、执行器。排空超时/中断保留原因，仍尝试余下清理；中断标志保留。caller 关闭终结本地 pending，不等待远端。关闭不硬取消借用业务，不证明远端回滚；同样不能将超时/断开解释为未执行。
- 5 秒业务排空、adapter 关闭与执行器关闭是分阶段预算，并非一个总 5 秒期限。自定义实现应按业务所需关闭顺序持有依赖，不能以强制取消代替资源责任。
- reply topic 匹配规则在实例内预编译，保持原完整匹配语义，减少请求路径分配。

## 生成工程迁移

1. 从原未绑定需求蓝图重新生成到新目录并审阅来源差异。来源锁定的旧蓝图继续拒绝快照漂移；若仅存绑定蓝图，先复制备份，只移除旧 `repository.working-tree` artifact 及指向它的 bindings，再重新导入、审阅和绑定；不修改其他设计或手工伪造 hash。
2. 保留用户源码在 `src/main/java/example/` 等自有路径。参考样本新建 `QueryService` 实现和入口，调用 `QueryMain.main(args, new CustomQueryService())`，或从自有组合根持有 `QueryRuntime`。不要修改受管样本/vendor；再生成发现受管编辑仍明确拒绝。
3. 运行 `mvn -Pquality clean verify dependency:copy-dependencies -DincludeScope=runtime`。共享 Checkstyle/PMD/SpotBugs 检查全部来源；JaCoCo 门槛保持生成组合代码 60% 行、50% 分支。生成测试为本地契约测试，真实部署另需认证 broker 与双 JVM 验收。
4. 原外部配置字段和凭据要求保持，见[原查询迁移](20261024-rpc-query-generation.zh-CN.md)。两端分别设置 `ZERO_RPC_CONFIG_FILE`，按生成 README 运行 provider/caller。单独 `QUERY_REGISTERED` 不能证明链路就绪；真实调用成功才是依据。

普通只读查询沿用静态路由，不为该选择连接 Nacos、owner 存储或其他中间件。owner 写入仍要求其专用权威路由、lease/fencing/CAS 契约，不能拿本查询接口代替。

## 验证与限制

实际命令、退出码、缓存、独立工程、失败路径及成本证据见 [plan004](../../plans/plan004-多服务调用与来源装配.md)。完整工具测试、真实认证 Kafka、两个独立工程 quality、业务替换/再生成均分开记录；既有缓存离线成功不代表全新缓存可离线构建。

未承诺任意接口/玩法写入、动态发现、全局顺序、自动 HA、跨机集群容量或生产长稳。合成 guard 基准只用于比较该路径开销，不代表 Kafka 吞吐或端到端 SLO。
