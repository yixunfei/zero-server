package group.zn.zero.codegen.scaffold;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.channels.FileLock;
import java.nio.channels.OverlappingFileLockException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.StandardOpenOption;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;

/**
 * 对已生成的脚手架执行 plan/apply/rollback/migrate。
 *
 * <p>模板渲染、三路比较和文件提交被刻意分开：{@link #plan} 只读目标工程并返回可审阅的分类结果，
 * {@link #apply} 只写入已被计划认可的内容。提交前会在
 * {@code .zero/scaffold/transactions/<id>} 保存完整前像（before）与目标快照（after），
 * 提交失败时事务目录与状态文件保留，供 {@link #rollback} 恢复。</p>
 *
 * <p>用户修改过的 generated 文件一律视为冲突，{@code --force} 不能绕过；未知文件从不进入事务。
 * 线程安全性：同一工程的 apply/rollback/abort 通过工程级独占锁串行化；锁元数据写入协议版本、进程和获取时间，锁冲突返回稳定错误码。</p>
 *
 * @author zn
 */
public final class ScaffoldUpgradeService {

    /** 受控事务目录（相对工程根）。 */
    private static final String TRANSACTIONS = ".zero/scaffold/transactions";
    /** 最近一次事务指针（相对工程根）。 */
    private static final String LATEST = ".zero/scaffold/LATEST";
    /** 事务锁文件（相对工程根）。 */
    private static final String LOCK = ".zero/scaffold/upgrade.lock";
    /** 锁协议版本。 */
    private static final String LOCK_PROTOCOL = "zero-scaffold-lock/v1";
    /** 事务状态文件名。 */
    private static final String STATE = "state";
    /** 事务前像目录名。 */
    private static final String BEFORE = "before";
    /** 事务目标目录名。 */
    private static final String AFTER = "after";
    /** 变更状态：生成器版本变化、内容需更新。 */
    private static final String STATUS_CHANGED = "generator-changed";
    /** 变更状态：目标内容与当前一致，无需写入。 */
    private static final String STATUS_UNCHANGED = "unchanged-target";
    /** 变更状态：用户已修改且目标不同，必须人工处理。 */
    private static final String STATUS_CONFLICT = "conflict";
    /** 受控文件在新模板中缺失。 */
    private static final String STATUS_MISSING = "missing";
    /** 新模板新增的受控文件。 */
    private static final String STATUS_ADDED = "generator-added";

    /** 文件替换实现；默认原子移动，测试可注入失败以验证恢复。 */
    @FunctionalInterface
    interface FileReplacer {
        /**
         * 用 source 替换 destination。
         *
         * @param source 已完成写入的临时文件。
         * @param destination 目标文件。
         * @throws IOException 替换失败。
         */
        void replace(Path source, Path destination) throws IOException;
    }

    /** 文件提交策略。 */
    private final FileReplacer replacer;
    /** 与首次生成相同的显式组件目录。 */
    private final ScaffoldComponents components;

    /** 使用默认原子替换实现创建服务。 */
    public ScaffoldUpgradeService() {
        this(ScaffoldUpgradeService::atomicReplace);
    }

    /**
     * 使用自定义替换实现创建服务，供故障注入测试使用。
     *
     * @param replacer 文件替换实现。
     */
    ScaffoldUpgradeService(final FileReplacer replacer) {
        this(new ScaffoldComponents(ScaffoldCatalog.standard().capabilityModel()), replacer);
    }


    /**
     * 使用显式目录执行生成计划及升级；不创建资源，实例可并行读取。
     * @param components 与初次生成相同的目录，不可为空。
     * @throws NullPointerException 目录为空时抛出。
     */
    public ScaffoldUpgradeService(final ScaffoldComponents components) {
        this(components, ScaffoldUpgradeService::atomicReplace);
    }

    private ScaffoldUpgradeService(final ScaffoldComponents components, final FileReplacer replacer) {
        this.components = Objects.requireNonNull(components, "components");
        this.replacer = Objects.requireNonNull(replacer, "replacer");
    }

    /**
     * 计算升级计划；不写目标工程。
     *
     * @param request 生成请求；其输出目录应为已有工程。
     * @return 稳定排序的变更计划，包含渲染内容与冲突列表。
     * @throws IOException 读取目标或渲染模板失败。
     */
    public ScaffoldChangePlan plan(final ProjectScaffoldRequest request) throws IOException {
        Objects.requireNonNull(request, "request");
        Path target = request.outputDirectory();
        if (Files.exists(target.resolve(ScaffoldCreationTransaction.JOURNAL))) {
            throw new ScaffoldUpgradeException("SCAFFOLD-CREATE-RECOVERY-REQUIRED", "先使用 --rollback 完成首建恢复");
        }
        if (!Files.isDirectory(target) || !Files.isRegularFile(target.resolve(ScaffoldOwnershipManifest.PATH))) {
            return ScaffoldChangePlan.migrationRequired(
                    "zero-scaffold.json 不存在；请在新目录初始化，或先执行显式 migrate");
        }
        ScaffoldOwnershipManifest manifest = ScaffoldOwnershipManifest.read(target).orElseThrow();
        if (!manifest.isUsable()) {
            return ScaffoldChangePlan.migrationRequired(
                    manifest.migrationReason().orElse("ownership manifest 不可用"));
        }
        if (!manifest.matchesCatalog(components.catalogId())) {
            throw new ScaffoldUpgradeException("SCAFFOLD-CATALOG-MISMATCH",
                    "升级必须显式传入初次生成的组件目录；请检查 --catalog");
        }
        Path scratch = Files.createTempDirectory("zero-scaffold-plan-");
        try {
            Path rendered = scratch.resolve("rendered");
            new ProjectScaffoldGenerator(components)
                    .renderProject(copyTo(request, rendered));
            return compare(target, rendered, manifest);
        } finally {
            deleteTree(scratch);
        }
    }

    /**
     * 应用无冲突计划，并保存可回滚快照。
     *
     * @param request 生成请求。
     * @return 已提交的事务摘要。
     * @throws IOException 快照或替换失败；失败时事务目录与恢复指针保留。
     */
    public ScaffoldTransaction apply(final ProjectScaffoldRequest request) throws IOException {
        Path target = request.outputDirectory();
        try (UpgradeLock ignored = acquireLock(target)) {
            requireSettledTransaction(target);
            ScaffoldChangePlan plan = plan(request);
            if (plan.requiresMigration()) {
                throw new ScaffoldUpgradeException("SCAFFOLD-MIGRATION-REQUIRED", plan.reason());
            }
            if (plan.hasConflicts()) {
                throw new ScaffoldUpgradeException("SCAFFOLD-CONFLICT",
                        "以下受控文件已被修改，需人工合并: " + String.join(", ", plan.conflicts()));
            }
            Path transaction = target.resolve(TRANSACTIONS).resolve(UUID.randomUUID().toString());
            Path before = transaction.resolve(BEFORE);
            Path after = transaction.resolve(AFTER);
            Files.createDirectories(before);
            Files.createDirectories(after);
            writeState(transaction, "PREPARED");
            List<String> paths = plan.writePaths();
            try {
                snapshot(target, before, paths);
                stage(after, plan, paths);
                // 目标改写前先发布可恢复指针；之后任意崩溃均可定位原始快照。
                atomicWriteString(target.resolve(LATEST), transaction.getFileName() + System.lineSeparator());
                writeState(transaction, "COMMITTING");
                commit(after, target, paths);
                writeState(transaction, "COMMITTED");
                return new ScaffoldTransaction(transaction.getFileName().toString(), transaction, "COMMITTED", paths);
            } catch (IOException | RuntimeException failure) {
                writeState(transaction, "RECOVERY_REQUIRED");
                throw failure;
            }
        }
    }

    /**
     * 回滚最近一次事务，仅恢复该事务声明的受控文件。
     *
     * @param target 工程根目录。
     * @return 回滚的事务 ID。
     * @throws IOException 指针或快照缺失、恢复失败。
     */
    public String rollback(final Path target) throws IOException {
        try (UpgradeLock ignored = acquireLock(target)) {
            if (ScaffoldCreationTransaction.recoverLocked(target)) return "creation-recovered";
            return rollbackLocked(target);
        }
    }

    private String rollbackLocked(final Path target) throws IOException {
        Path transaction = locateLatest(target);
        Path before = transaction.resolve(BEFORE);
        Path after = transaction.resolve(AFTER);
        ScaffoldCreationTransaction.validate(before);
        ScaffoldCreationTransaction.validate(after);
        if (!Files.isDirectory(before) || !Files.isDirectory(after)) {
            throw new ScaffoldUpgradeException("SCAFFOLD-ROLLBACK-NOT-FOUND", "事务快照缺失: " + transaction);
        }
        String state = readState(transaction);
        if (state.equals("ROLLED_BACK")) {
            return transaction.getFileName().toString();
        }
        if (!Set.of("COMMITTED", "RECOVERY_REQUIRED", "COMMITTING", "PREPARED").contains(state)) {
            throw new ScaffoldUpgradeException("SCAFFOLD-ROLLBACK-INVALID", "事务状态不可回滚: " + state);
        }

        // 整批预检必须在第一次改写前完成，归属清单最后恢复，便于中断后重试。
        var rollback = ScaffoldRollbackPlan.prepare(target, before, after);
        for (String relative : rollback.restore()) {
            replaceFromSnapshot(before.resolve(relative), target.resolve(relative), ScaffoldUpgradeService::atomicReplace);
        }
        for (String relative : rollback.remove()) {
            Files.deleteIfExists(target.resolve(relative));
        }
        replaceFromSnapshot(before.resolve(ScaffoldOwnershipManifest.PATH),
                target.resolve(ScaffoldOwnershipManifest.PATH), ScaffoldUpgradeService::atomicReplace);
        writeState(transaction, "ROLLED_BACK");
        return transaction.getFileName().toString();
    }

    /**
     * 放弃尚未成功提交的事务：仅允许对 {@code PREPARED}/{@code COMMITTING}/{@code RECOVERY_REQUIRED}
     * 状态执行，行为等同回滚但拒绝已提交的事务。
     *
     * @param target 工程根目录。
     * @return 被放弃的事务 ID。
     * @throws IOException 指针或快照缺失、恢复失败。
     */
    public String abort(final Path target) throws IOException {
        try (UpgradeLock ignored = acquireLock(target)) {
            Path transaction = locateLatest(target);
            String state = readState(transaction);
            if (state.equals("COMMITTED")) {
                throw new ScaffoldUpgradeException("SCAFFOLD-ABORT-NOT-ALLOWED",
                        "最近事务已提交，请使用 --rollback 显式回滚");
            }
            return rollbackLocked(target);
        }
    }

    /**
     * 显式迁移旧 manifest 的元数据；不覆盖任何生成文件。
     *
     * @param target 工程根目录。
     * @return 迁移后的 manifest 文本。
     * @throws IOException 读取或写回 manifest 失败。
     */
    public String migrate(final Path target) throws IOException {
        Path manifestPath = target.resolve(ScaffoldOwnershipManifest.PATH);
        if (!Files.isRegularFile(manifestPath)) {
            throw new ScaffoldUpgradeException("SCAFFOLD-MIGRATION-REQUIRED", "zero-scaffold.json 不存在");
        }
        try (UpgradeLock ignored = acquireLock(target)) {
            requireSettledTransaction(target);
            ScaffoldCreationTransaction.validate(manifestPath);
            ScaffoldOwnershipManifest manifest = ScaffoldOwnershipManifest.parse(
                    Files.readString(manifestPath, StandardCharsets.UTF_8));
            if (manifest.schemaVersion() > ScaffoldOwnershipManifest.CURRENT_SCHEMA_VERSION
                    || manifest.files().isEmpty() || !manifest.rejectedEntries().isEmpty()) {
                throw new ScaffoldUpgradeException("SCAFFOLD-MIGRATION-INVALID",
                        "归属版本或文件记录无法采用，请先核对清单。");
            }
            String marker = manifest.migrated(adopt(target, manifest));
            Path staged = Files.createTempFile(target, ".zero-manifest-", ".tmp");
            try {
                Files.writeString(staged, marker, StandardCharsets.UTF_8);
                atomicReplace(staged, manifestPath);
            } finally {
                Files.deleteIfExists(staged);
            }
            return marker;
        }
    }

    private List<ScaffoldOwnershipManifest.OwnedFile> adopt(
            final Path target, final ScaffoldOwnershipManifest manifest) throws IOException {
        List<ScaffoldOwnershipManifest.OwnedFile> adopted = new ArrayList<>();
        for (ScaffoldOwnershipManifest.OwnedFile entry : manifest.files().values()) {
            String hash;
            try {
                hash = entry.path().equals(ScaffoldOwnershipManifest.PATH)
                        ? ScaffoldOwnershipManifest.SELF_HASH
                        : ScaffoldOwnershipManifest.hashFile(
                                ScaffoldOwnershipManifest.resolveWithin(target, entry.path()));
            } catch (IOException failure) {
                throw new ScaffoldUpgradeException("SCAFFOLD-MIGRATION-INVALID",
                        "ownership 文件不存在或不可读取: " + entry.path());
            }
            adopted.add(new ScaffoldOwnershipManifest.OwnedFile(
                    entry.path(), entry.owner(), entry.template(), hash));
        }
        return adopted;
    }

    private ScaffoldChangePlan compare(
            final Path target, final Path rendered, final ScaffoldOwnershipManifest manifest) throws IOException {
        Map<String, String> contents = new LinkedHashMap<>();
        List<ScaffoldChangePlan.Change> changes = new ArrayList<>();
        List<String> conflicts = new ArrayList<>();
        List<ScaffoldOwnershipManifest.OwnedFile> userFiles = new ArrayList<>();
        for (ScaffoldOwnershipManifest.OwnedFile entry : manifest.files().values()) {
            String relative = entry.path();
            if (relative.equals(ScaffoldOwnershipManifest.PATH)) {
                continue;
            }
            Path generated = rendered.resolve(relative);
            if (!entry.generated()) {
                // 用户扩展不参与升级。如果新模板占用其路径，即使文件字节相同也不能接管。
                if (Files.exists(generated)) {
                    conflicts.add(relative);
                    changes.add(new ScaffoldChangePlan.Change(relative, STATUS_CONFLICT, entry.sha256(), ""));
                } else {
                    userFiles.add(entry);
                }
                continue;
            }
            if (!Files.isRegularFile(generated)) {
                changes.add(new ScaffoldChangePlan.Change(relative, STATUS_MISSING, entry.sha256(), ""));
                if (Files.isRegularFile(target.resolve(relative))) {
                    conflicts.add(relative);
                }
                continue;
            }
            String content = Files.readString(generated, StandardCharsets.UTF_8);
            String targetHash = ScaffoldOwnershipManifest.hashContent(content);
            Path current = target.resolve(relative);
            String currentHash = Files.isRegularFile(current) ? ScaffoldOwnershipManifest.hashFile(current) : "";
            if (currentHash.equals(entry.sha256())) {
                if (!currentHash.equals(targetHash)) {
                    contents.put(relative, content);
                    changes.add(new ScaffoldChangePlan.Change(relative, STATUS_CHANGED, entry.sha256(), targetHash));
                }
            } else if (currentHash.equals(targetHash)) {
                changes.add(new ScaffoldChangePlan.Change(relative, STATUS_UNCHANGED, entry.sha256(), targetHash));
            } else {
                conflicts.add(relative);
                changes.add(new ScaffoldChangePlan.Change(relative, STATUS_CONFLICT, entry.sha256(), targetHash));
            }
        }
        try (var stream = Files.walk(rendered)) {
            for (Path file : stream.filter(Files::isRegularFile).toList()) {
                String relative = rendered.relativize(file).toString().replace('\\', '/');
                if (relative.equals(ScaffoldOwnershipManifest.PATH) || manifest.files().containsKey(relative)) {
                    continue;
                }
                String content = Files.readString(file, StandardCharsets.UTF_8);
                String targetHash = ScaffoldOwnershipManifest.hashContent(content);
                Path current = target.resolve(relative);
                if (Files.notExists(current)) {
                    contents.put(relative, content);
                    changes.add(new ScaffoldChangePlan.Change(relative, STATUS_ADDED, "", targetHash));
                } else {
                    conflicts.add(relative);
                    changes.add(new ScaffoldChangePlan.Change(relative, STATUS_CONFLICT, "", targetHash));
                }
            }
        }
        String marker = Files.readString(rendered.resolve(ScaffoldOwnershipManifest.PATH), StandardCharsets.UTF_8);
        if (!userFiles.isEmpty()) {
            // 新模板不知道用户自行登记的扩展。只带回原归属记录，不读取或重新认领扩展内容。
            var next = ScaffoldOwnershipManifest.parse(marker);
            if (!next.isUsable()) throw new IOException("新模板的归属清单无效");
            userFiles.addAll(next.files().values());
            marker = next.migrated(userFiles);
        }
        contents.put(ScaffoldOwnershipManifest.PATH, marker);
        changes.sort(Comparator.comparing(ScaffoldChangePlan.Change::path));
        return new ScaffoldChangePlan(changes, conflicts, "", contents);
    }

    private void snapshot(final Path target, final Path before, final List<String> paths) throws IOException {
        for (String relative : paths) {
            Path current = ScaffoldOwnershipManifest.resolveWithin(target, relative);
            ScaffoldCreationTransaction.validate(current);
            if (Files.isRegularFile(current)) {
                copy(current, ScaffoldOwnershipManifest.resolveWithin(before, relative));
            }
        }
    }

    private void stage(final Path after, final ScaffoldChangePlan plan, final List<String> paths) throws IOException {
        for (String relative : paths) {
            String content = plan.rendered().get(relative);
            if (content == null) {
                continue;
            }
            Path staged = ScaffoldOwnershipManifest.resolveWithin(after, relative);
            Files.createDirectories(staged.getParent());
            Files.writeString(staged, content, StandardCharsets.UTF_8);
        }
    }

    private void commit(final Path after, final Path target, final List<String> paths) throws IOException {
        for (String relative : paths) {
            Path staged = ScaffoldOwnershipManifest.resolveWithin(after, relative);
            if (Files.isRegularFile(staged)) {
                Path destination = ScaffoldOwnershipManifest.resolveWithin(target, relative);
                ScaffoldCreationTransaction.validate(destination);
                replaceFromSnapshot(staged, destination, replacer);
            }
        }
    }

    /** 原子移动只消费临时副本，提交和回滚中断后仍可按两份快照重试。 */
    private static void replaceFromSnapshot(
            final Path source, final Path destination, final FileReplacer replacement) throws IOException {
        Files.createDirectories(destination.getParent());
        Path temporary = Files.createTempFile(destination.getParent(), ".zero-atomic-", ".tmp");
        try {
            copy(source, temporary);
            replacement.replace(temporary, destination);
        } finally {
            Files.deleteIfExists(temporary);
        }
    }

    /** 失败事务的 LATEST 是恢复入口，在回滚前不能被下一次写入覆盖。 */
    private void requireSettledTransaction(final Path target) throws IOException {
        if (Files.notExists(target.resolve(LATEST))) return;
        String state = readState(locateLatest(target));
        if (!state.equals("COMMITTED") && !state.equals("ROLLED_BACK")) {
            throw new ScaffoldUpgradeException("SCAFFOLD-RECOVERY-REQUIRED", "请先用 --rollback 恢复上一次升级");
        }
    }

    private Path locateLatest(final Path target) throws IOException {
        Path pointer = target.resolve(LATEST);
        ScaffoldCreationTransaction.validate(pointer);
        if (!Files.isRegularFile(pointer)) {
            throw new ScaffoldUpgradeException("SCAFFOLD-ROLLBACK-NOT-FOUND", "没有可回滚的事务指针");
        }
        String id = Files.readString(pointer, StandardCharsets.UTF_8).trim();
        Path root = target.resolve(TRANSACTIONS).normalize();
        if (id.isEmpty()) {
            throw new ScaffoldUpgradeException("SCAFFOLD-ROLLBACK-INVALID", "事务指针为空");
        }
        Path transaction = root.resolve(id).normalize();
        ScaffoldCreationTransaction.validate(transaction);
        if (!transaction.startsWith(root) || transaction.getParent() == null
                || !transaction.getParent().equals(root) || !Files.isDirectory(transaction)) {
            throw new ScaffoldUpgradeException("SCAFFOLD-ROLLBACK-INVALID", "事务指针无效: " + id);
        }
        return transaction;
    }

    private ProjectScaffoldRequest copyTo(final ProjectScaffoldRequest request, final Path output) {
        return new ProjectScaffoldRequest(request.projectName(), request.packageName(), output,
                request.zeroVersion(), request.template(), request.templateRoot(), request.selectedFromKeywords(),
                request.components(), false, request.selections());
    }

    private static void atomicReplace(final Path source, final Path destination) throws IOException {
        Files.createDirectories(destination.getParent());
        try {
            Files.move(source, destination, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
        } catch (java.nio.file.AtomicMoveNotSupportedException unsupported) {
            Files.move(source, destination, StandardCopyOption.REPLACE_EXISTING);
        }
        if (destination.getFileName().toString().equals("mvnw")) ScaffoldWrapper.executable(destination);
    }

    static void atomicWriteString(final Path destination, final String value) throws IOException {
        Files.createDirectories(destination.getParent());
        Path staged = Files.createTempFile(destination.getParent(), ".zero-atomic-", ".tmp");
        try {
            Files.writeString(staged, value, StandardCharsets.UTF_8);
            atomicReplace(staged, destination);
        } finally {
            Files.deleteIfExists(staged);
        }
    }

    static UpgradeLock acquireLock(final Path target) throws IOException {
        Path path = target.resolve(LOCK);
        ScaffoldCreationTransaction.validate(path);
        Files.createDirectories(path.getParent());
        FileChannel channel = FileChannel.open(path, StandardOpenOption.CREATE, StandardOpenOption.WRITE);
        try {
            FileLock lock = channel.tryLock();
            if (lock == null) {
                channel.close();
                throw new ScaffoldUpgradeException("SCAFFOLD-UPGRADE-LOCKED", "工程正在被另一个升级事务使用: " + path);
            }
            String metadata = LOCK_PROTOCOL + "\nprocess=" + ProcessHandle.current().pid()
                    + "\nthread=" + Thread.currentThread().getName() + "\nacquiredAt=" + java.time.Instant.now() + "\n";
            channel.truncate(0);
            channel.write(ByteBuffer.wrap(metadata.getBytes(StandardCharsets.UTF_8)));
            channel.force(true);
            return new UpgradeLock(channel, lock);
        } catch (OverlappingFileLockException | IOException failure) {
            channel.close();
            if (failure instanceof OverlappingFileLockException) {
                throw new ScaffoldUpgradeException("SCAFFOLD-UPGRADE-LOCKED", "当前 JVM 已持有工程升级锁: " + path);
            }
            throw failure;
        }
    }

    /** 首建与升级共用的工程锁。 */
    record UpgradeLock(FileChannel channel, FileLock lock) implements AutoCloseable {
        @Override
        public void close() throws IOException {
            try {
                lock.release();
            } finally {
                channel.close();
            }
        }
    }

    private static void copy(final Path source, final Path destination) throws IOException {
        Files.createDirectories(destination.getParent());
        Files.copy(source, destination, StandardCopyOption.REPLACE_EXISTING);
    }

    private static String readState(final Path transaction) throws IOException {
        Path state = transaction.resolve(STATE);
        return Files.isRegularFile(state) ? Files.readString(state, StandardCharsets.UTF_8).trim() : "";
    }

    private static void writeState(final Path transaction, final String value) throws IOException {
        atomicWriteString(transaction.resolve(STATE), value + System.lineSeparator());
    }


    private static void deleteTree(final Path root) throws IOException {
        if (!Files.exists(root)) {
            return;
        }
        List<Path> paths;
        try (var stream = Files.walk(root)) {
            paths = stream.sorted(Comparator.reverseOrder()).toList();
        }
        for (Path path : paths) {
            Files.deleteIfExists(path);
        }
    }

    /**
     * 一次升级事务的摘要。
     *
     * @param id 事务 ID。
     * @param directory 事务目录。
     * @param state 事务状态：{@code COMMITTED}/{@code ROLLED_BACK}/{@code RECOVERY_REQUIRED}。
     * @param paths 该事务涉及的受控相对路径，不可变且有序。
     * @author zn
     */
    public record ScaffoldTransaction(String id, Path directory, String state, List<String> paths) {
        public ScaffoldTransaction {
            paths = List.copyOf(paths);
        }
    }

    /**
     * 升级计划与冲突摘要。
     *
     * @param changes 稳定排序的单文件分类结果，不可变。
     * @param conflicts 需要人工处理的相对路径，不可变。
     * @param reason 需要迁移的原因；为空表示可执行 apply。
     * @param rendered 计划认可的最终内容（相对路径到文本），仅内存使用，不打印。
     * @author zn
     */
    public record ScaffoldChangePlan(
            List<Change> changes, List<String> conflicts, String reason, Map<String, String> rendered) {

        public ScaffoldChangePlan {
            changes = List.copyOf(changes);
            conflicts = List.copyOf(conflicts);
            rendered = Map.copyOf(rendered);
        }

        /** @return 是否存在用户修改冲突。 */
        public boolean hasConflicts() {
            return !conflicts.isEmpty();
        }

        /** @return 是否必须先执行显式迁移。 */
        public boolean requiresMigration() {
            return reason != null && !reason.isBlank();
        }

        /** @return apply 需要写入的受控路径；始终包含 manifest。 */
        public List<String> writePaths() {
            List<String> paths = new ArrayList<>();
            for (Change change : changes) {
                if (change.status().equals(STATUS_CHANGED) || change.status().equals(STATUS_ADDED)) {
                    paths.add(change.path());
                }
            }
            if (!paths.contains(ScaffoldOwnershipManifest.PATH)) {
                paths.add(ScaffoldOwnershipManifest.PATH);
            }
            return List.copyOf(paths);
        }

        /** @return 一行式摘要，供 CLI 与证据记录使用。 */
        public String summary() {
            long changed = changes.stream().filter(change -> change.status().equals(STATUS_CHANGED)
                    || change.status().equals(STATUS_ADDED)).count();
            return "changes=" + changed + "|conflicts=" + conflicts.size();
        }

        static ScaffoldChangePlan migrationRequired(final String reason) {
            return new ScaffoldChangePlan(List.of(), List.of(), reason, Map.of());
        }

        /**
         * 单文件三路分类。
         *
         * @param path 相对路径。
         * @param status 新增、更新、与目标相同、模板中缺失或发生冲突。是否阻止升级以计划的冲突列表为准。
         * @param baseHash 上一个成功 manifest 的基线摘要。
         * @param targetHash 本次渲染内容的摘要。
         * @author zn
         */
        public record Change(String path, String status, String baseHash, String targetHash) {
        }
    }

    /** 可被 CLI 映射为稳定退出码的升级错误。 */
    public static final class ScaffoldUpgradeException extends IllegalStateException {

        /** 错误码，形如 {@code SCAFFOLD-CONFLICT}。 */
        private final String code;

        /**
         * 创建升级错误。
         *
         * @param code 稳定错误码。
         * @param message 修复建议。
         */
        public ScaffoldUpgradeException(final String code, final String message) {
            super(code + "|" + message);
            this.code = code;
        }

        /** @return 稳定错误码。 */
        public String code() {
            return code;
        }
    }
}
