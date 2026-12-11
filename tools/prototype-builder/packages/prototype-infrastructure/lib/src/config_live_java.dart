/// 集合视图只保存已校验对象；内容摘要来自加载器实际读取的字节。
const configViewJava = r'''package group.zn.zero.prototype.config;
import java.time.Instant;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.HexFormat;
/** 一次业务操作持有一个 view；旧 view 永远可读，集合 revision 与表版本不同。 @author zn
 * @param revision 集合版本。 @param schemaDigest 编译期 schema 摘要。
 * @param contentDigest 整套实际字节摘要。 @param publishedAt 发布时间。 @param config 不可变强类型集合。 */
public record ConfigView(long revision, String schemaDigest, String contentDigest, Instant publishedAt, GameConfig config) {
    /** 从完整集合计算摘要，无 IO、不修改集合；线程安全。 */
    public static ConfigView create(long revision, Instant time, GameConfig config) {
        try {
            var digest = MessageDigest.getInstance("SHA-256");
            digest.update(GameConfig.schemaHash().getBytes(StandardCharsets.UTF_8));
            for (var table : config.tables()) {
                digest.update(("\n" + table.tableName() + ":" + table.checksum() + ":" + table.rowCount()).getBytes(StandardCharsets.UTF_8));
            }
            return new ConfigView(revision, GameConfig.schemaHash(), HexFormat.of().formatHex(digest.digest()), time, config);
        } catch (java.security.NoSuchAlgorithmException impossible) { throw new IllegalStateException("SHA-256 unavailable", impossible); }
    }
}
''';

/// 异步加载与短提交分离；服务锁绝不等待加载 IO 或维护锁。
const configLiveServiceJava = r'''package group.zn.zero.prototype.config;
import java.time.Clock;
import java.time.Instant;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.UUID;
import java.util.concurrent.Executor;
import java.util.function.Supplier;
import group.zn.zero.prototype.gm.MaintenanceState;

/** 单在途、单候选、有界状态历史；所有变更由实例锁保护，current 为无锁不可变读取。 @author zn */
public final class ConfigLiveService {
    /** 安全终态，不保存原始异常或 CSV 值。 */
    public enum Status { PREPARING, READY, NO_CHANGE, FAILED, EXPIRED, DISCARDED, PUBLISHED }
    /** 安全任务元数据；不持有旧配置对象。 */
    public record Task(String id, String key, Status status, long baseline, String digest, Instant createdAt, Instant expiresAt) { }
    /** 只保存当前候选的强类型对象。 */
    private record Candidate(Task task, ConfigView view) { }
    /** 审批用途由本类型限定为 config publish；不与维护审批共享。 */
    private record Approval(String candidate, String digest, long revision, String key, Instant expires, boolean used) { }
    /** 受管执行域，由组合根拥有。 */
    private final Executor executor;
    /** 完整装配器，仅在配置 IO 域执行。 */
    private final Supplier<GameConfig> loader;
    /** 可注入时钟。 */
    private final Clock clock;
    /** 有序状态历史，达到 256 条即拒绝，不驱逐未知结果。 */
    private final Map<String, Task> tasks = new LinkedHashMap<>();
    /** 有界审批事实，使用后保留用于幂等授权。 */
    private final Map<String, Approval> approvals = new HashMap<>();
    /** 当前完整集合的唯一发布指针。 */
    private volatile ConfigView current;
    /** 唯一待发布候选。 */
    private Candidate candidate;
    /** 在途任务 ID；关闭不会允许另一个任务进入。 */
    private String preparing;
    /** 永久封闭准入。 */
    private boolean closed;

    /** 构造不读取文件；初始集合必须由组合根在受管 IO 域加载。 */
    public ConfigLiveService(GameConfig initial, Executor executor, Supplier<GameConfig> loader, Clock clock) {
        this.executor = Objects.requireNonNull(executor); this.loader = Objects.requireNonNull(loader);
        this.clock = Objects.requireNonNull(clock); current = ConfigView.create(1, clock.instant(), initial);
    }
    /** 返回一个完整不可变集合；无 IO、线程安全、无状态变更。 */
    public ConfigView current() { return current; }
    /** 返回有序不可变状态快照；懒惰标记过期，不暴露数据或路径。 */
    public synchronized List<Task> tasks() { expire(); return List.copyOf(tasks.values()); }
    /** 当前候选安全表元数据；不返回候选记录值，不保留旧对象。 */
    public synchronized List<Map<String, String>> candidateTables() {
        expire();
        if (candidate == null) return List.of();
        return candidate.view().config().tables().stream().map(t -> Map.of(
                "table", t.tableName(), "sourceDigest", t.checksum(), "rows", Integer.toString(t.rowCount()))).toList();
    }
    /** 预演只检查准入，无加载、任务或审批变更。 */
    public synchronized boolean canPrepare() { return !closed && preparing == null && available() && tasks.size() < 256; }
    /** 准备立即返回 ID；加载失败仅改变任务状态，不改变 current。 */
    public synchronized String prepare(String key) {
        expire();
        if (!validKey(key) || !canPrepare()) return null;
        String id = UUID.randomUUID().toString();
        Instant now = clock.instant();
        Task task = new Task(id, key, Status.PREPARING, current.revision(), "", now, now.plusSeconds(600));
        tasks.put(id, task); preparing = id;
        try { executor.execute(() -> load(task)); }
        catch (RuntimeException failure) { finishFailed(task); }
        // 已产生任务，即使调度失败也必须作为已提交任务返回，不能伪装成无副作用拒绝。
        return id;
    }
    private void load(Task task) {
        try {
            ConfigView loaded = ConfigView.create(task.baseline(), clock.instant(), loader.get());
            synchronized (this) {
                preparing = null;
                if (closed) { replace(task, Status.DISCARDED, ""); return; }
                if (!task.expiresAt().isAfter(clock.instant())) { replace(task, Status.EXPIRED, loaded.contentDigest()); return; }
                if (loaded.contentDigest().equals(current.contentDigest())) { replace(task, Status.NO_CHANGE, loaded.contentDigest()); return; }
                Task ready = replace(task, Status.READY, loaded.contentDigest());
                candidate = new Candidate(ready, loaded);
            }
        } catch (RuntimeException failure) { finishFailed(task); }
        catch (Error failure) { finishFailed(task); throw failure; }
    }
    private synchronized void finishFailed(Task task) {
        preparing = null; replace(task, closed ? Status.DISCARDED : Status.FAILED, "");
    }
    private Task replace(Task task, Status status, String digest) {
        Task next = new Task(task.id(), task.key(), status, task.baseline(), digest, task.createdAt(), task.expiresAt());
        tasks.put(task.id(), next); return next;
    }
    private boolean available() { return candidate == null || !candidate.task().expiresAt().isAfter(clock.instant()); }
    private void expire() {
        if (candidate != null && available()) { replace(candidate.task(), Status.EXPIRED, candidate.task().digest()); candidate = null; }
    }
    /** 检查精确候选；预演不触碰审批消费。 */
    public synchronized boolean matches(String id, String digest, long revision) {
        return !closed && candidate != null && candidate.task().expiresAt().isAfter(clock.instant())
                && candidate.task().id().equals(id) && candidate.task().digest().equals(digest)
                && candidate.task().baseline() == revision && current.revision() == revision && revision < Long.MAX_VALUE;
    }
    /** 显式丢弃完整候选；返回 false 保证没有丢弃副作用。 */
    public synchronized boolean discard(String id) {
        if (closed || candidate == null || !candidate.task().id().equals(id)) return false;
        replace(candidate.task(), Status.DISCARDED, candidate.task().digest()); candidate = null; return true;
    }
    /** 预演查询，不触发过期状态写入。 */
    public synchronized boolean canDiscard(String id) {
        return !closed && candidate != null && candidate.task().id().equals(id)
                && candidate.task().expiresAt().isAfter(clock.instant());
    }
    /** 预演在共享维护屏障下检查完整候选，无发布或审批消费。 */
    public boolean canPublish(MaintenanceState maintenance, String id, String digest, long revision) {
        return maintenance.commitWhileEnabled(() -> matches(id, digest, revision));
    }
    /** 复核者签发精确配置意图；调用方已认证角色，token 不进入审计。 */
    public synchronized String approve(String id, String digest, long revision, String key) {
        if (!matches(id, digest, revision) || !validKey(key)) return null;
        approvals.values().removeIf(a -> !a.expires().isAfter(clock.instant()));
        if (approvals.size() >= 4096) return null;
        String token = UUID.randomUUID().toString();
        approvals.put(token, new Approval(id, digest, revision, key, candidate.task().expiresAt(), false));
        return token;
    }
    /** 授权允许已消费审批通过以查询幂等结果；实际提交仍拒绝重复消费。 */
    public synchronized boolean authorized(String token, String id, String digest, long revision, String key) {
        Approval a = approvals.get(token);
        return !closed && a != null && a.expires().isAfter(clock.instant()) && a.candidate().equals(id)
                && a.digest().equals(digest) && a.revision() == revision && a.key().equals(key);
    }
    /** 只验证 token 是否属于配置用途；完整意图由第二复核检查。 */
    public synchronized boolean hasApproval(String token) {
        Approval a = approvals.get(token); return !closed && a != null && a.expires().isAfter(clock.instant());
    }
    /** 锁顺序固定为维护屏障 → 配置锁；屏障内无文件 IO。 */
    public boolean publish(MaintenanceState maintenance, String token, String id, String digest, long revision, String key) {
        return maintenance.commitWhileEnabled(() -> commit(token, id, digest, revision, key));
    }
    private synchronized boolean commit(String token, String id, String digest, long revision, String key) {
        if (!matches(id, digest, revision) || !authorized(token, id, digest, revision, key)) return false;
        Approval a = approvals.get(token);
        if (a.used()) return false;
        ConfigView next = new ConfigView(revision + 1, current.schemaDigest(), digest, clock.instant(), candidate.view().config());
        approvals.put(token, new Approval(id, digest, revision, key, a.expires(), true));
        replace(candidate.task(), Status.PUBLISHED, digest);
        current = next; candidate = null; return true;
    }
    /** 永久封闭，不等待加载；迟到结果只能变为 DISCARDED。 */
    public synchronized void closeAdmission() {
        closed = true;
        if (candidate != null) { replace(candidate.task(), Status.DISCARDED, candidate.task().digest()); candidate = null; }
    }
    /** 固定幂等键语法，无 IO、线程安全。 */
    public static boolean validKey(String key) { return key != null && key.matches("[A-Za-z0-9._-]{1,128}"); }
}
''';
