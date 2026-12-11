# 仓库依赖门禁

`java scripts/ZeroArchitectureGuard.java` 在原源码边界检查之外执行 `ZeroDependencyGuard`，子检查非零退出会使架构门禁失败。CI 同时执行 `java scripts/VerifyDependencyGuard.java` 的隔离正负夹具。

## 模型与审核清单

[`module-dependencies.tsv`](module-dependencies.tsv) 记录全部节点和实际依赖边。2026-11-06增加zero-social/zero-boss：78个POM节点（根、76个默认模块、1个benchmark）及323条去重声明边，包含继承的test依赖。相对原清单只增加两节点及四条边，旧边不变。

- `module` 行：POM 路径、group:artifact:version、默认/profile 模块声明来源。
- `edge` 行：消费模块 POM、目标坐标、scope、optional、type、classifier、实际声明 POM/profile。dependencyManagement 只为实际声明补默认值，不直接构成依赖边。
- 读取仓内父链、仓内 BOM 和属性。对相关 profile 枚举组合并取保守并集；不根据本机 OS 只检查当前激活项。epoll 两个 classifier 分开记录。
- compile/runtime/provided/system 都参与声明模块的生产硬约束及环检测。test 不参与生产图。optional 仍约束声明模块自身；消费者闭包不自动传播下层 optional/provided/system 边。
- 核心/基础模块依赖、驱动边界、集成模块闭包及生产环独立于清单；同步改清单不能豁免违规。
- zero-social/zero-boss的生产依赖只允许zero-core，通用data/cache闭包禁止反向依赖二者；频道、好友和Boss不得隐式带入房间/存储/网络。隔离夹具验证social→room和data-json→boss拒绝。

合法依赖变更须同时修改模块图和清单并审核。`java scripts/ZeroDependencyGuard.java --print` 仅向标准输出打印候选清单，仍执行硬约束；不会写入或自动接受清单。普通检查发现增删、坐标或来源变化时失败。

## 明确边界

2026-11-06 M19增加一条query→log生产边（总324条，节点数不变），服务于QueryRuntime显式追踪装配；来源闭包复用log/monitor定义而不取得监控资源。两个守卫及31个依赖隔离夹具通过，见plan027/M19/query-tracing/guards-01。该切片不表示实际跨进程追踪验收完成。

这是本仓静态模型，不是完整 Maven effective model 或第三方传递供应链审计。外部父/BOM、带相关 profile 的导入 BOM、未解析关键属性、超过 128 种相关 profile 组合会明确拒绝，须扩展模型与回归后再接入。第三方 exclusions、版本冲突调解不用于放宽本仓硬约束，闭包采取保守判断。生产同模块环即使某些 profile 在特定部署中互斥，也被拒绝。

生成工程的组合根依赖不虚构为本仓Reactor节点。S7 RPC附加的SLF4J API/simple 1.7.36均为runtime，清单由生成 `reports/rpc-implementation.json` 的runtimeDependencies持有，实际Maven树/JAR摘要另行验证；源码来源仍仅包含已审查Kafka闭包。模块清单无变更，两个守卫仍须通过。详见[生成依赖迁移](../migrations/20261031-rpc-diagnostic-logging.zh-CN.md)。

夹具在 `target/dependency-guard-verify/<uuid>` 保留变异 POM 和拒绝原因；不修改工作树 POM。覆盖原 profile/parent/cycle 三项漏检、继承 JUnit、management-only、optional、scope、缺模块、未解析属性、profile 属性/管理覆盖及清单漏行。

2026-10-30 补齐已有 Outbox Kafka 驱动所有者及本地 Starter 的 Outbox/Redis auth/Nacos owner Adapter 拒绝路径；25 项夹具通过。驱动许可仍限于明确模块，中立模块新增 Kafka 依赖必须失败。具体命令与结果见[本轮验证](../../tasks/archive/20261030-scaffold-realignment/VERIFY.md)。


S3将业务专用Mongo实现迁至zero-game-persistence-mongo；通用data/cache及data-*模块的生产闭包禁止game/player/room/world/NPC/outbox业务模块，包含profile和optional声明，test依赖保留独立边界。新增Mongo直接/optional业务依赖、JSON传递业务依赖拒绝及test-only接受夹具，共29项。同步清单不能豁免该约束。
