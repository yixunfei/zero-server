import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.List;

/**
 * zeroServer 性能基线只读审计工具。
 *
 * <p>该工具用于汇总当前仓库的性能证据覆盖度，帮助贡献者识别协议、Actor、网络、RPC、数据、
 * 缓存和场景链路的基线缺口。它只读取源码、POM 和文档，不运行 JMH、压测、Docker 或外部组件，
 * 也不定义性能阈值。</p>
 *
 * @author zn
 */
public final class ZeroPerformanceBaseline {

    /**
     * 当前第一批性能基线 track。
     */
    private static final List<BaselineTrack> TRACKS = List.of(
            new BaselineTrack(
                    "protocol-codec",
                    "协议编解码",
                    "partial-evidence",
                    List.of("zero-protocol", "zero-codegen"),
                    List.of(
                            Path.of("docs", "protocol-codec-performance-evidence.zh-CN.md"),
                            Path.of("docs", "protocol-codec-benchmark-readiness.zh-CN.md"),
                            Path.of("scripts", "ZeroProtocolCodecBenchmarkReadiness.java"),
                            Path.of("docs", "reports", "s1-04-codec-comparison.zh-CN.md"),
                            Path.of("zero-protocol", "src", "benchmark", "java", "group", "zn", "zero",
                                    "protocol", "benchmark", "CodecComparisonBenchmark.java"),
                            Path.of("zero-protocol", "src", "benchmark", "proto", "codec_comparison.proto"),
                            Path.of("zero-protocol", "src", "benchmark", "fbs", "codec_comparison.fbs"),
                            Path.of("zero-protocol", "src", "test", "java", "group", "zn", "zero",
                                    "protocol", "buffer", "ZeroBufferBenchmark.java")),
                    List.of("JMH 或等价基准入口", "Java 21 参数固定", "GC / allocation 记录", "真实业务 payload 矩阵"),
                    List.of("协议线格式和 codegen 规则属于高风险公共契约。", "非 JMH micro benchmark 不能作为生产容量承诺。"),
                    List.of("encode / decode / roundtrip", "payload 字节数", "对象分配", "字段兼容样本")),
            new BaselineTrack(
                    "actor-scheduler",
                    "Actor 调度",
                    "partial-evidence",
                    List.of("zero-actor", "zero-game"),
                    List.of(
                            Path.of("docs", "actor-scheduler-performance-evidence.zh-CN.md"),
                            Path.of("scripts", "ZeroActorSchedulerBenchmarkReadiness.java")),
                    List.of("JMH 或等价基准入口", "同 lane 串行投递基线", "多 lane 并发投递基线", "队列积压与背压指标", "handler 异常成本"),
                    List.of("Actor lane、执行域、队列容量和背压策略属于高风险线程模型边界。"),
                    List.of("dispatch 延迟", "队列深度", "上下文切换", "handler 完成耗时")),
            new BaselineTrack(
                    "net-frame",
                    "网络 frame",
                    "partial-evidence",
                    List.of("zero-net", "zero-protocol"),
                    List.of(
                            Path.of("docs", "net-frame-performance-evidence.zh-CN.md"),
                            Path.of("scripts", "ZeroNetFrameBenchmarkReadiness.java")),
                    List.of("Netty TCP frame 编解码基线", "粘包 / 拆包样本", "连接数量和吞吐样本", "backpressure 指标"),
                    List.of("网络 frame、握手、限流和连接治理会影响协议兼容与生产容量。"),
                    List.of("frame encode / decode", "连接吞吐", "IO 线程阻塞", "背压触发")),
            new BaselineTrack(
                    "rpc-pending",
                    "RPC pending / timeout",
                    "partial-evidence",
                    List.of("zero-rpc", "zero-rpc-kafka"),
                    List.of(
                            Path.of("docs", "rpc-pending-performance-evidence.zh-CN.md"),
                            Path.of("scripts", "ZeroRpcPendingBenchmarkReadiness.java")),
                    List.of("pending 表容量基线", "timeout wheel 基线", "request/response 延迟样本", "Kafka unavailable 失败路径成本"),
                    List.of("RPC timeout、幂等、pending 容量和 broadcast 语义属于高风险分布式边界。"),
                    List.of("pending size", "timeout cost", "correlationId 查询", "observer 事件成本")),
            new BaselineTrack(
                    "repository-save",
                    "Repository save",
                    "partial-evidence",
                    List.of("zero-data", "zero-data-mongo", "zero-data-redis", "zero-data-postgresql"),
                    List.of(
                            Path.of("docs", "repository-save-performance-evidence.zh-CN.md"),
                            Path.of("scripts", "ZeroRepositorySaveBenchmarkReadiness.java")),
                    List.of("envelope encode 基线", "saveIfVersion 基线", "批量 flush 样本", "失败保留与降级成本"),
                    List.of("存储格式、版本 CAS、脏数据追踪和持久化流程属于高风险数据边界。"),
                    List.of("save 延迟", "版本冲突", "payload 大小", "flush backlog")),
            new BaselineTrack(
                    "cache-get-or-load",
                    "Cache getOrLoad",
                    "partial-evidence",
                    List.of("zero-cache", "zero-data-redis"),
                    List.of(
                            Path.of("docs", "cache-get-or-load-performance-evidence.zh-CN.md"),
                            Path.of("scripts", "ZeroCacheGetOrLoadBenchmarkReadiness.java")),
                    List.of("L1 hit 基线", "L2 hit 基线", "loader singleflight 基线", "负缓存与降级样本"),
                    List.of("缓存 key、TTL、失效、写回和防击穿策略属于高风险缓存边界。"),
                    List.of("hit latency", "miss latency", "singleflight waiters", "backend failure")),
            new BaselineTrack(
                    "scene-move-loop",
                    "场景移动链路",
                    "partial-evidence",
                    List.of("zero-scene", "zero-player", "zero-actor", "zero-cache"),
                    List.of(
                            Path.of("docs", "scene-move-loop-performance-evidence.zh-CN.md"),
                            Path.of("scripts", "ZeroSceneMoveLoopBenchmarkReadiness.java")),
                    List.of("进入场景基线", "移动更新基线", "实体列表快照基线", "后续 AOI / 广播基线预留"),
                    List.of("场景状态默认绑定 scene actor，跨 Actor 修改必须通过消息。"),
                    List.of("move latency", "entity snapshot size", "lane ordering", "log / metric cost")));

    private ZeroPerformanceBaseline() {
    }

    /**
     * 运行性能基线只读审计。
     *
     * @param args 命令行参数。
     * @throws IOException 读取文件失败时抛出。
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
        if (hasFlag(args, "--recommendFirstTrack", "--recommend-first-track")) {
            printFirstTrackRecommendation();
            return;
        }
        if (hasFlag(args, "--describeTrack")) {
            String trackId = optionValue(args, "--describeTrack");
            if (trackId.isBlank()) {
                failOption("Missing value for --describeTrack.");
                return;
            }
            printTrackDescription(resolveTrack(trackId));
            return;
        }
        if (hasFlag(args, "--planTrack")) {
            String trackId = optionValue(args, "--planTrack");
            if (trackId.isBlank()) {
                failOption("Missing value for --planTrack.");
                return;
            }
            String taskName = optionValue(args, "--taskName");
            printTrackPlan(trackId, taskName);
            return;
        }
        if (hasFlag(args, "--confirmTrack")) {
            String trackId = optionValue(args, "--confirmTrack");
            if (trackId.isBlank()) {
                failOption("Missing value for --confirmTrack.");
                return;
            }
            printTrackConfirmation(trackId);
            return;
        }
        BaselineReport report = inspect();
        printReport(report);
        if (report.hasErrors()) {
            System.exit(1);
        }
    }

    private static BaselineReport inspect() throws IOException {
        BaselineReport report = new BaselineReport();
        checkRepository(report);
        checkRequiredDocuments(report);
        checkMavenProfiles(report);
        for (BaselineTrack track : TRACKS) {
            report.track(track, existingEvidence(track));
        }
        return report;
    }

    private static void checkRepository(final BaselineReport report) {
        if (Files.isRegularFile(Path.of("pom.xml")) && Files.isRegularFile(Path.of("AGENTS.md"))) {
            report.pass("repo-root", "Current directory looks like zeroServer repository root.");
        } else {
            report.fail("repo-root", "Run this command from the zeroServer repository root.");
        }
    }

    private static void checkRequiredDocuments(final BaselineReport report) {
        List<Path> required = List.of(
                Path.of("docs", "protocol-codec-performance-evidence.zh-CN.md"),
                Path.of("docs", "protocol-codec-benchmark-readiness.zh-CN.md"),
                Path.of("docs", "actor-scheduler-performance-evidence.zh-CN.md"),
                Path.of("docs", "net-frame-performance-evidence.zh-CN.md"),
                Path.of("docs", "rpc-pending-performance-evidence.zh-CN.md"),
                Path.of("docs", "repository-save-performance-evidence.zh-CN.md"),
                Path.of("docs", "cache-get-or-load-performance-evidence.zh-CN.md"),
                Path.of("docs", "scene-move-loop-performance-evidence.zh-CN.md"),
                Path.of("docs", "stage-4-task-packages.zh-CN.md"),
                Path.of("docs", "global-development-plan.zh-CN.md"),
                Path.of("docs", "reports", "s1-04-codec-comparison.zh-CN.md"));
        List<String> missing = required.stream()
                .filter(path -> !Files.isRegularFile(path))
                .map(Path::toString)
                .toList();
        if (missing.isEmpty()) {
            report.pass("performance-docs", "Found evidence drafts for all seven performance tracks, plus stage plan, global plan and codec comparison report.");
        } else {
            report.fail("performance-docs", "Missing performance documents: " + String.join(", ", missing));
        }
    }

    private static void checkMavenProfiles(final BaselineReport report) throws IOException {
        Path parentPom = Path.of("zero-parent", "pom.xml");
        if (!Files.isRegularFile(parentPom)) {
            report.fail("zero-parent-pom", "Missing zero-parent/pom.xml.");
            return;
        }
        String text = Files.readString(parentPom, StandardCharsets.UTF_8);
        if (text.contains("<id>quality</id>")) {
            report.pass("quality-profile", "Maven quality profile exists.");
        } else {
            report.fail("quality-profile", "Missing Maven quality profile.");
        }
        if (text.toLowerCase().contains("jmh")) {
            report.pass("jmh-entry", "JMH entry exists in zero-parent/pom.xml.");
        } else {
            report.pass("jmh-entry", "No JMH Maven entry yet; this is an expected performance-baseline gap.");
        }
    }

    private static List<Path> existingEvidence(final BaselineTrack track) {
        return track.evidencePaths().stream()
                .filter(Files::isRegularFile)
                .toList();
    }

    private static void printReport(final BaselineReport report) {
        System.out.println("zeroServer performance baseline audit");
        for (CheckLine line : report.checks()) {
            System.out.println("[" + line.status().label() + "] " + line.name() + " - " + line.message());
        }
        System.out.println();
        System.out.println("Baseline tracks:");
        for (TrackLine line : report.tracks()) {
            BaselineTrack track = line.track();
            System.out.println("[TRACK] id=" + track.id()
                    + "|status=" + track.currentState()
                    + "|modules=" + String.join(",", track.modules())
                    + "|evidence=" + line.existingEvidence().size() + "/" + track.evidencePaths().size()
                    + "|requiresConfirmation=true");
        }
        System.out.println();
        if (report.hasErrors()) {
            System.out.println("zero-performance-baseline=failed"
                    + "|tracks=" + TRACKS.size()
                    + "|errors=" + report.errorCount()
                    + "|warnings=" + report.warningCount());
            return;
        }
        System.out.println("zero-performance-baseline=ok"
                + "|tracks=" + TRACKS.size()
                + "|covered=" + report.coveredTrackCount()
                + "|partial=" + report.partialTrackCount()
                + "|missing=" + report.missingTrackCount()
                + "|requiresConfirmation=true"
                + "|warnings=" + report.warningCount());
        System.out.println();
        System.out.println("Next:");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --listTracks");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --recommendFirstTrack");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --describeTrack protocol-codec");
        System.out.println("  java scripts/ZeroProtocolCodecBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --describeTrack actor-scheduler");
        System.out.println("  java scripts/ZeroActorSchedulerBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --planTrack actor-scheduler");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --describeTrack net-frame");
        System.out.println("  java scripts/ZeroNetFrameBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --planTrack net-frame");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --describeTrack rpc-pending");
        System.out.println("  java scripts/ZeroRpcPendingBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --planTrack rpc-pending");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --describeTrack repository-save");
        System.out.println("  java scripts/ZeroRepositorySaveBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --planTrack repository-save");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --describeTrack cache-get-or-load");
        System.out.println("  java scripts/ZeroCacheGetOrLoadBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --planTrack cache-get-or-load");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --describeTrack scene-move-loop");
        System.out.println("  java scripts/ZeroSceneMoveLoopBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --planTrack scene-move-loop");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --confirmTrack performance-baseline");
        System.out.println();
        System.out.println("Note: this audit does not run JMH, load tests, Docker or production capacity validation.");
    }

    private static void printTrackList() {
        System.out.println("zeroServer performance baseline tracks");
        for (BaselineTrack track : TRACKS) {
            System.out.println("[TRACK] id=" + track.id()
                    + "|title=" + track.title()
                    + "|status=" + track.currentState()
                    + "|modules=" + String.join(",", track.modules()));
        }
        System.out.println("[TRACK] id=performance-baseline|title=全部第一批性能基线|status=aggregate"
                + "|modules=zero-protocol,zero-actor,zero-net,zero-rpc,zero-data,zero-cache,zero-scene");
        System.out.println();
        System.out.println("zero-performance-track-list=ok|tracks=" + TRACKS.size()
                + "|aggregate=performance-baseline|requiresConfirmation=true");
    }

    private static void printFirstTrackRecommendation() {
        BaselineTrack recommended = resolveTrack("protocol-codec");
        BaselineTrack nextCandidate = resolveTrack("actor-scheduler");
        List<Path> evidence = existingEvidence(recommended);
        System.out.println("zeroServer performance evidence first track recommendation");
        System.out.println("recommendedTrack: " + recommended.id());
        System.out.println("title: " + recommended.title());
        System.out.println("status: " + recommended.currentState());
        System.out.println("modules: " + String.join(", ", recommended.modules()));
        System.out.println();
        System.out.println("Why this track first:");
        printItems(List.of(
                "It already has codec comparison reports and benchmark sample files, so the first step can focus on reproducibility instead of inventing workload from zero.",
                "Protocol encode / decode cost sits below TCP, RPC and generated BO dispatch, so the evidence benefits multiple later tracks.",
                "The first iteration can stay mostly measurement-only and avoid changing Actor lanes, queueing, storage, cache or production network behavior."));
        System.out.println();
        System.out.println("Existing evidence for recommended track:");
        for (Path path : recommended.evidencePaths()) {
            System.out.println("- [" + (Files.isRegularFile(path) ? "FOUND" : "MISS") + "] " + path);
        }
        System.out.println();
        System.out.println("Evidence to freeze before implementation:");
        printItems(List.of(
                "Java 21 version, OS, CPU, JVM flags, warmup, measurement iterations and sample count.",
                "Payload matrix covering small login messages, scene move messages, room/frame commands and larger state snapshots.",
                "Result schema with throughput, average latency, p95/p99 when available, bytes per payload and allocation / GC notes.",
                "A rule that first numbers are informational and cannot become CI blockers without separate confirmation."));
        System.out.println();
        System.out.println("Recommended commands:");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --describeTrack " + recommended.id());
        System.out.println("  java scripts/ZeroProtocolCodecBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --planTrack " + recommended.id()
                + " --taskName " + defaultTaskName(recommended.id()) + "-first-track");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --confirmTrack " + recommended.id());
        System.out.println();
        System.out.println("Next candidate after this:");
        System.out.println("- " + nextCandidate.id() + ": " + nextCandidate.title()
                + " should follow once protocol workload and result schema are stable.");
        System.out.println();
        System.out.println("zero-performance-first-track=ok|recommended=" + recommended.id()
                + "|status=" + recommended.currentState()
                + "|evidence=" + evidence.size() + "/" + recommended.evidencePaths().size()
                + "|next=" + nextCandidate.id()
                + "|requiresConfirmation=true|warnings=0");
    }

    private static void printTrackDescription(final BaselineTrack track) {
        List<Path> evidence = existingEvidence(track);
        System.out.println("zeroServer performance track");
        System.out.println("id: " + track.id());
        System.out.println("title: " + track.title());
        System.out.println("currentState: " + track.currentState());
        System.out.println("modules: " + String.join(", ", track.modules()));
        System.out.println();
        System.out.println("Existing evidence:");
        if (track.evidencePaths().isEmpty()) {
            System.out.println("- None recorded in this audit.");
        } else {
            for (Path path : track.evidencePaths()) {
                System.out.println("- [" + (Files.isRegularFile(path) ? "FOUND" : "MISS") + "] " + path);
            }
        }
        System.out.println();
        System.out.println("Needed evidence:");
        printItems(track.neededEvidence());
        System.out.println();
        System.out.println("Risk notes:");
        printItems(track.riskNotes());
        System.out.println();
        System.out.println("Verification focus:");
        printItems(track.verificationFocus());
        System.out.println();
        System.out.println("zero-performance-track-description=ok|track=" + track.id()
                + "|evidence=" + evidence.size()
                + "|requiresConfirmation=true");
    }

    private static void printTrackPlan(final String requestedTrackId, final String requestedTaskName) {
        List<BaselineTrack> tracks = resolveTracks(requestedTrackId);
        String taskName = requestedTaskName.isBlank() ? defaultTaskName(requestedTrackId) : requestedTaskName;
        System.out.println("zeroServer performance baseline task draft");
        System.out.println("task: " + taskName);
        System.out.println("track: " + requestedTrackId);
        System.out.println();
        System.out.println("## REQUIREMENTS.md Draft");
        System.out.println("- Goal: establish a reproducible performance evidence plan for "
                + trackTitles(tracks) + ".");
        System.out.println("- Scope: define benchmark/load/soak commands, metrics, sample data, environment metadata "
                + "and reporting format.");
        System.out.println("- Non-goals: do not change runtime semantics, public API, protocol format, storage format "
                + "or CI thresholds without confirmation.");
        System.out.println();
        System.out.println("## PLAN.md Draft");
        int index = 1;
        for (BaselineTrack track : tracks) {
            System.out.println(index++ + ". Design focused baseline for " + track.id()
                    + " using modules " + String.join(", ", track.modules()) + ".");
            System.out.println(index++ + ". Record evidence needs: " + String.join("; ", track.neededEvidence()) + ".");
        }
        System.out.println(index++ + ". Document hardware, JDK, JVM flags, warmup, samples and output schema.");
        System.out.println(index + ". Run focused verification and update docs/performance-baseline.zh-CN.md.");
        System.out.println();
        System.out.println("## RISK.md Draft");
        for (BaselineTrack track : tracks) {
            for (String risk : track.riskNotes()) {
                System.out.println("- " + track.id() + ": " + risk);
            }
        }
        System.out.println("- Thresholds and CI gates require explicit confirmation before implementation.");
        System.out.println();
        System.out.println("## VERIFY.md Draft");
        for (BaselineTrack track : tracks) {
            System.out.println("- Verify " + track.id() + ": " + String.join("; ", track.verificationFocus()) + ".");
        }
        System.out.println("- Verify no production behavior changes unless separately approved.");
        System.out.println();
        System.out.println("zero-performance-track-plan=ok|track=" + requestedTrackId
                + "|task=" + taskName
                + "|tracks=" + tracks.size()
                + "|requiresConfirmation=true");
    }

    private static void printTrackConfirmation(final String requestedTrackId) {
        List<BaselineTrack> tracks = resolveTracks(requestedTrackId);
        System.out.println("zeroServer performance baseline high-risk confirmation packet");
        System.out.println("track: " + requestedTrackId);
        System.out.println();
        System.out.println("Why high risk:");
        printItems(List.of(
                "Performance thresholds can become release gates and may block normal development if they are wrong.",
                "Optimizing hot paths can change thread ownership, queueing, protocol encoding, RPC timeout, cache or storage behavior.",
                "Capacity numbers without stable hardware and workload definitions can mislead production deployment decisions."));
        System.out.println();
        System.out.println("Impacted modules:");
        printItems(distinctModules(tracks));
        System.out.println();
        System.out.println("Potential breakages:");
        printItems(List.of(
                "Changing benchmarked behavior instead of measuring it can break public contracts.",
                "Over-tight thresholds can hide real-world variance or create noisy CI failures.",
                "Under-specified load tests can encourage unsafe production capacity claims."));
        System.out.println();
        System.out.println("Alternatives:");
        printItems(List.of(
                "Keep this audit read-only and only document missing evidence.",
                "Add local manual benchmarks first, then promote stable ones to JMH.",
                "Add JMH profile but keep it opt-in and outside default build.",
                "Add load tests only after runtime profile and adapter opt-in boundaries are stable."));
        System.out.println();
        System.out.println("Recommended approach:");
        System.out.println("Start with opt-in focused baselines, record environment and sample definitions, publish results "
                + "as evidence, and delay CI thresholds until the workload is stable.");
        System.out.println();
        System.out.println("Questions requiring confirmation:");
        printItems(List.of(
                "May we add JMH dependencies and a dedicated opt-in Maven profile?",
                "Which tracks are allowed to define thresholds, and are thresholds informational or blocking?",
                "Which hardware, OS, JDK, JVM flags and sample sizes define the baseline environment?",
                "May benchmark code allocate dedicated test data or Docker components under the project rules?",
                "May hot-path implementation changes be made if the benchmark exposes a bottleneck?"));
        System.out.println();
        System.out.println("zero-performance-track-confirmation=ok|track=" + requestedTrackId
                + "|tracks=" + tracks.size()
                + "|requiresConfirmation=true");
    }

    private static List<BaselineTrack> resolveTracks(final String id) {
        if ("performance-baseline".equalsIgnoreCase(id) || "all".equalsIgnoreCase(id)) {
            return TRACKS;
        }
        return List.of(resolveTrack(id));
    }

    private static BaselineTrack resolveTrack(final String id) {
        for (BaselineTrack track : TRACKS) {
            if (track.id().equalsIgnoreCase(id)) {
                return track;
            }
        }
        System.err.println("Unknown performance track: " + id);
        System.err.println("Run `java scripts/ZeroPerformanceBaseline.java --listTracks` to see supported ids.");
        System.exit(1);
        throw new IllegalArgumentException("Unknown performance track: " + id);
    }

    private static List<String> distinctModules(final List<BaselineTrack> tracks) {
        List<String> modules = new ArrayList<>();
        for (BaselineTrack track : tracks) {
            for (String module : track.modules()) {
                if (!modules.contains(module)) {
                    modules.add(module);
                }
            }
        }
        return modules;
    }

    private static String trackTitles(final List<BaselineTrack> tracks) {
        List<String> titles = new ArrayList<>();
        for (BaselineTrack track : tracks) {
            titles.add(track.title());
        }
        return String.join(", ", titles);
    }

    private static String defaultTaskName(final String trackId) {
        return LocalDate.now().format(DateTimeFormatter.BASIC_ISO_DATE)
                + "-performance-" + trackId.replace('_', '-');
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

    private static String optionValue(final String[] args, final String option) {
        for (int index = 0; index < args.length - 1; index++) {
            if (option.equalsIgnoreCase(args[index])) {
                return args[index + 1];
            }
        }
        return "";
    }

    private static void failOption(final String message) {
        System.err.println(message);
        System.err.println("Run `java scripts/ZeroPerformanceBaseline.java --help` for usage.");
        System.exit(1);
    }

    private static void printHelp() {
        System.out.println("zeroServer performance baseline audit");
        System.out.println();
        System.out.println("Usage:");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --listTracks");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --recommendFirstTrack");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --describeTrack protocol-codec");
        System.out.println("  java scripts/ZeroProtocolCodecBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroActorSchedulerBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --planTrack actor-scheduler");
        System.out.println("  java scripts/ZeroNetFrameBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --planTrack net-frame");
        System.out.println("  java scripts/ZeroRpcPendingBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --planTrack rpc-pending");
        System.out.println("  java scripts/ZeroRepositorySaveBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --planTrack repository-save");
        System.out.println("  java scripts/ZeroCacheGetOrLoadBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --planTrack cache-get-or-load");
        System.out.println("  java scripts/ZeroSceneMoveLoopBenchmarkReadiness.java");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --planTrack scene-move-loop");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --confirmTrack performance-baseline");
        System.out.println("  java scripts/ZeroPerformanceBaseline.java --help");
        System.out.println();
        System.out.println("This tool is read-only. It does not run JMH, load tests, Docker or production validation.");
    }

    /**
     * 性能基线 track 定义。
     *
     * @param id track 标识。
     * @param title track 名称。
     * @param currentState 当前证据状态。
     * @param modules 影响模块。
     * @param evidencePaths 已知证据文件。
     * @param neededEvidence 后续需要补齐的证据。
     * @param riskNotes 风险说明。
     * @param verificationFocus 验证重点。
     */
    private record BaselineTrack(
            String id,
            String title,
            String currentState,
            List<String> modules,
            List<Path> evidencePaths,
            List<String> neededEvidence,
            List<String> riskNotes,
            List<String> verificationFocus) {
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
     * track 审计行。
     *
     * @param track track 定义。
     * @param existingEvidence 已存在证据。
     */
    private record TrackLine(BaselineTrack track, List<Path> existingEvidence) {
    }

    /**
     * 性能基线审计报告。
     */
    private static final class BaselineReport {

        /**
         * 基础检查结果。
         */
        private final List<CheckLine> checks = new ArrayList<>();

        /**
         * track 检查结果。
         */
        private final List<TrackLine> tracks = new ArrayList<>();

        private void pass(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.PASS, name, message));
        }

        private void fail(final String name, final String message) {
            checks.add(new CheckLine(CheckStatus.FAIL, name, message));
        }

        private void track(final BaselineTrack track, final List<Path> existingEvidence) {
            tracks.add(new TrackLine(track, List.copyOf(existingEvidence)));
        }

        private List<CheckLine> checks() {
            return List.copyOf(checks);
        }

        private List<TrackLine> tracks() {
            return List.copyOf(tracks);
        }

        private boolean hasErrors() {
            return checks.stream().anyMatch(line -> line.status() == CheckStatus.FAIL);
        }

        private long errorCount() {
            return checks.stream().filter(line -> line.status() == CheckStatus.FAIL).count();
        }

        private long warningCount() {
            return 0;
        }

        private long coveredTrackCount() {
            return tracks.stream().filter(line -> !line.existingEvidence().isEmpty()).count();
        }

        private long partialTrackCount() {
            return tracks.stream()
                    .filter(line -> "partial-evidence".equals(line.track().currentState()))
                    .count();
        }

        private long missingTrackCount() {
            return tracks.stream().filter(line -> line.existingEvidence().isEmpty()).count();
        }
    }
}
