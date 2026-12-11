# 有主资源状态原型生成

PowerShell 示例中的 `$env:ZERO_WORK` 指向你选择的工作目录，`$env:ZERO_DOCKER_ROOT` 指向外部服务数据目录。请按本机环境设置所需变量。

2026-10-28。仅通用字符串状态原型；不把账号、玩家或房间自动迁移为分布式业务。

## 从需求到工程

在 Flutter 的独立空白工程需求页选择“添加静态精确路由原型”或“添加 Nacos 精确发现原型”。两个入口与 CLI 共用 OwnerStatePlan 准入，已有其他业务不会被清空，而是阻断混合生成。

在 tools/prototype-builder/packages/prototype-infrastructure 执行：

```powershell
dart run tool/generate_owner_state.dart ../../../.. $env:ZERO_WORK/my-owned-state static
dart run tool/generate_owner_state.dart ../../../.. $env:ZERO_WORK/my-owned-state-nacos nacos
```

profile 分别是 ownership.kafka-static-v1 和 ownership.kafka-nacos-v1。输出包含 vendor 源码、固定 Maven 依赖、Java 主入口、严格 codec/fence/幂等测试、共享设计资料、blueprint.json、来源 SHA-256、生成文件归属和 ownership-implementation.json。静态组合不引入 Nacos SDK。

运行 `mvn -Pquality clean verify dependency:copy-dependencies -DincludeScope=runtime`；工程不依赖原 checkout 或 zero-* SNAPSHOT 制品。静态分析覆盖全部主源码，JaCoCo 报告全部编译类；生成胶水包聚合门槛为 LINE≥60%、BRANCH≥50%。

## 外部材料与启动

先准备认证 Kafka、PostgreSQL；Nacos 组合还需认证发现服务。配置与秘密放在工程外，设置 ZERO_OWNER_CONFIG_FILE 为绝对 UTF-8 properties 路径。完整字段表、预算和 Kafka ACL 方向随生成 README 输出；未知/重复键或生成模式不符拒绝启动，不生成默认口令。

- 两个 provider 使用不同 processId 和资源配置；namespace、数据库与表前缀属于同一测试部署。
- 每次启动产生新 incarnation；静态配置只列进程白名单，incarnation 来自权威数据库。
- Nacos 只返回端点，不决定资源 owner；127.0.0.1:6200 是逻辑发现坐标，没有 HTTP 监听。
- PostgreSQL 租约、路由、状态及收据使用同一数据库；应用需专用模式建表/读写权限。
- Kafka 使用 SASL_SSL、主机名校验、分离应用/管理账号及按 request/reply 方向限定的 ACL。HMAC 身份委托绑定具体请求路由、载荷、期限与关联，接收门验证后才进入owner/CAS；响应未作应用层签名，broker/管理员仍属于信任边界。
- 每 incarnation 请求和回复 topic 保留，由环境管理员清理；进程不删除数据。

```powershell
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.OwnerStateMain --help
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.OwnerStateMain provider
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.OwnerStateMain commit request-1 0 "状态"
```

provider 通过 stdin 的 stop 或 EOF 关闭。caller 输出 OWNER_COMMITTED，包含版本、replayed 和 Base64 UTF-8 值；失败输出稳定 OWNER_FAILED 码并非零退出。正常关闭等待在途并释放匹配租约/路由/发现及受管资源；强杀只能依靠租约失效和存储 fence。

未知结果可执行同一主类的 `receipt <原requestId>`，或调用 `OwnerPrototypeReceipts.lookup(settings, requestId)`。只查已有PostgreSQL收据，不创建schema、Kafka、Nacos或租约；没有活owner也能查。CONFIRMED确认历史提交，UNOBSERVED仅表示未观察到，不能证明未执行，不能据此自动重发。数据库错误明确失败；提交与查询ID统一最多512字符。该部署查询入口依赖数据库权限，不代表玩家数据授权。

## 状态与故障语义

权威路由 → 精确 process/incarnation provider → 独占 topic → 接收资源/身份/lease 校验 → PostgreSQL 事务锁租约、CAS、收据 → 回执。

每资源最多 4096 字节 UTF-8 状态、8192 字节内部信封、64 在途。requestMillis 100–30000 从提交入口起覆盖排队、路由与发送；上游可通过commit(command, remainingBudget)进一步收紧，不在路由后续期。不宣称整个启动/发现/数据库 IO 是硬截止；leaseMillis 5000–300000。topic 准备等待 15 秒、管理客户端关闭 1 秒，事务/连接/关闭另有有限预算。无隐式重试、回退、业务 FIFO 或硬取消。

同 requestId/期望版本/内容重放原提交结果；同 ID 改内容或版本冲突拒绝。超时、取消、断开都可能已经提交但丢回执；显式通过当前 owner 重放原命令，不能换新 requestId 自动重发。先校验当前 fence 再读取收据，旧 owner 不能通过重放绕过权限。

显式 claim=true 不能抢占有效租约；过期后接管，先恢复耐久快照再公布路由并开放写入。失租/续约失败关闭准入，不自动抢回。资源 generation 隔离，但本切片不提供全局 current-generation 注册表。

## 继续开发与再生成

在新建的未受管 Java 文件中校验业务输入并调用 OwnerPrototypeRuntime.commit(OwnedStateCommand)，或包装生成 CLI；保留 requestId/CAS，业务规则不修改受管 vendor。为扩展补业务测试。

```powershell
dart run tool/generate_owner_state.dart ../../../.. $env:ZERO_WORK/my-owned-state static $env:ZERO_WORK/my-owned-state/blueprint.json
dart run tool/verify_generated_project.dart $env:ZERO_WORK/my-owned-state
```

同源重导入应逐字节一致并保留用户文件；手改受管文件、绑定或来源漂移拒绝覆盖。更换来源需要重新审查蓝图，不把旧绑定伪装成自动升级。

验收见[任务证据](../../tasks/archive/20261028-owner-routing-generation/VERIFY.md)。未覆盖账号/房间迁移、跨资源事务、在线 schema 升级、自动 HA、多机房、生产容量或公网部署。

## 通用服务状态变更接口（组合根接线中）

`OwnedStateService`面向通用服务，不依赖上述固定原型或游戏业务。它借用匹配的租约与状态provider：业务`Mutation`接收可信意图和当前状态，只计算`Change(state, response)`；框架将意图指纹、下一状态和原响应一起提交。输入、状态和响应各有明确UTF-8字节预算，不创建线程或数据库连接。业务计算不得执行外部副作用；争用时可能计算多次，原子CAS决定唯一提交，不能据此宣称任意业务恰好执行一次。

`execute`保留原剩余期限，接收fence与提交fence都生效，不自动重试。`lookup`只核对原意图并返回历史版本/响应，不需要活owner；未观察到不能证明未执行。主体、操作、输入、请求ID或预期版本变化不能取得原响应。认证、数据权限、实际在途和provider生命周期由调用组合根负责，字符串主体不是认证凭据。

PostgreSQL显式使用`OwnedStatePayloadCodec`版本1；它不是旧String codec的自动升级。新资源代际应使用匹配格式，已有状态不得直接换codec或以解码失败初始化为空。格式损坏/预算不符明确为CORRUPT_STATE；期限耗尽为DEADLINE_EXCEEDED，后者仍可能已提交，须查询核对。

本接口已在仓库外公开SPI工程通过真实PG的事务不可见性、并发胜者、原响应保留、提交后超时及只读独立JVM查询，见plan027的owned-service证据。通用ServiceApplication和桌面装配尚未接通，当前不能通过该段文档把SERVICE-STATE-02视为已解除，也不要求业务用户自行拼框架胶水后当作最终交付。
