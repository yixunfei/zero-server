package group.zn.zero.hotupdate.activity;

import java.util.Objects;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.Consumer;

/**
 * 活动插件及其隔离 ClassLoader 的受管句柄。
 *
 * @author zn
 */
public final class ActivityPluginHandle implements AutoCloseable {

    private final ActivityPluginManifest manifest;
    private final ActivityPlugin plugin;
    private final AutoCloseable loader;
    private final AtomicBoolean closed = new AtomicBoolean();
    private Consumer<ActivityPluginHandle> onClosed;

    /**
     * 创建已启动句柄。
     *
     * @param manifest 发布清单；不可为空。
     * @param plugin 插件实例；不可为空。
     * @param loader ClassLoader 资源；不可为空。
     */
    public ActivityPluginHandle(
            final ActivityPluginManifest manifest,
            final ActivityPlugin plugin,
            final AutoCloseable loader) {
        this(manifest, plugin, loader, null);
    }

    ActivityPluginHandle(final ActivityPluginManifest manifest, final ActivityPlugin plugin,
            final AutoCloseable loader, final Consumer<ActivityPluginHandle> onClosed) {
        this.manifest = Objects.requireNonNull(manifest, "manifest");
        this.plugin = Objects.requireNonNull(plugin, "plugin");
        this.loader = Objects.requireNonNull(loader, "loader");
        this.onClosed = onClosed;
    }

    /** @return 发布清单；不可变。 */
    public ActivityPluginManifest manifest() { return manifest; }

    /** @return 插件实例；调用方不得绕过 close 生命周期。 */
    public ActivityPlugin plugin() { return plugin; }

    /**
     * 停止并关闭插件与 ClassLoader，操作幂等。
     *
     * @throws Exception 插件或 ClassLoader 释放失败时抛出。
     */
    @Override
    public void close() throws Exception {
        if (!closed.compareAndSet(false, true)) {
            return;
        }
        Throwable failure = null;
        try {
            plugin.stop();
        } catch (RuntimeException | Error exception) {
            failure = exception;
        }
        try {
            plugin.close();
        } catch (Exception | Error exception) {
            failure = combine(failure, exception);
        }
        try {
            loader.close();
        } catch (Exception | Error exception) {
            failure = combine(failure, exception);
        } finally {
            if (onClosed != null) onClosed.accept(this);
            onClosed = null;
        }
        if (failure instanceof Error error) throw error;
        if (failure instanceof Exception exception) throw exception;
    }

    static Throwable combine(final Throwable first, final Throwable next) {
        if (first == null || first == next) return next;
        if (next instanceof Error && !(first instanceof Error)) {
            next.addSuppressed(first);
            return next;
        }
        first.addSuppressed(next);
        return first;
    }
}
