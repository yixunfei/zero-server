const serviceCsvReloadJava = r'''package group.zn.zero.prototype;

import group.zn.zero.prototype.config.ConfigView;
import java.util.concurrent.CompletionStage;

/** 所属职责的 CSV 整包读写入口。返回的快照可跨线程持有。 @author zn */
public interface ServiceCsvReload {
    /** @return 当前完整快照。无文件 IO，已借出的旧版本可继续读取。 */
    ConfigView current();

    /** 仅按指定版本申请刷新，实际加载使用所属模块的固定目录和受管 IO。
     * @param expectedRevision 调用者已读取的当前版本。
     * @return 刷新结果及作出决定时的完整快照。取消观察不会停止实际加载。
     * 续段不得阻塞等待该资源关闭。
     */
    CompletionStage<Result> refresh(long expectedRevision);

    /** 刷新结果。除 UPDATED 外均保留已发布版本。 */
    enum Status { UPDATED, UNCHANGED, STALE, BUSY, INVALID_PACKAGE, UNAVAILABLE, CLOSED }

    /** @param status 操作终态或准入拒绝。 @param view 作出该决定时的完整快照。 */
    record Result(Status status, ConfigView view) { }
}
''';

const serviceCsvReloadRuntimeJava = r'''package group.zn.zero.prototype;

import group.zn.zero.prototype.config.ConfigView;
import group.zn.zero.prototype.config.GameConfig;
import group.zn.zero.runtime.bootstrap.CloseSequence;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.time.Duration;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.RejectedExecutionException;

/** 所有刷新资源由应用持有。每个模块一个在途加载，关闭前统一封住准入。 @author zn */
final class ServiceCsvReloadRuntime implements AutoCloseable {
    private final Map<String, Map<String, ServiceCsvReload>> byOwner = new LinkedHashMap<>();
    private final Map<String, Slot> slots = new LinkedHashMap<>();

    void attach(final Map<String, ServiceCsvConfigRuntime.Source> sources) {
        sources.forEach((id, source) -> {
            var slot = new Slot(id, source);
            slots.put(id, slot);
            byOwner.computeIfAbsent(source.owner(), ignored -> new LinkedHashMap<>()).put(id, slot);
        });
    }

    Map<String, ServiceCsvReload> forService(final String owner) {
        return Map.copyOf(byOwner.getOrDefault(owner, Map.of()));
    }

    void start() { slots.values().forEach(Slot::enable); }

    void seal() { slots.values().forEach(Slot::seal); }

    @Override public void close() {
        seal();
        new CloseSequence(slots.values().stream().map(CloseSequence::once)
                .toArray(CloseSequence.Action[]::new)).close();
    }

    /** 一个固定来源的快照发布边界，由唯一职责借用。 */
    static final class Slot implements ServiceCsvReload, AutoCloseable {
        private final ZeroRuntimeExecutors execution;
        private final java.util.function.Supplier<GameConfig> loader;
        private volatile ConfigView current;
        private boolean ready;
        private boolean closed;
        private boolean loading;

        Slot(final String id, final ServiceCsvConfigRuntime.Source source) {
            this(id, source.initial(), source.drainMillis(),
                    () -> GameConfig.loadOnManagedIo(source.directory(), source.policy()));
        }

        Slot(final String id, final GameConfig initial, final int drainMillis,
                final java.util.function.Supplier<GameConfig> loader) {
            this.current = ConfigView.create(1, Instant.now(), initial);
            this.loader = loader;
            this.execution = ZeroRuntimeExecutors.remoteIo("csv-reload-" + id, Duration.ofMillis(drainMillis));
        }

        synchronized void enable() { if (!closed) ready = true; }

        synchronized void seal() { closed = true; }

        @Override public ConfigView current() { return current; }

        @Override public synchronized CompletionStage<Result> refresh(final long expectedRevision) {
            if (closed) return completed(Status.CLOSED);
            if (!ready) return completed(Status.UNAVAILABLE);
            if (current.revision() != expectedRevision || expectedRevision == Long.MAX_VALUE) return completed(Status.STALE);
            if (loading) return completed(Status.BUSY);
            loading = true;
            var result = new CompletableFuture<Result>();
            try {
                execution.remoteIoExecutor().execute(() -> load(result, expectedRevision + 1));
            } catch (RejectedExecutionException failure) {
                loading = false;
                return completed(Status.UNAVAILABLE);
            }
            return result.minimalCompletionStage();
        }

        private CompletionStage<Result> completed(final Status status) {
            return CompletableFuture.completedStage(new Result(status, current));
        }

        private void load(final CompletableFuture<Result> result, final long nextRevision) {
            final ConfigView candidate;
            try {
                candidate = ConfigView.create(nextRevision, Instant.now(), loader.get());
            } catch (RuntimeException invalid) {
                result.complete(finish(null));
                return;
            } catch (Error fatal) {
                finish(null);
                result.completeExceptionally(fatal);
                throw fatal;
            }
            result.complete(finish(candidate));
        }

        private synchronized Result finish(final ConfigView candidate) {
            loading = false;
            if (closed) return new Result(Status.CLOSED, current);
            if (candidate == null) return new Result(Status.INVALID_PACKAGE, current);
            if (candidate.contentDigest().equals(current.contentDigest())) return new Result(Status.UNCHANGED, current);
            current = candidate;
            return new Result(Status.UPDATED, current);
        }

        @Override public void close() {
            seal();
            execution.close();
        }
    }
}
''';
