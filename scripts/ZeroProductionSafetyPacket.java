import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

/**
 * zeroServer 生产安全基础确认包只读工具。
 *
 * <p>该工具聚合 m1-production-safety-foundation 的生产网络治理、GM 安全运营、
 * 生产可观测性和 production adapter 加固四个高风险子领域。它只读取仓库文件，
 * 不修改公共 API、协议、线程模型、RPC、存储、缓存、权限或日志字段。</p>
 *
 * @author zn
 */
public final class ZeroProductionSafetyPacket {

    /**
     * 生产安全确认子领域。
     */
    private static final List<SafetyTrack> TRACKS = List.of(
            new SafetyTrack(
                    "production-network-governance",
                    "生产网络连接治理（最小切片已实现）",
                    "limited",
                    "握手超时、鉴权失败、心跳、限流和连接生命周期最小切片已实现；完整网关与生产硬化仍待后续确认。",
                    List.of("zero-net", "zero-protocol", "zero-server-starter-production", "examples/rpg-tcp-generated"),
                    List.of(
                            new EvidencePath("net-module", Path.of("zero-net", "pom.xml")),
                            new EvidencePath("tcp-example", Path.of("examples", "rpg-tcp-generated", "pom.xml")),
                            new EvidencePath("network-archive", Path.of("tasks", "archive",
                                    "20260727-production-network-lifecycle-minimum-slice", "VERIFY.md"),
                                    "minimum-slice-implemented"),
                            new EvidencePath("network-runtime", Path.of("zero-net", "src", "main", "java",
                                    "group", "zn", "zero", "net", "lifecycle",
                                    "ProductionNetworkLifecycle.java"),
                                    "public final class ProductionNetworkLifecycle"),
                            new EvidencePath("network-focused-tests", Path.of("zero-net", "src", "test", "java",
                                    "group", "zn", "zero", "net", "netty",
                                    "ProductionNetworkLifecycleFocusedTest.java"),
                                    "PNFT-10"),
                            new EvidencePath("network-focused-test-doc", Path.of("docs",
                                    "production-network-focused-tests.zh-CN.md"),
                                    "implementationAllowed=true|confirmed=true|productionReady=false"),
                            new EvidencePath("network-lifecycle-contract", Path.of("docs",
                                    "production-network-lifecycle-contract.zh-CN.md")),
                            new EvidencePath("module-map", Path.of("docs", "module-map.md")),
                            new EvidencePath("readiness", Path.of("scripts", "ZeroFrameworkReadiness.java"))),
                    List.of(
                            "连接状态机、握手和鉴权字段会影响客户端兼容。",
                            "心跳、重连和限流策略会影响断线恢复、资源占用和误封风险。",
                            "连接指标和故障演练口径会影响生产容量判断。"),
                    List.of(
                            "保留当前已验证的最小切片，不扩大生产承诺。",
                            "后续按 TLS、真实鉴权、完整网关或容量证据拆分独立高风险切片。",
                            "直接扩展完整生产连接治理，风险面过大，不推荐。"),
                    "保留 `minimum-slice-implemented / productionReady=false` 边界；PAF1 启动期最小切片已闭环，网络扩展仍需另行建档确认。",
                    List.of(
                            "未来是否先推进真实 token 鉴权与 TLS / 证书轮换，还是先补多传输生命周期？",
                            "完整网关与 WAF / DDoS 的框架责任和外部基础设施责任如何划分？",
                            "是否统一管理 TCP、UDP、HTTP、WebSocket / QUIC 的 EventLoop 生命周期？",
                            "容量、尾延迟、长稳和故障演练采用哪些环境、workload 与验收阈值？")),
            new SafetyTrack(
                    "gm-security-operations",
                    "GM 安全运营闭环",
                    "planned",
                    "可观测性最小切片已提供构造前安全归因、真实 ErrorCode 和四态提交底座；GM REST/RPC 入口、RBAC、IP 白名单与审批流仍需重新基线。",
                    List.of("zero-gm", "zero-log", "zero-monitor", "zero-server-starter-production"),
                    List.of(
                            new EvidencePath("gm-module", Path.of("zero-gm", "pom.xml")),
                            new EvidencePath("gm-doc", Path.of("docs", "gm-admin.zh-CN.md")),
                            new EvidencePath("gm-operation-context-contract", Path.of("docs",
                                    "gm-operation-context-contract.zh-CN.md")),
                            new EvidencePath("log-module", Path.of("zero-log", "pom.xml")),
                            new EvidencePath("readiness", Path.of("scripts", "ZeroFrameworkReadiness.java"))),
                    List.of(
                            "GM API、RBAC 和审批流属于权限系统高风险边界。",
                            "审计失败是否阻断正式执行会影响运营安全和可用性。",
                            "dry-run 语义不清会导致误操作或错误安全感。"),
                    List.of(
                            "仅保留当前 DSL 和内存审计原型，先补确认包。",
                            "先设计 RBAC / IP 白名单 / 审批流模型，再暴露 REST/RPC 入口。",
                            "直接实现完整后台接口，但这需要安全、审计和兼容性确认。"),
                    "把旧 S4C-02 标记为 rebaseline-review：先基于新的安全 attribution、真实 ErrorCode 和 GmBusinessCommitState 复核契约，再单独确认 RBAC、IP 白名单、审批流与入口协议；不得直接沿用旧草案实施。",
                    List.of(
                            "GM 是否优先提供 REST、Kafka RPC，还是两者都需要？",
                            "RBAC 角色、资源、动作和数据范围如何建模？",
                            "IP 白名单、审批流和 dry-run 失败时是否必须 fail-fast？",
                            "审计日志字段、保留周期和脱敏规则如何定义？")),
            new SafetyTrack(
                    "observability-production-standard",
                    "生产可观测性最小字段运行时（最小切片已实现）",
                    "limited",
                    "日志、审计、ErrorCode、指标标签和 GM 安全归因最小契约已收敛为可运行时校验的统一基础；生产 sink、远程抓取和容量长稳仍未完成。",
                    List.of("zero-log", "zero-monitor", "zero-server-starter",
                            "zero-server-starter-production", "zero-hot-update", "zero-logic", "zero-gm",
                            "zero-benchmarks"),
                    List.of(
                            new EvidencePath("observability-task-archive", Path.of("tasks", "archive",
                                    "20260727-observability-minimum-field-runtime", "VERIFY.md"),
                                    "minimum-slice-implemented"),
                            new EvidencePath("observability-production-boundary", Path.of("tasks", "archive",
                                    "20260727-observability-minimum-field-runtime", "VERIFY.md"),
                                    "productionReady=false"),
                            new EvidencePath("log-appender-runtime", Path.of("zero-log", "src", "main", "java",
                                    "group", "zn", "zero", "log", "LogAppender.java"),
                                    "public interface LogAppender"),
                            new EvidencePath("metric-schema-runtime", Path.of("zero-monitor", "src", "main", "java",
                                    "group", "zn", "zero", "monitor", "MetricDefinition.java"),
                                    "List<String> labelNames"),
                            new EvidencePath("gm-commit-state-runtime", Path.of("zero-gm", "src", "main", "java",
                                    "group", "zn", "zero", "gm", "GmBusinessCommitState.java"),
                                    "public enum GmBusinessCommitState"),
                            new EvidencePath("observability-focused-example", Path.of("examples",
                                    "observability-local", "src", "test", "java", "group", "zn", "zero",
                                    "examples", "observability", "ObservabilityLocalApplicationTest.java"),
                                    "OFRT-12"),
                            new EvidencePath("observability-benchmark", Path.of("zero-benchmarks", "pom.xml"),
                                    "<jmh.version>1.37</jmh.version>"),
                            new EvidencePath("observability-doc", Path.of("docs", "logging-observability.zh-CN.md"),
                                    "LogAppender"),
                            new EvidencePath("observability-field-contract", Path.of("docs",
                                    "observability-minimum-field-contract.zh-CN.md"),
                                    "observability-minimum-field-runtime")),
                    List.of(
                            "日志字段、审计字段和 ErrorCode 结构一旦发布需要兼容维护。",
                            "指标标签不当会造成高基数和性能问题。",
                            "GM 原 context / 审计明文与错误提交状态会造成安全和重复执行风险。",
                            "JMH 污染默认构建或前后 harness 不可比会形成虚假性能证据。",
                            "TraceId 未贯穿 RPC、DB、MQ、日志和指标会削弱排障价值。"),
                    List.of(
                            "方案 O1：原位收敛统一公共模型，推荐。",
                            "方案 O2：新增平行模型，会形成双轨维护，不推荐。",
                            "方案 O3：只做文档和静态检查，无法阻止运行时误用，不推荐。"),
                    "保留 `minimum-slice-implemented / productionReady=false` 边界；PAF1 启动期最小切片已经闭环，下一正式切片转向 GM operation context。旧 S4C-02 只进入 rebaseline-review，不能把本切片的安全 attribution 与四态提交底座误写成 RBAC、IP 白名单或审批流完成。",
                    List.of(
                            "生产文件 / Kafka sink 的背压、失败、批量、重试和脱敏边界如何确认？",
                            "Prometheus HTTP endpoint、远程抓取、OpenTelemetry 与部署认证是否拆分独立切片？",
                            "旧 S4C-02 的 RBAC、IP 白名单、审批流和 GM 入口应如何基于新审计模型重新基线？",
                            "何时为 observability benchmark 建立稳定环境和信息性趋势；是否继续不设 CI 阈值？")),
            new SafetyTrack(
                    "production-adapter-hardening",
                    "Production adapter 加固",
                    "limited",
                    "PAF1 已为真实 Kafka、MongoDB、Redis、PostgreSQL、Nacos 建立显式 opt-in、缺配置 fail-fast、启动健康、预算与安全诊断的启动期最小边界。",
                    List.of("zero-server-starter-production", "zero-rpc-kafka", "zero-data-mongo",
                            "zero-data-redis", "zero-data-postgresql", "zero-discovery-nacos"),
                    List.of(
                            new EvidencePath("production-starter", Path.of("zero-server-starter-production", "pom.xml")),
                            new EvidencePath("runtime-profile-doc", Path.of("docs", "stage-4-runtime-profile-opt-in.zh-CN.md")),
                            new EvidencePath("adapter-failfast-contract", Path.of("docs",
                                    "production-adapter-failfast-contract.zh-CN.md")),
                            new EvidencePath("architecture-guard", Path.of("scripts", "ZeroArchitectureGuard.java")),
                            new EvidencePath("module-map", Path.of("docs", "module-map.md"))),
                    List.of(
                            "真实 Adapter 装配会改变启动失败面和外部依赖要求。",
                            "配置键、健康检查和脱敏诊断属于生产兼容边界。",
                            "external-tests 与 Docker 环境会影响本地开发成本和 CI 时间。"),
                    List.of(
                            "保留 PAF1 minimum slice、production starter 显式 opt-in 与 local 默认无外部依赖。",
                            "把周期健康、自动恢复、故障转移和容量证据拆成后续独立切片。",
                            "直接扩大 production starter 默认行为，但这会破坏 local 默认体验。"),
                    "PAF1 minimum slice 已闭环；继续保持 local 默认和 `productionReady=false`，完整 Adapter hardening 必须另行建档、风险审查和确认。",
                    List.of(
                            "周期健康、自动恢复与故障转移应如何拆分状态机和责任边界？",
                            "完整重平衡、容量、长稳和 SLA 证据应采用哪些独立验证环境？",
                            "后续 external Docker 验证是否继续保持本地 opt-in、永不进入 CI？",
                            "新增诊断、指标或健康状态如何继续满足安全字段 allowlist？")));

    private ZeroProductionSafetyPacket() {
    }

    /**
     * 运行生产安全确认包。
     *
     * @param args 命令行参数。
     * @throws IOException 文件系统读取失败时抛出。
     */
    public static void main(final String[] args) throws IOException {
        if (hasFlag(args, "--help", "-h")) {
            printHelp();
            return;
        }
        if (hasFlag(args, "--listTracks")) {
            printTrackList();
            return;
        }
        String describeId = optionValue(args, "--describeTrack", "--describe-track");
        if (describeId != null) {
            printTrackDescription(resolveTrack(describeId));
            return;
        }
        String confirmId = optionValue(args, "--confirmTrack", "--confirm-track");
        if (confirmId != null) {
            printTrackConfirmation(resolveTrack(confirmId));
            return;
        }
        SafetyReport report = inspect();
        printReport(report);
        if (report.hasErrors()) {
            System.exit(1);
        }
    }

    private static SafetyReport inspect() {
        SafetyReport report = new SafetyReport();
        if (Files.isRegularFile(Path.of("pom.xml")) && Files.isRegularFile(Path.of("AGENTS.md"))) {
            report.pass("repo-root", "Current directory looks like zeroServer repository root.");
        } else {
            report.fail("repo-root", "Run this command from the zeroServer repository root.");
        }
        for (SafetyTrack track : TRACKS) {
            report.track(track, missingEvidence(track));
        }
        return report;
    }

    private static void printReport(final SafetyReport report) {
        System.out.println("zeroServer production safety confirmation packet");
        System.out.println();
        System.out.println("Repository:");
        for (CheckLine line : report.checks()) {
            System.out.println("[" + line.status().label() + "] " + line.name() + " - " + line.message());
        }
        System.out.println();
        System.out.println("Tracks:");
        for (TrackLine line : report.tracks()) {
            SafetyTrack track = line.track();
            int evidenceCount = track.evidencePaths().size();
            int presentCount = evidenceCount - line.missingEvidence().size();
            System.out.println("[TRACK] id=" + track.id()
                    + "|status=" + track.status()
                    + "|evidence=" + presentCount + "/" + evidenceCount
                    + "|modules=" + String.join(",", track.modules())
                    + "|requiresConfirmation=true");
        }
        System.out.println();
        if (report.hasErrors()) {
            System.out.println("zero-production-safety-packet=failed"
                    + "|tracks=" + TRACKS.size()
                    + "|errors=" + report.errorCount()
                    + "|warnings=" + report.warningCount());
            return;
        }
        System.out.println("zero-production-safety-packet=ok"
                + "|tracks=" + TRACKS.size()
                + "|planned=" + countStatus("planned")
                + "|limited=" + countStatus("limited")
                + "|requiresConfirmation=true"
                + "|warnings=" + report.warningCount());
        System.out.println();
        System.out.println("Next:");
        System.out.println("  java scripts/ZeroProductionSafetyPacket.java --listTracks");
        System.out.println("  java scripts/ZeroProductionSafetyPacket.java --describeTrack production-adapter-hardening");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java --describeSlice gm-operation-context-contract");
        System.out.println("  java scripts/ZeroImplementationSliceSelector.java --confirmSlice gm-operation-context-contract");
        System.out.println("  java scripts/ZeroCapabilityRoadmap.java --confirmMilestone m1-production-safety-foundation");
        System.out.println();
        System.out.println("Note: this packet is read-only and does not approve high-risk implementation.");
    }

    private static void printTrackList() {
        System.out.println("zeroServer production safety tracks");
        for (SafetyTrack track : TRACKS) {
            System.out.println("[TRACK] id=" + track.id()
                    + "|title=" + track.title()
                    + "|status=" + track.status()
                    + "|requiresConfirmation=true");
        }
        System.out.println();
        System.out.println("zero-production-safety-packet-list=ok|tracks=" + TRACKS.size()
                + "|requiresConfirmation=true");
    }

    private static void printTrackDescription(final SafetyTrack track) {
        System.out.println("zeroServer production safety track");
        System.out.println("id: " + track.id());
        System.out.println("title: " + track.title());
        System.out.println("status: " + track.status());
        System.out.println("purpose: " + track.purpose());
        System.out.println();
        System.out.println("Impacted modules:");
        printItems(track.modules());
        System.out.println();
        System.out.println("Evidence paths:");
        for (EvidencePath evidence : track.evidencePaths()) {
            System.out.println("- [" + statusLabel(evidencePresent(evidence)) + "] "
                    + evidence.name() + ": " + evidence.path());
        }
        System.out.println();
        System.out.println("Risk notes:");
        printItems(track.riskNotes());
        System.out.println();
        System.out.println("Recommended approach:");
        System.out.println(track.recommendedApproach());
        System.out.println();
        System.out.println("zero-production-safety-packet-description=ok|track=" + track.id()
                + "|missingEvidence=" + missingEvidence(track).size()
                + "|requiresConfirmation=true");
    }

    private static void printTrackConfirmation(final SafetyTrack track) {
        System.out.println("zeroServer production safety high-risk confirmation packet");
        System.out.println("track: " + track.id());
        System.out.println();
        System.out.println("Why high risk:");
        printItems(track.riskNotes());
        System.out.println();
        System.out.println("Impacted modules:");
        printItems(track.modules());
        System.out.println();
        System.out.println("Potential breakages:");
        printItems(List.of(
                "Local/prototype examples may no longer match production behavior.",
                "Generated business code may depend on old API, protocol, ErrorCode or log fields.",
                "Incorrect defaults may change startup, fail-fast, retry, audit or observability behavior.",
                "Inadequate tests may hide security, consistency, capacity or compatibility regressions."));
        System.out.println();
        System.out.println("Alternatives:");
        printItems(track.alternatives());
        System.out.println();
        System.out.println("Recommended approach:");
        System.out.println(track.recommendedApproach());
        System.out.println();
        System.out.println("Questions requiring user confirmation:");
        printItems(track.confirmationQuestions());
        System.out.println();
        System.out.println("zero-production-safety-packet-confirmation=ok|track=" + track.id()
                + "|requiresConfirmation=true");
    }

    private static SafetyTrack resolveTrack(final String id) {
        for (SafetyTrack track : TRACKS) {
            if (track.id().equalsIgnoreCase(id)) {
                return track;
            }
        }
        System.err.println("Unknown production safety track id: " + id);
        System.err.println("Run `java scripts/ZeroProductionSafetyPacket.java --listTracks` to see supported ids.");
        System.exit(1);
        throw new IllegalArgumentException("Unknown track id: " + id);
    }

    private static List<EvidencePath> missingEvidence(final SafetyTrack track) {
        return track.evidencePaths().stream()
                .filter(evidence -> !evidencePresent(evidence))
                .toList();
    }

    private static boolean evidencePresent(final EvidencePath evidence) {
        if (!Files.isRegularFile(evidence.path())) {
            return false;
        }
        if (evidence.requiredToken() == null) {
            return true;
        }
        try {
            return Files.readString(evidence.path(), StandardCharsets.UTF_8)
                    .contains(evidence.requiredToken());
        } catch (IOException exception) {
            return false;
        }
    }

    private static long countStatus(final String status) {
        return TRACKS.stream().filter(track -> status.equals(track.status())).count();
    }

    private static String statusLabel(final boolean present) {
        return present ? "PASS" : "MISS";
    }

    private static void printItems(final List<String> items) {
        for (String item : items) {
            System.out.println("- " + item);
        }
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
        System.err.println("Run `java scripts/ZeroProductionSafetyPacket.java --help` for usage.");
        System.exit(1);
    }

    private static void printHelp() {
        System.out.println("zeroServer production safety confirmation packet");
        System.out.println();
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroProductionSafetyPacket.java");
        System.out.println("  java scripts/ZeroProductionSafetyPacket.java --listTracks");
        System.out.println("  java scripts/ZeroProductionSafetyPacket.java --describeTrack observability-production-standard");
        System.out.println("  java scripts/ZeroProductionSafetyPacket.java --confirmTrack observability-production-standard");
        System.out.println("  java scripts/ZeroProductionSafetyPacket.java --help");
        System.out.println();
        System.out.println("This tool is read-only. It prepares confirmation context but does not approve changes.");
    }

    /**
     * 生产安全确认子领域。
     *
     * @param id 标识。
     * @param title 标题。
     * @param status 当前状态。
     * @param purpose 目标说明。
     * @param modules 影响模块；返回集合不可变、有序、非空、线程安全。
     * @param evidencePaths 证据路径；返回集合不可变、有序、非空、线程安全。
     * @param riskNotes 风险说明；返回集合不可变、有序、非空、线程安全。
     * @param alternatives 备选方案；返回集合不可变、有序、非空、线程安全。
     * @param recommendedApproach 推荐方案。
     * @param confirmationQuestions 需要用户确认的问题；返回集合不可变、有序、非空、线程安全。
     */
    private record SafetyTrack(
            String id,
            String title,
            String status,
            String purpose,
            List<String> modules,
            List<EvidencePath> evidencePaths,
            List<String> riskNotes,
            List<String> alternatives,
            String recommendedApproach,
            List<String> confirmationQuestions) {
    }

    /**
     * 证据路径。
     *
     * @param name 名称。
     * @param path 路径。
     * @param requiredToken 必须存在的 UTF-8 文本；为 {@code null} 时只检查普通文件。
     */
    private record EvidencePath(String name, Path path, String requiredToken) {

        private EvidencePath(final String name, final Path path) {
            this(name, path, null);
        }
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
     * 子领域检查行。
     *
     * @param track 子领域。
     * @param missingEvidence 缺失证据路径；返回集合不可变、有序、可能为空、线程安全。
     */
    private record TrackLine(SafetyTrack track, List<EvidencePath> missingEvidence) {
    }

    /**
     * 生产安全确认报告。
     */
    private static final class SafetyReport {

        /**
         * 基础检查结果。
         */
        private final List<CheckLine> checks = new ArrayList<>();

        /**
         * 子领域检查结果。
         */
        private final List<TrackLine> tracks = new ArrayList<>();

        private void pass(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.PASS, name, message));
        }

        private void fail(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.FAIL, name, message));
        }

        private void track(final SafetyTrack track, final List<EvidencePath> missingEvidence) {
            tracks.add(new TrackLine(track, List.copyOf(missingEvidence)));
        }

        private List<CheckLine> checks() {
            return List.copyOf(checks);
        }

        private List<TrackLine> tracks() {
            return List.copyOf(tracks);
        }

        private boolean hasErrors() {
            return checks.stream().anyMatch(line -> line.status() == CheckStatus.FAIL)
                    || tracks.stream().anyMatch(line -> !line.missingEvidence().isEmpty());
        }

        private long errorCount() {
            return checks.stream().filter(line -> line.status() == CheckStatus.FAIL).count()
                    + tracks.stream().filter(line -> !line.missingEvidence().isEmpty()).count();
        }

        private long warningCount() {
            return 0;
        }
    }
}
