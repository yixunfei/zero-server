import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * zeroServer 脚手架晋升计划草案生成工具。
 *
 * <p>该工具使用 Java 21 source-file 模式运行，读取 `NewLocalGame` 生成项目的
 * `zero-scaffold.json`，输出可复制到任务目录的 REQUIREMENTS / PLAN / RISK / VERIFY 草案。
 * 它只生成文本建议，不创建正式模块，不修改公共 API，也不替代高风险确认。</p>
 *
 * @author zn
 */
public final class PlanScaffoldPromotion {

    /**
     * 默认项目目录。
     */
    private static final Path DEFAULT_PROJECT_DIR = Path.of(".");

    /**
     * manifest 文件名。
     */
    private static final String MANIFEST_FILE = "zero-scaffold.json";

    /**
     * JSON 字符串字段匹配器。
     */
    private static final Pattern STRING_FIELD_PATTERN = Pattern.compile(
            "\"([A-Za-z0-9_]+)\"\\s*:\\s*\"((?:\\\\.|[^\"\\\\])*)\"");

    private PlanScaffoldPromotion() {
    }

    /**
     * 输出脚手架晋升任务草案。
     *
     * @param args 命令行参数；支持 {@code --projectDir}、{@code --taskName} 和 {@code --help}。
     * @throws IOException 读取 manifest 失败时抛出。
     */
    public static void main(final String[] args) throws IOException {
        if (hasFlag(args, "--help", "-h")) {
            printHelp();
            return;
        }
        Options options = Options.parse(args);
        Path projectDir = options.projectDir().toAbsolutePath().normalize();
        Manifest manifest = Manifest.read(projectDir.resolve(MANIFEST_FILE));
        TemplateProfile profile = TemplateProfile.resolve(manifest.template());
        String taskName = options.taskName().isBlank()
                ? defaultTaskName(manifest.template())
                : options.taskName();

        printPromotionPlan(projectDir, manifest, profile, taskName);
        System.out.println("zero-scaffold-promotion-plan=ok"
                + "|template=" + manifest.template()
                + "|project=" + manifest.projectName()
                + "|task=" + taskName
                + "|requiresConfirmation=true");
    }

    private static void printPromotionPlan(
            final Path projectDir,
            final Manifest manifest,
            final TemplateProfile profile,
            final String taskName) {
        System.out.println("# Scaffold Promotion Plan");
        System.out.println();
        System.out.println("- Project: `" + manifest.projectName() + "`");
        System.out.println("- Template: `" + manifest.template() + "`");
        System.out.println("- Candidate modules: `" + String.join("`, `", profile.modules()) + "`");
        System.out.println("- Source project: `" + projectDir + "`");
        System.out.println("- Protocol file: `" + manifest.protocolFile() + "`");
        System.out.println("- Local summary prefix: `" + manifest.summaryPrefix() + "`");
        System.out.println("- Suggested task directory: `tasks/active/" + taskName + "`");
        System.out.println();
        System.out.println("> This is a planning draft. Do not implement high-risk public API, thread model,");
        System.out.println("> protocol, storage, permission or module dependency changes before user confirmation.");
        System.out.println();
        printRequirements(manifest, profile);
        printPlan(manifest, profile);
        printRisk(manifest, profile);
        printVerify(manifest, profile);
    }

    private static void printRequirements(final Manifest manifest, final TemplateProfile profile) {
        System.out.println("## REQUIREMENTS.md Draft");
        System.out.println();
        System.out.println("### 需求理解");
        System.out.println();
        System.out.println("将 `" + manifest.template() + "` 本地脚手架从玩法原型推进到正式框架模块设计。");
        System.out.println("当前本地原型已通过 `" + manifest.summaryPrefix() + "` smoke 摘要验证，但仍不是生产能力。");
        System.out.println();
        System.out.println("### 目标");
        for (String goal : profile.goals()) {
            System.out.println("- " + goal);
        }
        System.out.println();
        System.out.println("### 范围");
        System.out.println("- 候选模块：" + String.join(", ", profile.modules()) + "。");
        System.out.println("- 协议入口：`" + manifest.protocolFile() + "`。");
        System.out.println("- 必须保留 local/prototype 与正式模块的边界。");
        System.out.println();
        System.out.println("### 非目标");
        System.out.println("- 不直接把脚手架实现作为生产承诺。");
        System.out.println("- 不在未确认前修改公共 API、协议格式、线程模型、存储格式或权限模型。");
        System.out.println("- 不默认连接外部中间件或 production profile。");
        System.out.println();
        System.out.println("### 已确认信息");
        System.out.println("- 生成项目：`" + manifest.projectName() + "`。");
        System.out.println("- 生产缺口：" + manifest.productionGap() + "。");
        System.out.println();
    }

    private static void printPlan(final Manifest manifest, final TemplateProfile profile) {
        System.out.println("## PLAN.md Draft");
        System.out.println();
        int step = 1;
        for (String design : profile.designQuestions()) {
            System.out.println(step++ + ". 设计确认：" + design + "。");
        }
        System.out.println(step++ + ". 定义 ErrorCode、日志字段、指标名称和 TraceId 传递要求。");
        System.out.println(step++ + ". 明确 Actor lane / 执行域 / 阻塞边界。");
        System.out.println(step++ + ". 明确 Repository / Cache / 降级策略。");
        System.out.println(step++ + ". 编写 focused test 覆盖正常路径、异常路径和线程归属。");
        System.out.println(step++ + ". 同步更新 `docs/module-map.md`、能力矩阵、专题文档和 CHANGELOG。");
        System.out.println();
        System.out.println("预计产物：");
        System.out.println("- 正式模块设计说明。");
        System.out.println("- focused test。");
        System.out.println("- 文档和迁移说明。");
        System.out.println("- 明确不兼容变更和高风险确认记录。");
        System.out.println();
        System.out.println("参考本地验证入口：`java scripts/RunLocalScaffold.java --projectDir <project-dir>`。");
        System.out.println();
    }

    private static void printRisk(final Manifest manifest, final TemplateProfile profile) {
        System.out.println("## RISK.md Draft");
        System.out.println();
        System.out.println("### 高风险项");
        System.out.println();
        for (String risk : profile.risks()) {
            System.out.println("- " + risk);
        }
        System.out.println("- 公共 API、SPI、注解、协议 DSL 或 codegen 规则变化。");
        System.out.println("- 线程模型、Actor lane、执行域或队列背压变化。");
        System.out.println("- 存储格式、cache key、脏数据追踪或持久化流程变化。");
        System.out.println("- GM、RBAC、IP 白名单、审批流或审计字段变化。");
        System.out.println();
        System.out.println("### 推荐处理");
        System.out.println();
        System.out.println("- 暂停实现，先确认 API / 线程 / 协议 / 存储 / 权限边界。");
        System.out.println("- 如涉及模块依赖方向，先更新并评审 `docs/module-map.md`。");
        System.out.println("- 生产缺口必须逐项建立验证证据：" + manifest.productionGap() + "。");
        System.out.println();
    }

    private static void printVerify(final Manifest manifest, final TemplateProfile profile) {
        System.out.println("## VERIFY.md Draft");
        System.out.println();
        System.out.println("### 自动验证");
        System.out.println();
        System.out.println("- [ ] `mvn -q -DskipTests install`");
        System.out.println("- [ ] `java scripts/RunLocalScaffold.java --projectDir <project-dir>`");
        for (String verification : profile.verificationFocus()) {
            System.out.println("- [ ] " + verification);
        }
        System.out.println("- [ ] focused test 覆盖 ErrorCode、日志、指标和 TraceId。");
        System.out.println("- [ ] 如接入真实中间件，运行对应 external-tests。");
        System.out.println();
        System.out.println("### 未验证项");
        System.out.println();
        System.out.println("- 不把 `" + manifest.summaryPrefix() + "` 本地摘要当作生产证明。");
        System.out.println("- 不把脚手架内存实现当作容量或长稳证明。");
        System.out.println();
    }

    private static String defaultTaskName(final String template) {
        return LocalDate.now().format(DateTimeFormatter.BASIC_ISO_DATE)
                + "-promote-" + template.toLowerCase(Locale.ROOT);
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

    private static Map<String, String> parseStringFields(final String text) {
        Map<String, String> result = new LinkedHashMap<>();
        Matcher matcher = STRING_FIELD_PATTERN.matcher(text);
        while (matcher.find()) {
            result.put(matcher.group(1), unescapeJsonString(matcher.group(2)));
        }
        return result;
    }

    private static String unescapeJsonString(final String value) {
        StringBuilder builder = new StringBuilder(value.length());
        for (int index = 0; index < value.length(); index++) {
            char current = value.charAt(index);
            if (current != '\\' || index + 1 >= value.length()) {
                builder.append(current);
                continue;
            }
            char escaped = value.charAt(++index);
            switch (escaped) {
                case '"' -> builder.append('"');
                case '\\' -> builder.append('\\');
                case '/' -> builder.append('/');
                case 'b' -> builder.append('\b');
                case 'f' -> builder.append('\f');
                case 'n' -> builder.append('\n');
                case 'r' -> builder.append('\r');
                case 't' -> builder.append('\t');
                case 'u' -> {
                    if (index + 4 >= value.length()) {
                        builder.append("\\u");
                    } else {
                        String hex = value.substring(index + 1, index + 5);
                        try {
                            builder.append((char) Integer.parseInt(hex, 16));
                            index += 4;
                        } catch (NumberFormatException ex) {
                            builder.append("\\u").append(hex);
                            index += 4;
                        }
                    }
                }
                default -> builder.append(escaped);
            }
        }
        return builder.toString();
    }

    private static void printHelp() {
        System.out.println("zeroServer scaffold promotion planner");
        System.out.println();
        System.out.println("Usage:");
        System.out.println("  java scripts/PlanScaffoldPromotion.java --projectDir target/my-game");
        System.out.println("  java scripts/PlanScaffoldPromotion.java --projectDir target/my-game --taskName 20260709-promote-room");
        System.out.println();
        System.out.println("Options:");
        System.out.println("  --projectDir <path>   Generated scaffold directory. Default: current directory.");
        System.out.println("  --taskName <name>     Suggested task directory name.");
        System.out.println("  --help, -h            Print this help.");
        System.out.println();
        System.out.println("This tool prints a planning draft only. It does not create modules or tasks.");
    }

    /**
     * 命令行参数。
     *
     * @param projectDir 生成项目目录。
     * @param taskName 建议任务名。
     */
    private record Options(Path projectDir, String taskName) {

        private static Options parse(final String[] args) {
            Path projectDir = DEFAULT_PROJECT_DIR;
            String taskName = "";
            for (int index = 0; index < args.length; index++) {
                String key = args[index];
                if (!key.startsWith("--")) {
                    throw new IllegalArgumentException("unsupported argument: " + key);
                }
                if (!"--projectDir".equalsIgnoreCase(key)
                        && !"--project-dir".equalsIgnoreCase(key)
                        && !"--taskName".equalsIgnoreCase(key)
                        && !"--task-name".equalsIgnoreCase(key)) {
                    throw new IllegalArgumentException("unsupported argument: " + key);
                }
                if (index + 1 >= args.length || args[index + 1].startsWith("--")) {
                    throw new IllegalArgumentException("missing value for argument: " + key);
                }
                String value = args[++index];
                if ("--projectDir".equalsIgnoreCase(key) || "--project-dir".equalsIgnoreCase(key)) {
                    projectDir = Path.of(value);
                } else {
                    taskName = value;
                }
            }
            return new Options(projectDir, taskName);
        }
    }

    /**
     * 脚手架 manifest 信息。
     *
     * @param projectName 项目名。
     * @param template 模板名。
     * @param useCase 使用场景。
     * @param protocolFile 协议文件。
     * @param summaryPrefix 本地运行摘要前缀。
     * @param productionGap 生产缺口。
     */
    private record Manifest(
            String projectName,
            String template,
            String useCase,
            String protocolFile,
            String summaryPrefix,
            String productionGap) {

        private static Manifest read(final Path manifest) throws IOException {
            if (!Files.isRegularFile(manifest)) {
                throw new IllegalStateException("zero-scaffold.json not found: " + manifest);
            }
            Map<String, String> fields = parseStringFields(Files.readString(manifest, StandardCharsets.UTF_8));
            return new Manifest(
                    required(fields, "projectName", manifest),
                    required(fields, "template", manifest),
                    required(fields, "useCase", manifest),
                    required(fields, "protocolFile", manifest),
                    required(fields, "summaryPrefix", manifest),
                    required(fields, "productionGap", manifest));
        }

        private static String required(final Map<String, String> fields, final String name, final Path manifest) {
            String value = fields.getOrDefault(name, "");
            if (value.isBlank()) {
                throw new IllegalStateException(manifest + " missing required string field: " + name);
            }
            return value;
        }
    }

    /**
     * 模板晋升画像。
     *
     * @param template 模板名。
     * @param modules 候选模块。
     * @param goals 目标。
     * @param designQuestions 设计问题。
     * @param risks 风险。
     * @param verificationFocus 验证重点。
     */
    private record TemplateProfile(
            String template,
            List<String> modules,
            List<String> goals,
            List<String> designQuestions,
            List<String> risks,
            List<String> verificationFocus) {

        private static TemplateProfile resolve(final String template) {
            for (TemplateProfile profile : profiles()) {
                if (profile.template().equalsIgnoreCase(template)) {
                    return profile;
                }
            }
            throw new IllegalArgumentException("unsupported template: " + template);
        }

        private static List<TemplateProfile> profiles() {
            return List.of(
                    new TemplateProfile(
                            "local",
                            List.of("zero-player", "zero-scene"),
                            List.of("确认玩家登录、在线状态、场景生命周期的正式边界。", "补齐断线重连和持久化策略设计。"),
                            List.of("账号鉴权与渠道登录模型", "玩家在线状态和离线恢复模型", "场景进入 / 移动 / 离开 API"),
                            List.of("玩家状态持久化可能影响存储格式和缓存策略。", "在线状态和断线恢复会影响线程归属和一致性。"),
                            List.of("登录 / 加载 / 移动 / 离线恢复 focused test。")),
                    new TemplateProfile(
                            "room",
                            List.of("zero-room", "zero-matchmaking"),
                            List.of("定义房间生命周期、匹配和结算边界。", "明确房间广播和跨服路由语义。"),
                            List.of("房间创建 / 加入 / 准备 / 开始 / 结算模型", "房主迁移和断线恢复策略", "房间广播顺序和跨服房间路由"),
                            List.of("房间公共 API 和广播语义属于高风险。", "跨服房间会影响 RPC、发现和 Actor 路由。"),
                            List.of("多房间并发、断线恢复、广播顺序和结算幂等测试。")),
                    new TemplateProfile(
                            "scene-sync",
                            List.of("zero-aoi", "zero-state-sync", "zero-scene"),
                            List.of("定义 AOI、delta、快照和兴趣管理边界。", "明确场景跨服迁移和广播策略。"),
                            List.of("AOI 索引和可见性规则", "delta / snapshot 协议", "跨服迁移和广播一致性"),
                            List.of("AOI 和快照协议会影响协议兼容和带宽预算。", "跨服迁移会影响 Actor 路由和状态交接。"),
                            List.of("可见性正确性、广播压力、带宽预算和迁移一致性测试。")),
                    new TemplateProfile(
                            "frame-sync",
                            List.of("zero-frame-sync", "zero-room"),
                            List.of("定义固定帧时钟、输入收集、补帧和回滚边界。", "明确观战、可靠广播和反作弊策略。"),
                            List.of("时钟模型和帧推进规则", "输入补偿、断线补帧和回滚", "观战与可靠广播"),
                            List.of("帧协议和时钟模型属于高风险。", "回滚和补帧会影响客户端兼容和状态一致性。"),
                            List.of("固定帧推进、延迟 / 丢包模拟、断线补帧和回滚一致性测试。")),
                    new TemplateProfile(
                            "npc-tick",
                            List.of("zero-npc", "zero-tick"),
                            List.of("定义 NPC 生命周期、行为 adapter 和 tick 调度边界。", "明确 tick 预算、背压和调度观测。"),
                            List.of("NPC 生成 / 行为切换 / 查询 API", "行为树或状态机 adapter", "tick 预算和超时降级"),
                            List.of("tick 调度影响线程模型和队列背压。", "行为脚本或热更会触及热更高风险边界。"),
                            List.of("大量 NPC tick、行为切换、超时降级和调度指标测试。")),
                    new TemplateProfile(
                            "ranking-season",
                            List.of("zero-ranking", "zero-season"),
                            List.of("定义排行榜、赛季切换和奖励结算边界。", "明确 Redis sorted set、幂等和降级策略。"),
                            List.of("榜单 key 和 Redis sorted set 模型", "赛季切换、结算和奖励幂等", "跨服榜查询和降级"),
                            List.of("cache key 和榜单存储格式属于高风险。", "结算和奖励必须具备幂等与审计。"),
                            List.of("热 key、容量、结算重试、榜单快照和降级测试。")),
                    new TemplateProfile(
                            "world-shard",
                            List.of("zero-world", "zero-shard"),
                            List.of("定义世界分片、实体迁移和状态交接边界。", "明确跨服广播、AOI 拼接和一致性策略。"),
                            List.of("分片模型和路由规则", "实体迁移协议和状态交接", "跨服可见性和广播"),
                            List.of("迁移协议和状态交接属于高风险。", "跨服路由会影响 RPC、发现和 Actor 网关。"),
                            List.of("迁移竞争、状态一致性、跨服路由和故障恢复测试。")));
        }
    }
}
