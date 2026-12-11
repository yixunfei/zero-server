# 向导选项与待补全能力

> 本表记录当前工具实现与装配缺口，不是新产品需求目录或全项目优先级。新的需求必须完整保留，再判断实现路径；执行顺序见[原型生成路线](../../../docs/planning/prototype-roadmap.zh-CN.md)。

本表对应 schema v3，核对日期 2026-10-18。计划页返回所选组合的 `missingCapabilities`；`PLANNED` / `UNAVAILABLE` 使 `generationAllowed=false`，REST `/generate` 返回 409。直接 codegen 入口也校验生成边界。

能力成熟度、可生成工程、真实服务连接是三个不同结论。外部集成允许生成适配契约工程；这不代表该功能已在业务启动时启用。模块状态见[能力矩阵](../../../docs/capability-matrix.zh-CN.md)。

## 已打通的生成与本地验证

| 选择 | 生成产物与本地证据 | 仍需应用完成 |
| --- | --- | --- |
| TCP | local 服务入口、真实登录/错误回包、端口释放、`--once` 验证 | 认证、TLS、生产连接策略 |
| UDP | local UDP 入口、监听启动/关闭测试、`--once` 绑定验证 | 可靠性、鉴权、拥塞控制；绑定验证不等于业务报文互通 |
| WebSocket | local `/ws` 二进制帧入口；框架握手/帧/关闭测试，生成工程生命周期验证 | TLS、认证、业务客户端互通和容量 |
| JSON | local `.si` JSON 注解、Gson adapter、codec、同步/异步 dispatcher、TCP JSON 回包 | 跨端兼容及容量；其他模板尚未绑定 JSON 业务分发，继续阻止 |
| Kubernetes | local + TCP/WebSocket 的 Dockerfile、Helm chart、Service、ConfigMap、可选外部 Secret、TCP 就绪/存活探针；Helm lint/template 与本地 TCP 测试 | 镜像构建需能解析框架 Maven 制品；镜像运行、集群、滚动升级未验证 |

## 可生成的适配契约

以下选择输出显式依赖、`config/wizard-selections.properties`、`WizardAdapterRequirements` 和 `ADAPTER_CONTRACTS.md`。生成工程测试覆盖选择快照、缺少/多余绑定拒绝、顺序启动、逆序关闭和启动失败补偿。各功能语义测试位于框架模块，不能把生成的通用生命周期测试称为真实 provider 测试。

| 选择 | 框架端口及本地验证边界 | 应用绑定边界 |
| --- | --- | --- |
| Token / 匿名 / OAuth/OIDC | AuthenticationProvider、会话策略、OidcAdapter；claims/state 校验与会话绑定测试 | 真实 verifier、可信会话与身份入口。非演示网络登录默认返回配置错误；应用须显式注入已认证 handler |
| 远程配置 | RemoteConfigManager/Provider；失败保留、关闭、禁用、超时隔离、单配置地址约束 | provider、凭证、订阅版本顺序、业务配置发布 |
| Trace / 生产观察 | TraceRuntime、OTLP transport、Prometheus/Grafana；span/context/export 结果与模块测试 | RPC/DB/MQ 埋点、exporter、抓取、告警出口 |
| RPC / 集群通信 / 连接治理 | RPC/ownership/discovery/网络策略端口及显式依赖 | 预算、路由、broker/discovery、业务幂等策略；不会因选择治理而自动启动外部连接 |
| GM REST / RPC | GM transport、身份/授权/审批/审计契约 | HTTP listener、可信身份、命令及持久审批审计 |
| CSV / 文件监听 | LocalConfigHotReloadService、watcher；模块解析、授权、debounce/close 测试 | CSV 表、source/decoder/validator、受信操作身份及 watcher 注册 |
| 集群配置热更 | prepare/apply/rollback 协调器；失败节点与补偿异常测试；幂等历史有界 | 节点 transport、持久发布历史、节点超时、网络分区语义 |
| 活动热更 | 独立 JAR/ClassLoader 加载替换、关闭、启动失败补偿测试 | 制品签名/摘要信任策略、GM 发布和持久版本历史 |
| CGLIB 修复 | ManagedCglibPatchService、backup/approval/audit SPI；结构变化拒绝、引擎失败恢复测试 | 实际受管代理引擎、持久备份与审计；核心代码和字段结构变化仍不支持 |

## 已补齐的原阻塞项

| 选择 | 生成产物和本地证据 | 明确边界 |
| --- | --- | --- |
| Protobuf | local 生成 `src/main/proto/game.proto` v1；固定 protoc 3.25.5、官方 Java/C# DTO、descriptor、显式业务 DTO 映射；畸形报文测试与 TCP 登录回包 | `.proto` 是可编辑版本化输入，新增字段/消息须同步映射；C# 已生成但未用 C# 编译器或客户端运行；非 local 业务映射暂不提供 |
| KCP | local 生成真实 KcpServer、受信 `controlPlane(connection)`、监听生命周期和真实 KCP 收发测试 | 控制面必须由应用提供已认证 TCP/TLS 连接；测试身份仅为测试替身。默认本地 session store，不声称 Redis ownership 已接入 |
| 中心/逻辑 | 角色入口、版本化拓扑、DeploymentAdapter、注册/心跳/incarnation 契约；两个真实 JVM 的 loopback 适配测试 | 实际 Kafka 与业务跨服绑定由应用提供；不自动拆分现有单进程业务 |
| 多进程集群 | center + 两个 logic 的拓扑、独立 JVM 测试；认证拒绝、过期拒绝、trace 传递、重复注册、旧实例撤销拒绝和 drain | 本地测试 adapter 仅在测试 classpath；生产 discovery、ownership、持久历史和故障接管需显式接入 |

原清单中没有继续按选项整体禁用的能力；每个选项已有生成入口或可验证适配契约。
不兼容组合仍在写盘前拒绝：非 local 的显式网络/JSON/Protobuf 业务映射，以及不具备 local TCP/WebSocket 监听的 Kubernetes 组合。
这不等于任意模板组合均已实现，也不等于外部能力已自动启用。

## 配置及验证语义

- CLI、REST 后台任务传递同一份类型化选择；只有 `zero-*` 模块 ID 进入框架依赖列表；Protobuf 构建另外显式声明官方 protobuf-java 和 protoc。
- `runVerification=false` / `--skipVerification` 跳过测试和运行，摘要中 `tested`、`ran`、`networkVerified` 都为 false。
- `networkVerified=true` 表示所选监听已成功启动并关闭；TCP 另含请求回包，UDP/WebSocket/KCP 的脚本摘要目前只证明监听生命周期；KCP 报文互通证据来自生成工程测试。
- 适配契约不创建凭证、不注册真实 provider。`draft.*` 是应用绑定建议；配置优先级为文件 > 系统属性 > 环境变量 > 默认值。
- Kubernetes 使用 `ZERO_NET_HOST/PORT` 注入监听地址；chart 重跑拒绝覆盖修改过的资源。TCP 探针仅证明端口可连接，不证明业务健康。
- 未连接真实数据库、Kafka、Nacos、OIDC、OTLP 或 Kubernetes；不声称生产就绪。

已记录的验证范围与剩余边界见[公开迁移说明](../../../docs/migrations/20261016-framework-gaps-wizard.zh-CN.md)；本机任务档案不作为公开使用的前置条件。
