package group.zn.zero.wizard;

import java.util.ArrayList;
import java.util.List;

import static group.zn.zero.wizard.WizardModels.*;

/** Explicit configuration drafts. Runtime keys and application binding proposals remain distinguishable. */
final class WizardConfigurationCatalog {
    private WizardConfigurationCatalog() { }

    /** Enriches immutable schema metadata without reading credentials or changing runtime configuration. */
    static Question enrich(final Question question) {
        List<Option> options = question.options().stream().map(option -> {
            List<ConfigurationSpec> specs = specs(question.id(), option.id());
            var detail = detail(option.detail(), specs, variants(question.id(), option, specs));
            return new Option(option.id(), option.label(), option.description(), option.status(), option.gap(),
                    detail, option.values());
        }).toList();
        return new Question(question.id(), question.label(), question.description(), question.required(),
                question.dependsOn(), question.module(), detail(question.detail(), List.of(), List.of()), options);
    }

    private static ImplementationDetail detail(final ImplementationDetail base, final List<ConfigurationSpec> specs,
                                                final List<ImplementationVariant> variants) {
        List<DependencySpec> dependencies = base.dependencies().stream().map(module -> new DependencySpec(
                module, module, module.startsWith("zero-data-") ? "adapter" : "module", true,
                specs.stream().filter(spec -> related(module, spec.key())).map(ConfigurationSpec::key).toList(),
                "所需依赖；装配状态见计划页待补全能力表")).toList();
        return new ImplementationDetail(base.implementation(), specs.stream().map(ConfigurationSpec::key).toList(),
                base.dependencies(), base.externalServices(), base.notes(), specs, dependencies,
                variants.stream().map(variant -> new ImplementationVariant(variant.id(), variant.label(),
                        variant.scope(), variant.implementation(), variant.configuration(), dependencies,
                        variant.status(), variant.gap())).toList());
    }

    private static boolean related(final String module, final String key) {
        if (module.contains("postgresql")) return key.startsWith("zero.postgresql.");
        if (module.contains("mongo")) return key.startsWith("zero.mongo.");
        if (module.contains("redis")) return key.startsWith("zero.redis.");
        if (module.startsWith("zero-rpc")) return key.startsWith("RpcCallOptions.") || key.startsWith("KafkaRpcSettings.") || key.startsWith("draft.rpc.");
        if (module.startsWith("zero-discovery")) return key.startsWith("zero.discovery.") || key.equals("draft.serverId");
        if (module.contains("hot-update") || module.contains("starter")) return key.equals("zero.config.file") || key.startsWith("zero.config.hot-reload.") || key.startsWith("ConfigTableDefinition.");
        if (module.equals("zero-net")) return key.startsWith("ServerOptions.") || key.startsWith("ProductionNetworkConfig.");
        return key.startsWith("draft.");
    }

    private static List<ConfigurationSpec> specs(final String question, final String option) {
        if (option.equals("none")) return List.of();
        return switch (question) {
            case "configuration" -> configuration(option);
            case "storage" -> database(option);
            case "cache" -> option.equals("redis") ? database("redis") : List.of(
                    input("draft.cache.capacity", "缓存容量预算", "integer", "", true, "应用策略草案", "<按对象规模设置>", "<压测后设置>", false, "不是统一运行时属性；由应用缓存实现绑定"));
            case "hot-update" -> hotUpdate(option);
            case "transport" -> List.of(
                    input("ServerOptions.host", "监听地址", "string", "", true, "API 参数", "127.0.0.1", "<监听网卡地址>", false, "ServerOptions 构造参数；需显式绑定"),
                    input("ServerOptions.port", "监听端口", "integer:0..65535", "", true, "API 参数", "18080", "<服务分配端口>", false, "ServerOptions 构造参数；传输实现需显式装配"));
            case "communication-governance" -> governance(option);
            case "architecture" -> option.equals("single") ? List.of() : option.equals("kubernetes")
                    ? List.of(input("draft.deployment.namespace", "部署命名空间", "string", "", true, "Kubernetes 规划输入", "zero-dev", "<生产命名空间>", false, "通过 Helm values 显式设置；不是 Nacos namespace"),
                    input("draft.deployment.image", "服务镜像", "image-reference", "", true, "Kubernetes 规划输入", "<开发镜像>", "<已验证镜像 digest>", false, "生成 Dockerfile/Helm；镜像构建与集群运行需另外验证"))
                    : cluster(option.equals("cluster"));
            case "protocol" -> List.of(input("draft.protocol.schemaPath", "协议源文件", "path", "", true, "构建草案",
                    option.equals("binary-dsl") ? "protocol/game.si" : option.equals("protobuf") ? "src/main/proto/game.proto" : "<JSON codec/handler 定义>",
                    "<版本化协议源>", false, option.equals("binary-dsl") ? "作为生成器输入；不作为服务启动属性" : "local 模板已生成协议映射；扩展协议时同步 DTO/handler 并运行测试"));
            case "login" -> login(option);
            case "gm" -> gm(option);
            case "observability" -> option.equals("basic") ? List.of() : List.of(input(
                    option.equals("trace") ? "draft.tracing.exporterEndpoint" : "draft.monitor.endpoint",
                    option.equals("trace") ? "Tracing exporter 地址" : "监控接入地址", "url", "", true, "部署草案",
                    "<本地接入地址>", "<生产平台地址>", false, "已生成 Trace/监控适配契约；OTLP transport 和业务埋点由应用显式绑定"));
            default -> List.of();
        };
    }

    private static List<ConfigurationSpec> configuration(final String option) {
        if (option.equals("remote")) return List.of(
                input("draft.configuration.provider", "远程配置实现", "string", "", true, "配置中心规划", "<开发 provider>", "<经过验证的 provider>", false, "绑定 RemoteConfigProvider 与失败策略；不等同于 Nacos 服务发现"),
                input("draft.configuration.endpoint", "配置中心地址", "url", "", true, "配置中心规划", "<本地配置中心>", "<生产配置中心>", false, "需实现版本、故障策略、鉴权和生命周期；不会创建客户端"));
        return List.of(
                    input("zero.config.file", "配置文件", "path", "", option.equals("file"), "系统属性 / ZERO_CONFIG_FILE", "config/application.properties", "${ZERO_CONFIG_FILE}", false, "ZeroConfigLoader.loadStandard：properties 文件；缺省不加载文件。文件值优先于系统属性和环境变量，不支持反向覆盖"),
                    input("draft.environment", "部署环境", "enum:development|production", "development", true, "部署草案", "development", "production", false, "环境标记由应用绑定；框架没有统一环境属性"),
                    input("draft.serverId", "服务器 ID", "string", "", true, "部署草案", "local-1", "<唯一节点 ID>", false, "由应用绑定节点身份；不能直接作为框架配置读取"));
    }

    private static List<ConfigurationSpec> login(final String option) {
        return switch (option) {
            case "local-demo" -> List.of();
            case "anonymous" -> List.of(input("draft.identity.anonymousSessionTtl", "匿名会话有效期", "duration", "", true, "应用会话策略草案", "<短期测试会话>", "<业务允许的有效期>", false, "需绑定 session 生命周期；不提供正式账户身份"));
            case "oauth" -> List.of(
                    input("draft.identity.oidcIssuer", "OIDC issuer", "url", "", true, "OIDC adapter 规划", "<开发身份服务>", "<受信 issuer>", false, "OidcAdapter 校验 claims/state；应用绑定受信 token verifier、HTTP 和密钥"),
                    input("draft.identity.oidcClientId", "OIDC client ID", "string", "", true, "OIDC adapter 规划", "<测试 client>", "<生产 client>", false, "需注册回调并实现 token exchange；不会自动发起登录"));
            default -> List.of(input("draft.identity.tokenVerifier", "Token 验证实现", "string", "", true, "应用验证器草案", "<测试验证器>", "<签名 / 有效期 / audience 验证器>", false, "由应用显式提供；不得默认信任传入 token"));
        };
    }

    private static List<ConfigurationSpec> gm(final String option) {
        return List.of(
                input("draft.gm.authorization", "授权和审计策略", "string", "", true, "应用策略草案", "<测试身份>", "<RBAC / IP / 审批 / 审计>", false, "不提供默认放行策略；需平台接入"),
                input(option.equals("rest") ? "draft.gm.httpEndpoint" : "draft.gm.rpcService",
                        option.equals("rest") ? "GM HTTP 入口" : "GM RPC 服务", "string", "", true, "应用入口草案",
                        option.equals("rest") ? "http://127.0.0.1:18081/gm" : "gm-dev",
                        option.equals("rest") ? "<受控 GM 网关地址>" : "<内部 GM 服务名>", false,
                        option.equals("rest") ? "REST adapter 需显式绑定 HTTP 服务与可信身份；不会创建监听器" : "需显式注册 RPC 命令处理器并验证服务身份"));
    }

    private static List<ConfigurationSpec> governance(final String option) {
        if (option.equals("basic")) return List.of(
                    input("ProductionNetworkConfig.handshakeTimeout", "握手超时", "duration", "PT5S", true, "API 参数", "PT5S", "<按连接预算设置>", false, "zero-net 生命周期参数；仅对显式生产网络装配生效"),
                    input("ProductionNetworkConfig.maxInboundFrames", "单连接在途帧上限", "positive-integer", "1024", true, "API 参数", "1024", "<压测后设置>", false, "不是全局连接上限；RPC 超时与幂等由应用另行定义"));
        List<ConfigurationSpec> result = new ArrayList<>(List.of(
                input("RpcCallOptions.timeoutMillis", "RPC 调用超时", "non-negative-integer (ms)", "0", false, "单次调用 API 参数", "3000", "<按调用链预算设置>", false, "0 使用方法默认超时；不自动重试或保证幂等"),
                input("RpcCallOptions.replyTopic", "RPC 响应 topic", "string", "local-reply", true, "单次调用 API 参数", "local-reply", "<当前调用节点的响应 topic>", false, "需与 transport 订阅一致；集群不可共用本地演示值"),
                input("draft.rpc.idempotency", "业务幂等策略", "string", "", true, "应用策略草案", "<测试请求去重>", "<幂等键 / 保存期限 / 重复响应>", false, "由业务处理器显式实现；不是 RPC 自动重试开关")));
        if (option.equals("cluster")) result.addAll(cluster(true));
        return List.copyOf(result);
    }

    private static List<ConfigurationSpec> cluster(final boolean discovery) {
        List<ConfigurationSpec> result = new ArrayList<>(List.of(
                    input("draft.serverId", "服务器 ID", "string", "", true, "部署草案", "local-1", "<唯一节点 ID>", false, "需应用绑定服务发现、RPC 和 ownership 身份"),
                input("KafkaRpcSettings.bootstrapServers", "Kafka 地址", "host:port[]", "", true, "Kafka adapter API 参数", "127.0.0.1:9092", "<集群地址>", false, "需显式创建 transport；认证与 TLS 通过客户端属性注入"),
                input("KafkaRpcSettings.consumerGroupId", "RPC 消费组", "string", "<随机生成>", true, "Kafka adapter API 参数", "zero-dev-service", "<服务副本的消费组>", false, "需按消费拓扑分配；不是节点 ID，错误共用会改变请求分配")));
        if (discovery) result.addAll(List.of(
                input("zero.discovery.nacos.server-addr", "Nacos 地址", "host:port[]", "", true, "ZeroConfig / NacosDiscoverySettings", "127.0.0.1:8848", "${ZERO_NACOS_SERVER_ADDR}", false, "显式安装 Nacos 服务发现 adapter 后读取；不是远程配置中心"),
                input("zero.discovery.nacos.namespace", "服务发现命名空间", "string", "public", true, "ZeroConfig / NacosDiscoverySettings", "public", "<生产隔离命名空间>", false, "需在目标 Nacos 中建立并匹配服务发现范围"),
                input("zero.discovery.nacos.username", "Nacos 账户", "string", "", false, "ZeroConfig / NacosDiscoverySettings", "${ZERO_NACOS_USERNAME}", "${ZERO_NACOS_USERNAME}", false, "按部署认证方式注入；也可使用 access-key/secret-key"),
                input("zero.discovery.nacos.password", "Nacos 密码", "secret", "", false, "ZeroConfig / NacosDiscoverySettings", "${ZERO_NACOS_PASSWORD}", "${ZERO_NACOS_PASSWORD}", true, "与账户成对注入；不使用默认凭证")));
        return List.copyOf(result);
    }

    private static List<ConfigurationSpec> database(final String option) {
        return switch (option) {
            case "postgresql" -> List.of(
                    input("zero.postgresql.url", "JDBC 地址（含数据库名）", "jdbc-url", "", true, "系统属性 / ZERO_POSTGRESQL_URL", "jdbc:postgresql://127.0.0.1:5432/zero_dev", "${ZERO_POSTGRESQL_URL}", false, "PostgresqlDriverSettings；连接 URL 不应嵌入密码"),
                    input("zero.postgresql.username", "数据库账户", "string", "", true, "系统属性 / ZERO_POSTGRES_USER", "zero_dev", "${ZERO_POSTGRES_USER}", false, "PostgresqlDriverSettings；生产使用最小权限账户"),
                    input("zero.postgresql.password", "数据库密码", "secret", "", true, "系统属性 / ZERO_POSTGRES_PASSWORD", "${ZERO_POSTGRES_PASSWORD}", "${ZERO_POSTGRES_PASSWORD}", true, "仅保留引用，不保存实际凭证"),
                    input("zero.postgresql.table", "通用对象表", "identifier", "zero_data_object", false, "系统属性 / ZERO_POSTGRESQL_TABLE", "zero_data_object", "zero_data_object", false, "PostgresqlDriverSettings；业务 schema 与索引需另行定义"));
            case "mongo" -> List.of(
                    input("zero.mongo.uri", "MongoDB 连接串", "uri", "mongodb://127.0.0.1:27017", true, "系统属性 / ZERO_MONGO_URI", "mongodb://127.0.0.1:27017", "${ZERO_MONGO_URI}", true, "MongoDriverSettings；生产连接串可能包含凭证"),
                    input("zero.mongo.database", "数据库名称", "string", "zero_test", true, "系统属性 / ZERO_MONGO_DATABASE", "zero_dev", "${ZERO_MONGO_DATABASE}", false, "MongoDriverSettings；生产数据库必须显式指定"));
            case "redis" -> List.of(input("zero.redis.uri", "Redis 地址 / 数据库", "uri", "redis://127.0.0.1:6379/0", true, "系统属性 / ZERO_REDIS_URI", "redis://127.0.0.1:6379/0", "${ZERO_REDIS_URI}", true, "RedisDriverSettings；URI 的路径指定数据库，生产连接串可能包含凭证"));
            default -> List.of();
        };
    }

    private static List<ConfigurationSpec> hotUpdate(final String option) {
        if (!option.equals("config") && !option.equals("config-watch")) return plannedHotUpdate(option);
        boolean watching = option.equals("config-watch");
        List<ConfigurationSpec> result = new ArrayList<>(List.of(
                input("zero.config.hot-reload.enabled", "启用配置热重载", "boolean", "false", true, "Starter / 本地进程", "true", "<显式审批后启用>", false, "ZeroRuntimeConfigKeys；仍需授权器和表定义"),
                input("zero.config.hot-reload.watch-enabled", "监听本地 CSV", "boolean", "false", false, "Starter / 本地进程", Boolean.toString(watching), Boolean.toString(watching), false, "关闭时使用显式异步 reload；不支持集群同步"),
                input("zero.config.hot-reload.operator", "审计操作者", "string", "local-config", true, "Starter / 本地进程", "local-config", "<受信服务身份>", false, "自动监听和初次加载的审计身份；不能替代授权器"),
                input("ConfigTableDefinition.source", "CSV 文件源", "path", "", true, "应用 API 绑定 / 单表", "config/game.csv", "<受控 CSV 路径>", false, "应用注册表定义、decoder、validator 和 ConfigReloadAuthorizer；非启动属性")));
        if (watching) result.add(input("zero.config.hot-reload.debounce-ms", "文件事件去抖", "positive-integer (ms)", "500", false, "Starter / watcher", "500", "500", false, "ZeroRuntimeConfigKeys；必须大于零"));
        result.add(input("zero.config.hot-reload.stop-timeout-ms", "停止等待时间", "positive-integer (ms)", "3000", false, "Starter / 本地进程", "3000", "3000", false, "受管 watcher 停止预算；必须大于零"));
        return List.copyOf(result);
    }

    private static List<ConfigurationSpec> plannedHotUpdate(final String option) {
        return switch (option) {
            case "config-cluster" -> List.of(
                    input("draft.hotUpdate.targetNodes", "目标节点集合", "string[]", "", true, "集群配置规划", "<测试节点集合>", "<审批后的灰度节点集合>", false, "DefaultClusterConfigCoordinator 提供 prepare/apply/rollback；应用绑定有界节点 transport"),
                    input("draft.hotUpdate.configVersion", "配置版本", "string", "", true, "集群配置规划", "dev-v1", "<不可变版本 / 校验摘要>", false, "发布请求使用不可变版本；持久历史和分区策略由应用负责，不是启动属性"));
            case "activity" -> List.of(
                    input("draft.hotUpdate.activityArtifact", "活动插件制品", "path", "", true, "ClassLoader 插件规划", "plugins/activity-dev.jar", "<审核后的插件制品>", false, "ClassLoaderActivityPluginLoader 提供加载/替换/关闭；制品信任策略由应用绑定"),
                    input("draft.hotUpdate.activityVersion", "活动版本", "string", "", true, "ClassLoader 插件规划", "dev-v1", "<发布版本 / 回退版本>", false, "显式加载器支持替换与失败补偿；不会仅因配置此路径而加载代码"));
            default -> List.of(
                    input("draft.hotUpdate.targetClass", "修复目标类", "qualified-class-name", "", true, "CGLIB 修复规划", "<受管 service/handler>", "<审批后的代理目标>", false, "ManagedCglibPatchService 编排受管方法修复；排除核心代码和字段结构变化"),
                    input("draft.hotUpdate.backupDirectory", "原始 class 备份目录", "path", "", true, "CGLIB 修复规划", "backup/patches", "<受控备份存储>", false, "显式绑定 patch engine、备份、审批与审计；配置路径本身不会替换 class"));
        };
    }

    private static List<ImplementationVariant> variants(final String question, final Option option,
                                                        final List<ConfigurationSpec> specs) {
        if (option.id().equals("none")) return List.of();
        String scope = question.equals("hot-update")
                ? switch (option.id()) { case "config", "config-watch" -> "本地进程 / 单张 CSV 表";
                    case "config-cluster" -> "多节点配置版本"; case "activity" -> "活动插件";
                    default -> "代理 service/handler 方法；排除字段结构和核心代码"; }
                : question + " / " + option.label();
        return List.of(new ImplementationVariant(option.id(), option.label(), scope, option.detail().implementation(),
                specs, List.of(), option.status(), option.gap()));
    }

    private static ConfigurationSpec input(final String key, final String label, final String type,
            final String defaultValue, final boolean required, final String scope, final String development,
            final String production, final boolean sensitive, final String description) {
        return new ConfigurationSpec(key, label, type, defaultValue, required, scope, development, production, sensitive, description);
    }
}
