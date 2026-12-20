package group.zn.zero.codegen.scaffold;

import group.zn.zero.codegen.scaffold.ScaffoldUpgradeService.ScaffoldUpgradeException;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.TreeSet;

/**
 * 回滚前只读核对两份归属清单与实际文件。备份丢失不能当成“原来没有这个文件”。
 *
 * @param restore 需从原始快照恢复的路径，不含最后单独恢复的清单。
 * @param remove 本次新增且仍与生成内容一致的文件。
 * @author zn
 */
record ScaffoldRollbackPlan(List<String> restore, List<String> remove) {

    private static final String MANIFEST = ScaffoldOwnershipManifest.PATH;

    /** 同时接受当前文件已被上次中断的回滚恢复的情况。 */
    static ScaffoldRollbackPlan prepare(final Path target, final Path before, final Path after) throws IOException {
        Path current = checked(target, MANIFEST);
        Path original = checked(before, MANIFEST);
        Path staged = checked(after, MANIFEST);
        var previous = manifest(before);
        // 旧版提交会移走 after 中的文件，最后才移走清单。此时只能用已安装的清单核对摘要。
        boolean installed = Files.notExists(staged);
        if (!Files.isRegularFile(current) || (!installed && Files.mismatch(current, staged) != -1
                && Files.mismatch(current, original) != -1)) {
            throw conflict(MANIFEST);
        }
        var next = manifest(installed ? target : after);
        Set<String> paths = new TreeSet<>();
        collectPaths(before, paths);
        collectPaths(after, paths);
        paths.remove(MANIFEST);
        List<String> restore = new ArrayList<>();
        List<String> remove = new ArrayList<>();
        for (String path : paths) {
            var base = previous.files().get(path);
            var update = next.files().get(path);
            Path backup = checked(before, path);
            Path destination = checked(target, path);
            if (update == null || !update.generated() || (base != null && !base.generated())) {
                throw conflict(path);
            }
            if (base == null) {
                if (!Files.notExists(backup)) throw conflict(path);
                if (Files.notExists(destination)) continue;
                if (!matches(destination, update.sha256())) throw conflict(path);
                remove.add(path);
            } else {
                if (!matches(backup, base.sha256())) throw conflict(path);
                if (matches(destination, base.sha256())) continue;
                if (!matches(destination, update.sha256())) throw conflict(path);
                restore.add(path);
            }
        }
        return new ScaffoldRollbackPlan(List.copyOf(restore), List.copyOf(remove));
    }

    private static void collectPaths(final Path root, final Set<String> paths) throws IOException {
        try (var stream = Files.walk(root)) {
            for (Path file : stream.filter(Files::isRegularFile).toList()) {
                ScaffoldCreationTransaction.validate(file);
                paths.add(root.relativize(file).toString().replace('\\', '/'));
            }
        }
    }

    private static ScaffoldOwnershipManifest manifest(final Path root) throws IOException {
        return ScaffoldOwnershipManifest.read(root).filter(ScaffoldOwnershipManifest::isUsable)
                .orElseThrow(() -> conflict(MANIFEST));
    }

    private static Path checked(final Path root, final String relative) throws IOException {
        Path path = ScaffoldOwnershipManifest.resolveWithin(root, relative);
        ScaffoldCreationTransaction.validate(path);
        return path;
    }

    private static boolean matches(final Path file, final String hash) throws IOException {
        return Files.isRegularFile(file) && ScaffoldOwnershipManifest.hashFile(file).equals(hash);
    }

    private static ScaffoldUpgradeException conflict(final String path) {
        return new ScaffoldUpgradeException("SCAFFOLD-CONFLICT", "文件或事务快照已变化，请先核对: " + path);
    }
}
