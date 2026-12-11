package group.zn.zero.wizard;

import java.util.List;

import static group.zn.zero.wizard.WizardModels.ImplementationDetail;
import static group.zn.zero.wizard.WizardModels.Option;
import static group.zn.zero.wizard.WizardModels.Question;
import static group.zn.zero.wizard.WizardModels.Status;

/** Versioned question catalog with implementation details for every capability. */
public final class WizardSchema {
    /** Current wire schema version. */
    public static final int VERSION = 3;

    private WizardSchema() {
    }

    /** Returns the complete question set used by CLI, REST and Flutter. */
    public static List<Question> questions() {
        return List.of(questionProject(), questionScenario(), questionTransport(), questionProtocol(), questionLogin(), questionStorage(), questionCache(), questionArchitecture(), questionCommunicationGovernance(), questionConfiguration(), questionObservability(), questionGm(), questionHotUpdate())
                .stream().map(WizardConfigurationCatalog::enrich).toList();
    }

    private static Question questionProject() {
        return new Question("project", "项目", "项目身份和 Java 包名", true, "", "project",
                        detail("生成器使用 Maven 项目模板和 Java 包名创建源码", List.of("zero-server-starter"), List.of(), List.of()),
                        List.of(
                                option("name", "项目名称", "生成工程目录和 artifact 名称", Status.IMPLEMENTED, "",
                                        "作为 Maven artifact 和默认输出目录名称", List.of(), List.of(), List.of()),
                                option("package", "Java 包名", "业务源码的根包名", Status.IMPLEMENTED, "",
                                        "作为生成源码的根 package", List.of(), List.of(), List.of())));
    }

    private static Question questionScenario() {
        return new Question("scenario", "业务类型", "决定默认业务模板和第一条验证流程", true, "", "game",
                        detail("由现有 scaffold 模板装配对应业务运行时", List.of("zero-runtime-bootstrap"), List.of(), List.of()),
                        List.of(
                                option("local", "本地 RPG", "登录、进入场景和移动的本地原型", Status.PROTOTYPE,
                                        "账号鉴权、断线恢复和正式持久化需要应用接入", "LocalGameFlow 组合 player/scene/actor 运行时",
                                        List.of("zero-player", "zero-scene", "zero-codegen"), List.of(), List.of("只适合本地原型")),
                                option("room", "房间对战", "房间生命周期和小局状态原型", Status.PROTOTYPE,
                                        "匹配、广播、观战和跨服语义未固化", "Room 模板提供房间状态和事件骨架",
                                        List.of("zero-room", "zero-event", "zero-codegen"), List.of(), List.of()),
                                option("scene-sync", "场景同步", "场景实体和可见性查询原型", Status.PROTOTYPE,
                                        "正式 AOI、广播和快照协议未固化", "Scene/AOI/state-sync 模块组合",
                                        List.of("zero-scene", "zero-aoi", "zero-state-sync", "zero-codegen"), List.of(), List.of()),
                                option("frame-sync", "帧同步", "lockstep 输入和固定帧推进原型", Status.PROTOTYPE,
                                        "时钟、补帧、回滚和反作弊未固化", "固定帧事件和输入缓冲骨架",
                                        List.of("zero-frame-sync", "zero-codegen"), List.of(), List.of()),
                                option("runtime", "空白运行时", "从 core/runtime/bootstrap 按需装配", Status.LIMITED,
                                        "业务流程需要应用自行实现", "仅装配通用运行时启动器",
                                        List.of("zero-runtime", "zero-runtime-bootstrap"), List.of(), List.of())));
    }

    private static Question questionTransport() {
        return new Question("transport", "通信传输", "服务器监听和服务间传输方式", true, "", "communication",
                        detail("由 zero-net 和可选 adapter 提供传输边界", List.of("zero-net"), List.of(), List.of("IO 线程不得执行业务阻塞逻辑")),
                        List.of(
                                option("none", "无网络监听", "仅运行本地业务 smoke", Status.IMPLEMENTED, "", "不创建网络监听器",
                                        List.of(), List.of(), List.of()),
                                option("tcp", "Netty TCP", "生成网络策略和 TCP 原型入口", Status.LIMITED,
                                        "握手、鉴权、TLS 和生产连接治理需要应用接入", "Netty channel pipeline + zero-net adapter",
                                        List.of("zero-net"), List.of(), List.of("需要配置连接上限和超时")),
                                option("udp", "UDP", "生成 UDP 监听和本地生命周期验证", Status.LIMITED,
                                        "UDP 不提供可靠传输、鉴权或拥塞控制；策略由应用负责",
                                        "ServerFactory.udp + 生成工程监听生命周期测试",
                                        List.of("zero-net"), List.of(), List.of()),
                                option("websocket", "WebSocket", "浏览器/H5 传输", Status.LIMITED,
                                        "已接入握手、路径、分片聚合、帧预算和生成的 dispatcher；认证、TLS 与容量由应用验证",
                                        "ServerFactory.websocket + NettyWebSocketServer + 共享业务 handler",
                                        List.of("zero-net"), List.of(), List.of()),
                                option("kcp", "KCP", "弱网实时传输方向", Status.LIMITED,
                                        "生成 KcpServer 与本地收发测试；应用提供已认证的 TCP/TLS 控制连接，默认本地 session store",
                                        "KcpServer + 显式 controlPlane；Redis ownership 与公网容量需另行接入验证",
                                        List.of("zero-net-kcp", "zero-runtime-kcp"), List.of(), List.of())));
    }

    private static Question questionProtocol() {
        return new Question("protocol", "应用协议", "协议 DSL、编码和客户端输出", true, "", "communication",
                        detail("由 protocol DSL 生成 DTO、codec、事件和客户端协议代码", List.of("zero-protocol", "zero-codegen"), List.of(), List.of("协议 ID 变更需要迁移说明")),
                        List.of(
                                option("binary-dsl", "Binary DSL", "使用 .si 生成 Java/客户端协议代码", Status.LIMITED,
                                        "生成规则和正式跨端兼容需单独验收", "读取 .si 文件并生成 DTO/codec/dispatcher",
                                        List.of("zero-protocol", "zero-codegen"), List.of(), List.of()),
                                option("json", "JSON", "作为应用自定义协议方向", Status.LIMITED,
                                        "Gson adapter、协议 codec 和同步/异步 JSON dispatcher 已接入；跨端兼容和生产体积需应用验证",
                                        "zero-protocol-json + zero-codegen 生成 JsonCodec/dispatchJson",
                                        List.of("zero-protocol", "zero-protocol-json", "zero-codegen"), List.of(), List.of()),
                                option("protobuf", "Protobuf", "版本化协议源与官方客户端产物", Status.LIMITED,
                                        "local 模板生成 game.proto v1、Java/C# DTO、descriptor 与业务映射；扩展消息需同步显式映射并验证兼容",
                                        "固定 protoc 版本 + LocalGameProtobufAdapter + TCP 业务回包测试",
                                        List.of("zero-protocol", "zero-codegen"), List.of(), List.of())));
    }

    private static Question questionLogin() {
        return new Question("login", "登录流程", "身份入口和会话生命周期", true, "", "identity",
                        detail("模板提供登录事件骨架，身份验证由应用服务接入", List.of("zero-event"), List.of(), List.of("登录成功后应绑定 player actor")),
                        List.of(
                                option("local-demo", "本地演示登录", "模板内置最小登录调用", Status.PROTOTYPE,
                                        "不提供真实账号、渠道、签名、刷新和风控", "本地 fixture 直接创建演示玩家",
                                        List.of("zero-player"), List.of(), List.of()),
                                option("token", "Token 验证", "由应用绑定 Token verifier", Status.LIMITED,
                                        "生成 fail-closed 的 AuthenticationProvider 适配契约；不会信任 token 或创建身份服务",
                                        "AuthenticationProvider + 生成的显式 adapter 生命周期契约",
                                        List.of("zero-security"), List.of("IDENTITY_PROVIDER"), List.of()),
                                option("oauth", "OAuth/OIDC", "外部身份提供商适配契约", Status.LIMITED,
                                        "生成 OIDC adapter 契约与本地 fail-closed 测试；provider HTTP、密钥和业务登录绑定由应用注入",
                                        "OidcAdapter + discovery/token verifier ports",
                                        List.of("zero-security"), List.of("IDENTITY_PROVIDER"), List.of()),
                                option("anonymous", "匿名会话", "由应用绑定有界匿名会话策略", Status.LIMITED,
                                        "生成会话策略适配契约；不创建正式账户身份或默认放行实现",
                                        "应用拥有的有界匿名 session adapter contract",
                                        List.of("zero-player"), List.of(), List.of())));
    }

    private static Question questionStorage() {
        return new Question("storage", "数据库策略", "业务主数据、平台数据和缓存的职责选择", true, "", "data",
                        detail("通过 Repository/DataService 抽象接入数据 adapter", List.of("zero-data"), List.of(), List.of("存储 schema、索引和迁移由应用负责")),
                        List.of(
                                option("none", "内存", "最小本地原型", Status.IMPLEMENTED, "重启丢失数据", "仅使用运行时内存对象",
                                        List.of(), List.of(), List.of()),
                                option("postgresql", "PostgreSQL", "平台、账号和关系型数据方向", Status.LIMITED,
                                        "查询模型、索引和部署迁移需应用定义", "PostgreSQL Repository adapter",
                                        List.of("zero-data-postgresql"), List.of("POSTGRESQL"), List.of()),
                                option("mongo", "MongoDB", "游戏业务主数据方向", Status.LIMITED,
                                        "集合 schema、索引和容量需应用验证", "Mongo Repository adapter + object mapping",
                                        List.of("zero-data-mongo"), List.of("MONGODB"), List.of()),
                                option("redis", "Redis", "缓存、排行榜和短期状态方向", Status.LIMITED,
                                        "持久化、热 key 和大集合策略需应用验证", "Redis data adapter",
                                        List.of("zero-data-redis"), List.of("REDIS"), List.of())));
    }

    private static Question questionCache() {
        return new Question("cache", "缓存策略", "是否启用 L1/L2 和失效策略", true, "", "data",
                        detail("由 zero-cache 负责自动加载、失效和写回策略", List.of("zero-cache"), List.of(), List.of("缓存必须定义版本、防击穿和防穿透策略")),
                        List.of(
                                option("none", "不使用缓存", "直接访问内存或 Repository", Status.IMPLEMENTED, "", "跳过缓存层",
                                        List.of(), List.of(), List.of()),
                                option("local", "本地缓存", "单进程缓存基础", Status.LIMITED, "容量和热 key 需压测", "进程内 L1 cache",
                                        List.of("zero-cache"), List.of(), List.of()),
                                option("redis", "Redis L2", "本地 + Redis 分布式缓存方向", Status.LIMITED,
                                        "版本、写回和恢复策略需应用验证", "L1 local cache + Redis L2 adapter",
                                        List.of("zero-cache", "zero-data-redis"), List.of("REDIS"), List.of())));
    }

    private static Question questionArchitecture() {
        return new Question("architecture", "服务器架构", "进程和基础设施部署方式", true, "", "deployment",
                        detail("通过 runtime/bootstrap 组合单进程或多进程启动入口", List.of("zero-runtime-bootstrap"), List.of(), List.of("部署、容量和灾备需要单独验证")),
                        List.of(
                                option("single", "单进程", "本地原型和垂直切片", Status.IMPLEMENTED, "", "单 JVM 内组合所有已选模块",
                                        List.of("zero-runtime-bootstrap"), List.of(), List.of()),
                                option("center-logic", "中心/逻辑双进程", "复用 RPC 契约拆进程", Status.LIMITED,
                                        "生成两 JVM 角色契约和本地 loopback 测试；Kafka adapter 和业务跨服绑定由应用提供",
                                        "DeploymentTopology + DeploymentRoleMain + 显式 DeploymentAdapter",
                                        List.of("zero-rpc", "zero-rpc-kafka"), List.of("KAFKA"), List.of()),
                                option("cluster", "多进程集群", "Kafka/Nacos/数据 Adapter 组合", Status.LIMITED,
                                        "生成三 JVM 拓扑契约及本地验证；外部服务发现、RPC、ownership 和业务路由由应用绑定",
                                        "版本化角色拓扑 + incarnation 注册状态 + 独立 JVM 契约测试",
                                        List.of("zero-rpc", "zero-rpc-kafka", "zero-discovery", "zero-discovery-nacos", "zero-ownership"), List.of("KAFKA", "NACOS"), List.of()),
                                option("kubernetes", "容器编排", "为单进程运行时生成 Helm 部署资源", Status.LIMITED,
                                        "生成 chart、探针和 Secret 引用；镜像、集群容量和升级验证由应用负责",
                                        "GenerateKubernetesResources 输出 Helm chart、Deployment、Service、ConfigMap 和 Secret 引用",
                                        List.of("zero-runtime-bootstrap"), List.of("KUBERNETES"),
                                        List.of("只生成部署资源，不自动连接集群"))));
    }

    private static Question questionCommunicationGovernance() {
        return new Question("communication-governance", "通信治理", "连接、超时、限流、RPC 和集群通信语义", true, "", "communication-governance",
                        detail("在传输层之上集中描述连接与服务间通信治理策略", List.of("zero-net"), List.of(), List.of("通信治理不等同于传输协议")),
                        List.of(
                                option("none", "默认通信", "仅使用传输层默认行为", Status.IMPLEMENTED, "", "沿用 adapter 默认连接和超时",
                                        List.of(), List.of(), List.of()),
                                option("basic", "连接治理", "连接上限、请求超时和基础限流", Status.LIMITED,
                                        "生产连接预算和压测仍需应用验证", "Netty channel policy + request timeout interceptor",
                                        List.of("zero-net"), List.of(), List.of()),
                                option("rpc", "RPC 治理", "request/response、幂等、超时和重试", Status.LIMITED,
                                        "跨服务幂等和失败策略需要业务确认", "RPC envelope + correlationId + timeoutAt",
                                        List.of("zero-rpc"), List.of("RPC_TRANSPORT"), List.of()),
                                option("cluster", "集群通信", "服务发现、广播和 ownership 路由", Status.LIMITED,
                                        "故障接管、容量和一致性仍需真实环境验证", "Nacos discovery + Kafka RPC/broadcast + ownership",
                                        List.of("zero-rpc", "zero-rpc-kafka", "zero-discovery", "zero-discovery-nacos", "zero-ownership"), List.of("NACOS", "KAFKA"), List.of())));
    }

    private static Question questionConfiguration() {
        return new Question("configuration", "配置管理", "配置来源、覆盖优先级和变更边界", true, "", "configuration",
                        detail("启动配置快照；文件优先于系统属性、环境变量和默认值", List.of("zero-core", "zero-runtime-bootstrap"), List.of(), List.of("配置热更由热更新模块单独决定", "provider 由应用显式绑定")),
                        List.of(
                                option("file", "本地文件", "properties 配置快照", Status.IMPLEMENTED, "", "ZeroConfigLoader 读取 properties；由应用显式提供路径",
                                        List.of("zero-runtime-bootstrap"), List.of(), List.of()),
                                option("env", "环境配置", "系统属性和环境变量补充文件中未设置的键", Status.LIMITED,
                                        "部署平台的密钥注入和敏感字段治理需应用接入", "ZeroConfigLoader.loadStandard(defaults)：文件 > 系统属性 > 环境变量 > 默认值；仅解析已声明键。生成工程诊断入口已接入，业务启动由应用绑定",
                                        List.of("zero-runtime-bootstrap"), List.of(), List.of()),
                                option("remote", "远程配置中心", "生成远程 provider 适配契约", Status.LIMITED,
                                        "生成 RemoteConfigProvider/version/failure policy 契约及本地 fail-closed 测试；真实 provider、凭证和运行时注册由应用绑定",
                                        "zero-hot-update RemoteConfigManager + provider SPI",
                                        List.of("zero-hot-update"), List.of("CONFIG_CENTER"), List.of())));
    }

    private static Question questionObservability() {
        return new Question("observability", "观察性", "日志、指标、追踪和告警出口", true, "", "observability",
                        detail("统一日志字段、TraceId、Prometheus 指标和告警规则", List.of("zero-log", "zero-monitor"), List.of(), List.of("观察性只负责诊断，不改变业务权限")),
                        List.of(
                                option("basic", "基础观察", "运行日志和基础指标", Status.LIMITED,
                                        "生产出口、告警和容量预算需应用接入", "zero-log + zero-monitor 本地输出",
                                        List.of("zero-log", "zero-monitor"), List.of(), List.of()),
                                option("production", "生产观察", "日志、Prometheus、Grafana 和告警适配契约", Status.LIMITED,
                                        "生成观察性依赖与本地契约测试；不会启动 exporter、远程抓取或告警投递",
                                        "Prometheus metrics + Grafana template + alert rules",
                                        List.of("zero-log", "zero-monitor"), List.of("PROMETHEUS", "GRAFANA"), List.of()),
                                option("trace", "全链路追踪", "TraceId 与 OTLP exporter 适配契约", Status.LIMITED,
                                        "生成 span/context/exporter 适配契约与本地测试；RPC/DB/MQ 自动埋点及 OTLP endpoint 仍由应用接入",
                                        "zero-log TraceRuntime + OtlpTransport contract",
                                        List.of("zero-log", "zero-runtime-log"), List.of("TRACE_BACKEND"), List.of())));
    }

    private static Question questionGm() {
        return new Question("gm", "GM/后台", "后台命令、权限、审批和审计边界", true, "", "gm",
                        detail("提供 GM DSL 与 REST/RPC 标准 API，后台身份由外部系统负责", List.of("zero-gm"), List.of(), List.of("所有后台操作必须进入审计日志")),
                        List.of(
                                option("none", "不启用", "不生成 GM/后台入口", Status.IMPLEMENTED, "", "不装配后台 API",
                                        List.of(), List.of(), List.of()),
                                option("rest", "GM REST", "生成 GM REST 适配契约", Status.LIMITED,
                                        "生成 REST transport/identity adapter 契约和本地拒绝测试；不启动 HTTP listener，需应用绑定权限、审批和审计",
                                        "zero-gm + zero-gm-rest controller boundary",
                                        List.of("zero-gm", "zero-gm-rest"), List.of("GM_GATEWAY"), List.of()),
                                option("rpc", "GM RPC", "通过内部 RPC 执行后台命令", Status.LIMITED,
                                        "生成 GM/RPC transport 契约和本地授权边界测试；后台身份、审批和审计由应用平台注入",
                                        "zero-gm command handler + zero-rpc endpoint contract",
                                        List.of("zero-gm", "zero-rpc", "zero-rpc-kafka", "zero-runtime-kafka"),
                                        List.of("RPC_TRANSPORT"), List.of())));
    }

    private static Question questionHotUpdate() {
        return new Question("hot-update", "热更新", "配置、活动和代码修复的变更边界", true, "", "hot-update",
                        detail("按无感、卡顿、闪断、降级熔断和停机维护分级管理变更", List.of("zero-hot-update"), List.of(), List.of("核心代码不应依赖普通代理热更")),
                        List.of(
                                option("none", "不启用", "仅通过重启发布变更", Status.IMPLEMENTED, "", "不装配热更新入口",
                                        List.of(), List.of(), List.of()),
                                option("config", "配置热更", "生成受控 CSV 热更适配契约", Status.LIMITED,
                                        "生成单表授权/source/审计契约与本地测试；业务 CSV 定义及受信身份由应用绑定",
                                        "LocalConfigHotReloadService + CsvSource adapter boundary",
                                        List.of("zero-hot-update", "zero-server-starter"), List.of(), List.of()),
                                option("config-watch", "配置文件监听", "自动监听本地 CSV 文件变化", Status.LIMITED,
                                        "生成 WatchService/source/授权契约与本地生命周期测试；业务 CSV 定义和 watcher 参数由应用绑定",
                                        "WatchService + debounce + asynchronous validation adapter boundary",
                                        List.of("zero-hot-update", "zero-server-starter"), List.of(), List.of()),
                                option("config-cluster", "集群配置热更", "多节点版本分发适配契约", Status.LIMITED,
                                        "生成协调器/node transport/history 契约及本地 prepare/apply/rollback 测试；不连接 Kafka 或发布配置",
                                        "DefaultClusterConfigCoordinator + application ClusterConfigNode",
                                        List.of("zero-hot-update", "zero-rpc", "zero-rpc-kafka", "zero-runtime-kafka"), List.of("KAFKA"), List.of()),
                                option("activity", "活动热更", "活动插件发布适配契约", Status.LIMITED,
                                        "生成隔离 ClassLoader/GM release adapter 契约与本地 load/replace/unload 测试；不加载制品或持久化版本",
                                        "Activity ClassLoader + application-owned release/history ports",
                                        List.of("zero-hot-update", "zero-gm"), List.of(), List.of()),
                                option("code", "代码修复", "CGLIB 方法修复适配契约", Status.LIMITED,
                                        "生成 fail-closed patch/backup/approval/audit 契约及本地恢复测试；不替换 class；字段结构变化和核心代码仍不支持",
                                        "ManagedCglibPatchService + backup/audit ports",
                                        List.of("zero-hot-update"), List.of(), List.of())));
    }

    private static Option option(final String id, final String label, final String description,
                                 final Status status, final String gap, final String implementation,
                                 final List<String> dependencies,
                                 final List<String> externalServices, final List<String> notes) {
        return new Option(id, label, description, status, gap,
                detail(implementation, dependencies, externalServices, notes), List.of());
    }

    private static ImplementationDetail detail(final String implementation,
                                               final List<String> dependencies, final List<String> externalServices,
                                               final List<String> notes) {
        return new ImplementationDetail(implementation, List.of(), dependencies, externalServices, notes);
    }
}
