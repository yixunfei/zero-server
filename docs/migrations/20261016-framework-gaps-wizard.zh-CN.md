# 向导框架缺口补全迁移说明

日期：2026-10-16。适用版本：`0.1.x` 开发阶段。

本次变更把 `wizard/docs/FRAMEWORK-GAPS.zh-CN.md` 中的能力缺口拆成运行时契约、生成器装配和验证三层。向导不会因为 Maven 依赖存在就把能力标记为可生成；只有运行时入口、生成参数、生命周期和验证链同时接通后才解除阻塞。

## 生成请求变更

脚手架请求增加类型化 `ScaffoldSelections`，覆盖传输、应用协议、登录、通信治理、GM、热更、配置、观察性和部署架构。Java CLI、REST 任务和本地生成脚本应传递同一组选项，并在生成工程写入 `config/wizard-selections.properties`。旧的直接 codegen 调用可使用默认选择，但向导请求不再通过自由字符串绕过校验。

`runVerification` 只代表生成任务是否执行既定的本地构建/测试验证，不代表外部中间件、容量、灾备或生产就绪。敏感配置仍使用引用占位符，生成工程必须显式绑定。

## 新增能力边界

- `zero-net` 提供 WebSocket 生命周期和帧预算边界；应用仍需选择认证和业务 handler。
- `zero-protocol` / `zero-codegen` 提供 JSON、Protobuf 的 codec/映射入口；不兼容类型必须拒绝，跨端制品仍需按语言验证。
- `zero-security` 提供 OIDC discovery、PKCE、issuer/audience/nonce/有效期校验和会话绑定 SPI；真实身份平台由 Adapter 注入。
- `zero-hot-update` 提供远程配置失败策略、集群发布补偿、活动 ClassLoader 和 fail-closed CGLIB 修复边界；核心代码与字段结构变更不在修复范围。
- `zero-log` 提供采样、异步上下文和 exporter 边界；OTLP 传输由适配器提供。
- Kubernetes 架构生成 Helm 资源、健康探针、配置和 Secret 引用示例，凭证必须由外部 Secret 管理。

## 验证要求

已接通能力必须有 focused tests 覆盖成功、拒绝、超时/失败恢复和资源关闭。Kafka、Nacos、OIDC、OTLP 和 Kubernetes 的真实外部证据仍需隔离环境执行；没有外部证据时只能保留 `LIMITED`/warning，不得宣称生产就绪。

## 回滚

生成输出继续使用 ownership manifest、工程锁和事务升级机制。若新选择在生成或验证阶段失败，任务报告 `FAILED`，不得报告成功或覆盖用户未拥有的文件。运行时 Adapter 可独立回退到既有 local/file/none 选择。

详细实现计划和验证记录见 `tasks/archive/20261018-framework-gaps-wizard/`。

## 2026-10-18 接续实现与迁移

- 新工程生成 `WizardAdapterRequirements`、绑定生命周期测试、`ADAPTER_CONTRACTS.md` 和完整选择快照。适配契约允许生成不等于集成已启用，应用需显式提供 provider/handler。
- 非演示登录的网络入口默认拒绝请求，必须通过生成服务的 `start(config, authenticatedHandler)` 提供可信鉴权与业务分发；本地业务 demo 仍使用 fixture，不应当作身份认证证据。
- `OidcAuthenticationRequest` 删除自动令 expectedState 等于回调 state 的五参数构造器；调用方必须传入受信短期存储中的 expectedState。
- `RemoteConfigManager` 每实例绑定一个配置地址，只允许一个并发拉取；禁用/关闭后拒绝请求，不再通过 timeout 完成 provider 原始 Future。供应商负责版本单调和订阅顺序。
- 活动加载器拒绝父加载器提供的入口类和非本加载器拥有的替换目标；失败时关闭已创建插件和 ClassLoader，清理异常保留为 suppressed。
- 集群配置发布补偿所有已尝试节点，异常继续传播；历史容量为 1024，满后拒绝新发布。应用需外置持久历史和周期管理；节点调用仍由 adapter 保证有界。
- TraceSpan 必须在创建线程关闭；异步 exporter 失败通过只读 `exportResult()` 观察，应用应注册失败观察器。
- local TCP/UDP/WebSocket 增加生成监听生命周期测试；TCP + JSON 已验证真实业务回包。Kubernetes 只支持 local + TCP/WebSocket，使用 TCP 探针和显式外部 Secret 引用。Dockerfile 构建依赖可访问的框架 Maven 制品，镜像和集群未验证。
- Runner 新增 `networkVerified`；跳过验证不会报告测试或运行成功。Flutter 便携包包含 Kubernetes 生成脚本。
- Protobuf 选择在 local 生成 `src/main/proto/game.proto` v1、官方 Java/C# DTO 与 descriptor，并通过显式映射复用内部 BO。构建下载固定 protoc 3.25.5；新增消息需同时扩展 `.proto` 和映射。外层 Zero frame/错误帧保持既有格式，业务 payload 选择 protobuf，不支持把二进制 payload 与 protobuf 混发。
- KCP 生成 KcpServer 与 `controlPlane(IConnection)`；不自动创建受信身份。票据签发保持现有 TLS/认证校验，默认本地 session store；生产控制通道和 Redis 会话能力需显式绑定。
- center-logic/cluster 新增 `DeploymentRoleMain`、`DeploymentAdapter`、`DeploymentTopology`、`DeploymentRegistry` 和 `config/topology.properties`。本地测试启动两个/三个独立 JVM；测试 transport 不进入发布源码，外部 adapter 和业务跨服装配仍由应用提供。
- 非 local 的显式网络/JSON/Protobuf 业务映射，以及缺少 local TCP/WebSocket 监听的 Kubernetes 组合继续拒绝。选项可生成不代表任意组合或生产环境已验证。

当前验证记录：`tasks/archive/20261018-framework-gaps-wizard/VERIFY.md`。所有自动验证仅限本地契约与生成工程；未发布、未连接生产服务。

## 最终本地验证证据（2026-10-18）

- 22 模块 `mvn -pl zero-codegen,zero-net,zero-security,zero-hot-update,zero-log,zero-runtime-log,zero-player -am -Pquality verify` 通过；后续协议职责拆分用 `mvn -pl zero-codegen -am -Pquality verify` 复验，138 项 codegen 测试通过。
- 最新身份/热更回归：`mvn -pl zero-security,zero-hot-update -am -Pquality verify` 通过（security 13、hot-update 28）；包括 state 不匹配拒绝和补偿失败不重复执行回归。
- 向导 `mvn -f wizard/pom.xml test`：28 项通过。架构守卫：62 模块、22 规则、0 违规。
- 生成工程：TCP JSON/Kubernetes 15、UDP 契约 12、WebSocket JSON 12、Token TCP 15、Protobuf TCP 16、KCP 13、cluster 13、runtime center-logic 9、KCP+Protobuf+cluster+remote+trace+GM RPC+code 热修复组合 17 项测试，全部通过。后两种进程架构测试分别启动三/两 JVM；组合中的 KCP 测试包含真实业务登录。
- Protobuf 产出 Java `GameMessages.java`、C# `Game.cs` 与 descriptor；C# 未执行编译/互通。Helm 3.17.3 官方校验和通过，生成 chart `helm lint`、`helm template --set secret.existingName=external-secret` 通过。
- Flutter analyze/test 通过；Windows x64 Release 便携包构建成功，包内全部文件清单和 ZIP SHA-256 校验通过。包内 JAR 计划核验 KCP+Protobuf+cluster+remote+trace+RPC+code 组合 `generationAllowed=true`、`missingCapabilities=[]`。
- 日志：`target/gaps-quality-final.log`、`target/gaps-codegen-final.log`、`target/gaps-contract-final.log`、`target/gaps-wizard-final.log`、`target/gaps-*-verify.log`、`target/gaps-architecture-final.log`、`target/gaps-windows-package.log`、`target/gaps-packaged-plan.log`。这些是本机验证输出，不作为仓库发布制品。

未执行：真实数据库/Kafka/Nacos/OIDC/OTLP、Docker 镜像构建/运行、Kubernetes 集群、C# 客户端互通、容量/长稳/分区故障。生成契约要求应用显式绑定，不表示外部服务或跨服业务已运行。
