import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;

/**
 * zeroServer 模块目录与组件选择只读工具。
 *
 * <p>该工具以 zero-* 模块为中心输出层级、状态、职责、用途和依赖边界提示，帮助新用户按模块理解
 * 当前框架能力。它只读取仓库文件，不修改 POM、公共 API、协议、线程模型或模块依赖方向。</p>
 *
 * @author zn
 */
public final class ZeroModuleCatalog {

    /**
     * 当前模块目录。
     */
    private static final List<ModuleEntry> MODULES = List.of(
            module("zero-parent", "build-governance", "stable", "统一 Maven 父工程配置。",
                    "统一 Java 21、插件、profile 和质量门禁入口。", "不放运行时代码。"),
            module("zero-bom", "build-governance", "stable", "统一依赖版本导出。",
                    "供业务项目或示例统一导入 zeroServer 版本。", "不放业务代码。"),
            module("zero-core", "core-kernel", "stable", "生命周期、配置、ErrorCode 和 SPI 基础。",
                    "所有模块共享的最低依赖核心。", "禁止依赖具体中间件。"),
            module("zero-event", "core-kernel", "stable", "本地事件总线、拦截器和死信基础。",
                    "承载事件驱动开发的本地基础模型。", "禁止直接访问数据库或具体 MQ。"),
            module("zero-protocol", "core-kernel", "stable", "协议注册、编解码 SPI 和二进制缓冲。",
                    "承载协议 frame、payload codec 和 buffer 抽象。", "禁止依赖 Netty、Kafka 等具体中间件。"),
            module("zero-codegen", "tooling", "limited", "协议 DSL 到 DTO、codec、BO、dispatcher 和客户端代码生成。",
                    "支撑 .si 协议驱动业务开发和客户端协议生成。", "生成规则变更属于高风险边界。"),
            module("zero-actor", "core-kernel", "limited", "Actor lane、本地调度和远程网关前置。",
                    "支撑玩家、场景、房间等线程绑定状态修改。", "禁止绑定具体 RPC、MQ 或服务发现实现。"),
            module("zero-room", "business-abstraction", "limited", "本地内存房间生命周期、成员状态、广播与结算最小切片。",
                    "支撑单 JVM 房间原型和 room lane 状态写入。", "不直接依赖具体中间件；生产持久化、匹配、跨服与长稳仍未证明。"),
            module("zero-game", "business-abstraction", "limited", "业务执行域和 Actor 投递网关。",
                    "承载游戏业务上下文和跨 Actor 投递入口。", "业务代码禁止直接创建线程池。"),
            module("zero-player", "business-abstraction", "prototype", "玩家登录、加载、查询和 Repository / Cache 接入原型。",
                    "用于本地 RPG、场景和玩家在线数据原型。", "不承诺完整账号鉴权和断线恢复。"),
            module("zero-scene", "business-abstraction", "prototype", "场景进入、移动、离开和实体列表原型。",
                    "用于场景同步、AOI 前置和实体状态原型。", "正式 AOI、广播和迁移仍需单独设计。"),
            module("zero-logic", "reference", "reference", "本地业务链路夹具和示例承载。",
                    "帮助测试网络、协议、事件和业务 session 闭环。", "不替代正式业务抽象层。"),
            module("zero-net", "network-rpc", "limited", "Netty TCP / UDP / HTTP 最小接入和协议帧桥接。",
                    "支撑 TCP generated 示例和后续生产网络治理。", "连接治理、鉴权、限流仍需确认。"),
            module("zero-rpc-common", "network-rpc", "limited", "RPC 注解、结果和服务契约公共模型。",
                    "用于业务双方共享接口契约。", "禁止依赖具体传输实现。"),
            module("zero-rpc", "network-rpc", "limited", "RPC 调用、代理、路由、本地 transport 和 Actor gateway 桥接。",
                    "支撑本地 RPC、发现中立模型和远程 Actor 投递前置。", "禁止绑定 Kafka 或 Nacos 实现。"),
            module("zero-rpc-kafka", "infrastructure-adapter", "limited", "Kafka RPC adapter 和观测前置。",
                    "显式接入真实 Kafka transport。", "业务层禁止直接依赖 Kafka client。"),
            module("zero-data", "data-cache", "limited", "Repository、对象映射、Envelope 和持久化管理抽象。",
                    "支撑统一数据访问、对象映射和持久化管理。", "禁止绑定具体存储或直接依赖 zero-actor。"),
            module("zero-data-mongo", "infrastructure-adapter", "limited", "MongoDB 数据 adapter。",
                    "承载游戏业务主数据的 MongoDB envelope store。", "不放业务实体规则。"),
            module("zero-data-redis", "infrastructure-adapter", "limited", "Redis 数据与缓存 adapter。",
                    "承载 Redis L2 cache、snapshot、bucket index 和 journal。", "业务层禁止直接拼 Redis key。"),
            module("zero-data-postgresql", "infrastructure-adapter", "limited", "PostgreSQL 数据 adapter。",
                    "承载平台、账号、后台等关系型数据前置。", "源码不得写入默认连接凭据。"),
            module("zero-cache", "data-cache", "limited", "L1/L2 缓存、负缓存、singleflight 和策略抽象。",
                    "支撑自动加载、写回、失效、版本和防击穿前置。", "容量与热 key 策略仍需压测。"),
            module("zero-discovery-nacos", "infrastructure-adapter", "limited", "Nacos 服务发现 adapter 和 RPC metadata 协作。",
                    "显式接入 Nacos 服务发现。", "不得把 Nacos SDK 引入 zero-rpc 或 zero-core。"),
            module("zero-log", "operations", "limited", "统一日志记录、管线、sink 和审计基础。",
                    "支撑运行日志、审计日志和安全日志前置。", "生产字段标准仍需确认。"),
            module("zero-monitor", "operations", "limited", "指标定义、Prometheus 文本导出、Grafana 模板和告警规则。",
                    "支撑指标采集、文本导出和告警前置。", "生产 endpoint 与标签预算仍需确认。"),
            module("zero-gm", "operations", "prototype", "GM DSL、dry-run、执行器和审计 hook 原型。",
                    "支撑 GM 命令原型和审计 hook。", "RBAC、IP 白名单和审批流属于高风险边界。"),
            module("zero-hot-update", "operations", "planned", "热更请求、等级和策略边界。",
                    "承载配置、活动、CGLIB 和 ClassLoader 热更规划。", "核心代码不热更，正式执行需审计闭环。"),
            module("zero-server-starter", "starter", "prototype", "本地无 Docker 默认装配入口。",
                    "支撑本地原型、demo、示例和快速上手。", "禁止默认启用真实 Adapter。"),
            module("zero-server-starter-production", "starter", "limited", "真实 Adapter 显式 opt-in 装配入口。",
                    "支撑 production / external-test adapter 显式装配。", "必须保持缺配置 fail-fast 和诊断脱敏。"));

    private ZeroModuleCatalog() {
    }

    /**
     * 运行模块目录工具。
     *
     * @param args 命令行参数。
     * @throws IOException 文件系统读取失败时抛出。
     */
    public static void main(final String[] args) throws IOException {
        if (hasFlag(args, "--help", "-h")) {
            printHelp();
            return;
        }
        if (hasFlag(args, "--listModules")) {
            printModuleList();
            return;
        }
        if (hasFlag(args, "--listLayers")) {
            printLayerList();
            return;
        }
        String moduleId = optionValue(args, "--describeModule", "--describe-module");
        if (moduleId != null) {
            printModuleDescription(resolveModule(moduleId));
            return;
        }
        CatalogReport report = inspect();
        printReport(report);
        if (report.hasErrors()) {
            System.exit(1);
        }
    }

    private static CatalogReport inspect() {
        CatalogReport report = new CatalogReport();
        if (Files.isRegularFile(Path.of("pom.xml")) && Files.isRegularFile(Path.of("README.md"))) {
            report.pass("repo-root", "Current directory looks like zeroServer repository root.");
        } else {
            report.fail("repo-root", "Run this command from the zeroServer repository root.");
        }
        checkPath(report, "module-map", Path.of("docs", "module-map.md"));
        checkPath(report, "capability-matrix", Path.of("docs", "capability-matrix.zh-CN.md"));
        for (ModuleEntry module : MODULES) {
            report.module(module, Files.isRegularFile(module.pomPath()));
        }
        return report;
    }

    private static void checkPath(final CatalogReport report, final String name, final Path path) {
        if (Files.exists(path)) {
            report.pass(name, path.toString());
        } else {
            report.fail(name, "Missing required path: " + path);
        }
    }

    private static void printReport(final CatalogReport report) {
        System.out.println("zeroServer module catalog");
        System.out.println();
        System.out.println("Repository:");
        for (CheckLine line : report.checks()) {
            System.out.println("[" + line.status().label() + "] " + line.name() + " - " + line.message());
        }
        System.out.println();
        System.out.println("Layers:");
        for (String layer : layers()) {
            System.out.println("[LAYER] id=" + layer + "|modules=" + countLayer(layer));
        }
        System.out.println();
        if (report.hasErrors()) {
            System.out.println("zero-module-catalog=failed"
                    + "|modules=" + MODULES.size()
                    + "|present=" + report.presentModuleCount()
                    + "|errors=" + report.errorCount()
                    + "|warnings=" + report.warningCount());
            return;
        }
        System.out.println("zero-module-catalog=ok"
                + "|modules=" + MODULES.size()
                + "|stable=" + countStatus("stable")
                + "|limited=" + countStatus("limited")
                + "|prototype=" + countStatus("prototype")
                + "|reference=" + countStatus("reference")
                + "|planned=" + countStatus("planned")
                + "|warnings=" + report.warningCount());
        System.out.println();
        System.out.println("Next:");
        System.out.println("  java scripts/ZeroModuleCatalog.java --listModules");
        System.out.println("  java scripts/ZeroModuleCatalog.java --describeModule zero-player");
        System.out.println("  java scripts/NewLocalGame.java --listTemplates");
        System.out.println("  java scripts/ZeroArchitectureGuard.java");
        System.out.println();
        System.out.println("Note: module catalog is read-only and does not change dependency direction.");
    }

    private static void printModuleList() {
        System.out.println("zeroServer module catalog modules");
        for (ModuleEntry module : MODULES) {
            System.out.println("[MODULE] id=" + module.id()
                    + "|layer=" + module.layer()
                    + "|status=" + module.status()
                    + "|pom=" + module.pomPath()
                    + "|present=" + Files.isRegularFile(module.pomPath()));
        }
        System.out.println();
        System.out.println("zero-module-catalog-list=ok|modules=" + MODULES.size()
                + "|requiresConfirmation=true");
    }

    private static void printLayerList() {
        System.out.println("zeroServer module catalog layers");
        for (String layer : layers()) {
            List<String> moduleIds = MODULES.stream()
                    .filter(module -> module.layer().equals(layer))
                    .map(ModuleEntry::id)
                    .toList();
            System.out.println("[LAYER] id=" + layer
                    + "|modules=" + moduleIds.size()
                    + "|moduleIds=" + String.join(",", moduleIds));
        }
        System.out.println();
        System.out.println("zero-module-catalog-layers=ok|layers=" + layers().size()
                + "|modules=" + MODULES.size()
                + "|requiresConfirmation=true");
    }

    private static void printModuleDescription(final ModuleEntry module) {
        System.out.println("zeroServer module catalog module");
        System.out.println("id: " + module.id());
        System.out.println("layer: " + module.layer());
        System.out.println("status: " + module.status());
        System.out.println("pom: " + module.pomPath());
        System.out.println("present: " + Files.isRegularFile(module.pomPath()));
        System.out.println();
        System.out.println("Role:");
        System.out.println(module.role());
        System.out.println();
        System.out.println("Use case:");
        System.out.println(module.useCase());
        System.out.println();
        System.out.println("Boundary:");
        System.out.println(module.boundary());
        System.out.println();
        System.out.println("Recommended commands:");
        System.out.println("- java scripts/ZeroModuleCatalog.java --listModules");
        System.out.println("- java scripts/ZeroGameStackAdvisor.java --recommend \"" + module.id().replace("zero-", "") + "\"");
        System.out.println("- java scripts/ZeroFrameworkReadiness.java");
        System.out.println();
        System.out.println("zero-module-catalog-description=ok|module=" + module.id()
                + "|status=" + module.status()
                + "|present=" + Files.isRegularFile(module.pomPath())
                + "|requiresConfirmation=true");
    }

    private static ModuleEntry module(
            final String id,
            final String layer,
            final String status,
            final String role,
            final String useCase,
            final String boundary) {
        return new ModuleEntry(id, layer, status, role, useCase, boundary, Path.of(id, "pom.xml"));
    }

    private static ModuleEntry resolveModule(final String id) {
        for (ModuleEntry module : MODULES) {
            if (module.id().equalsIgnoreCase(id)) {
                return module;
            }
        }
        System.err.println("Unknown module id: " + id);
        System.err.println("Run `java scripts/ZeroModuleCatalog.java --listModules` to see supported ids.");
        System.exit(1);
        throw new IllegalArgumentException("Unknown module id: " + id);
    }

    private static List<String> layers() {
        return MODULES.stream()
                .map(ModuleEntry::layer)
                .distinct()
                .sorted(Comparator.naturalOrder())
                .toList();
    }

    private static long countLayer(final String layer) {
        return MODULES.stream().filter(module -> module.layer().equals(layer)).count();
    }

    private static long countStatus(final String status) {
        return MODULES.stream().filter(module -> module.status().equals(status)).count();
    }

    private static boolean hasFlag(final String[] args, final String... flags) {
        for (String arg : args) {
            for (String flag : flags) {
                if (flag.equalsIgnoreCase(arg)) {
                    return true;
                }
            }
        }
        return false;
    }

    private static String optionValue(final String[] args, final String... names) {
        for (int index = 0; index < args.length; index++) {
            for (String name : names) {
                if (name.equalsIgnoreCase(args[index])) {
                    if (index + 1 >= args.length || args[index + 1].startsWith("--")) {
                        failOption("Missing value for " + args[index] + ".");
                    }
                    return args[index + 1];
                }
            }
        }
        return null;
    }

    private static void failOption(final String message) {
        System.err.println(message);
        System.err.println("Run `java scripts/ZeroModuleCatalog.java --help` for usage.");
        System.exit(1);
    }

    private static void printHelp() {
        System.out.println("zeroServer module catalog");
        System.out.println();
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroModuleCatalog.java");
        System.out.println("  java scripts/ZeroModuleCatalog.java --listModules");
        System.out.println("  java scripts/ZeroModuleCatalog.java --listLayers");
        System.out.println("  java scripts/ZeroModuleCatalog.java --describeModule zero-player");
        System.out.println("  java scripts/ZeroModuleCatalog.java --help");
        System.out.println();
        System.out.println("This tool is read-only. It does not create modules or change dependencies.");
    }

    /**
     * 模块目录项。
     *
     * @param id 模块标识。
     * @param layer 所属层级。
     * @param status 当前状态。
     * @param role 模块职责。
     * @param useCase 适合用途。
     * @param boundary 边界提示。
     * @param pomPath 模块 POM 路径。
     */
    private record ModuleEntry(
            String id,
            String layer,
            String status,
            String role,
            String useCase,
            String boundary,
            Path pomPath) {
    }

    /**
     * 基础检查状态。
     */
    private enum CheckStatus {

        /**
         * 检查通过。
         */
        PASS("PASS"),

        /**
         * 检查失败。
         */
        FAIL("FAIL");

        /**
         * 输出标签。
         */
        private final String label;

        CheckStatus(final String label) {
            this.label = label;
        }

        private String label() {
            return label;
        }
    }

    /**
     * 基础检查行。
     *
     * @param status 状态。
     * @param name 名称。
     * @param message 说明。
     */
    private record CheckLine(CheckStatus status, String name, String message) {
    }

    /**
     * 模块检查行。
     *
     * @param module 模块。
     * @param present POM 是否存在。
     */
    private record ModuleLine(ModuleEntry module, boolean present) {
    }

    /**
     * 模块目录报告。
     */
    private static final class CatalogReport {

        /**
         * 基础检查结果。
         */
        private final List<CheckLine> checks = new ArrayList<>();

        /**
         * 模块检查结果。
         */
        private final List<ModuleLine> modules = new ArrayList<>();

        private void pass(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.PASS, name, message));
        }

        private void fail(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.FAIL, name, message));
        }

        private void module(final ModuleEntry module, final boolean present) {
            modules.add(new ModuleLine(module, present));
        }

        private List<CheckLine> checks() {
            return List.copyOf(checks);
        }

        private boolean hasErrors() {
            return checks.stream().anyMatch(line -> line.status() == CheckStatus.FAIL)
                    || modules.stream().anyMatch(line -> !line.present());
        }

        private long presentModuleCount() {
            return modules.stream().filter(ModuleLine::present).count();
        }

        private long errorCount() {
            return checks.stream().filter(line -> line.status() == CheckStatus.FAIL).count()
                    + modules.stream().filter(line -> !line.present()).count();
        }

        private long warningCount() {
            return 0;
        }
    }
}
