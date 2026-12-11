package group.zn.zero.hotupdate.activity;

import java.io.IOException;
import java.net.URL;
import java.net.URLClassLoader;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Objects;
import java.util.function.Predicate;

/**
 * 基于 URLClassLoader 的受管活动插件加载器。
 *
 * <p>该实现只提供隔离和生命周期边界，不代替签名服务；加载前由 trustPolicy 校验清单，
 * 生产环境应在 policy 中验证发布签名和内容摘要。
 *
 * @author zn
 */
public final class ClassLoaderActivityPluginLoader implements ActivityPluginLoader {

    private final Predicate<ActivityPluginManifest> trustPolicy;
    private final List<ActivityPluginHandle> handles = new ArrayList<>();
    /** 生命周期关闭后拒绝重新加载；由实例锁保护。 */
    private boolean closed;

    /**
     * 创建插件加载器。
     *
     * @param trustPolicy 清单信任策略；不可为空。
     */
    public ClassLoaderActivityPluginLoader(final Predicate<ActivityPluginManifest> trustPolicy) {
        this.trustPolicy = Objects.requireNonNull(trustPolicy, "trustPolicy");
    }

    /** @see ActivityPluginLoader#load(ActivityPluginManifest, List) */
    @Override
    public synchronized ActivityPluginHandle load(
            final ActivityPluginManifest manifest,
            final List<Path> artifacts) {
        Objects.requireNonNull(manifest, "manifest");
        Objects.requireNonNull(artifacts, "artifacts");
        if (closed) throw new IllegalStateException("activity loader is closed");
        if (!trustPolicy.test(manifest)) {
            throw new SecurityException("activity plugin manifest was rejected by trust policy");
        }
        URLClassLoader classLoader = createClassLoader(artifacts);
        ActivityPluginHandle handle = null;
        try {
            Class<?> type = Class.forName(manifest.entryClass(), false, classLoader);
            if (type.getClassLoader() != classLoader) {
                throw new IllegalArgumentException("plugin entry must come from the supplied artifacts");
            }
            if (!ActivityPlugin.class.isAssignableFrom(type)) {
                throw new IllegalArgumentException("entry class does not implement ActivityPlugin");
            }
            ActivityPlugin plugin = (ActivityPlugin) type.getDeclaredConstructor().newInstance();
            handle = new ActivityPluginHandle(manifest, plugin, classLoader, this::forget);
            plugin.start();
            if (closed) throw new IllegalStateException("activity loader closed during startup");
            handles.add(handle);
            return handle;
        } catch (ReflectiveOperationException | RuntimeException | LinkageError exception) {
            compensate(handle == null ? classLoader : handle, exception);
            throw new IllegalStateException("activity plugin load failed", exception);
        } catch (Error fatal) {
            compensate(handle == null ? classLoader : handle, fatal);
            throw fatal;
        }
    }

    private synchronized void forget(final ActivityPluginHandle handle) {
        handles.remove(handle);
    }

    /** @see ActivityPluginLoader#replace(ActivityPluginHandle, ActivityPluginManifest, List) */
    @Override
    public synchronized ActivityPluginHandle replace(
            final ActivityPluginHandle current,
            final ActivityPluginManifest manifest,
            final List<Path> artifacts) {
        if (current != null && (!handles.contains(current)
                || !current.manifest().pluginId().equals(manifest.pluginId()))) {
            throw new IllegalArgumentException("replacement must target an owned plugin with the same ID");
        }
        ActivityPluginHandle next = load(manifest, artifacts);
        if (current != null) {
            handles.remove(current);
            try {
                current.close();
            } catch (Exception exception) {
                handles.remove(next);
                compensate(next, exception);
                throw new IllegalStateException("old activity plugin close failed; replacement aborted", exception);
            } catch (Error fatal) {
                compensate(next, fatal);
                throw fatal;
            }
        }
        return next;
    }

    /**
     * 关闭所有插件并释放 ClassLoader。
     *
     * @throws Exception 首个释放失败并携带其余 suppressed 异常。
     */
    @Override
    public synchronized void close() throws Exception {
        if (closed) return;
        closed = true;
        Throwable failure = null;
        for (ActivityPluginHandle handle : List.copyOf(handles)) {
            try {
                handle.close();
            } catch (Exception | Error exception) {
                failure = ActivityPluginHandle.combine(failure, exception);
            }
        }
        handles.clear();
        if (failure instanceof Error error) throw error;
        if (failure instanceof Exception exception) throw exception;
    }

    private static URLClassLoader createClassLoader(final List<Path> artifacts) {
        if (artifacts.isEmpty()) {
            throw new IllegalArgumentException("artifacts must not be empty");
        }
        URL[] urls = new URL[artifacts.size()];
        for (int index = 0; index < artifacts.size(); index++) {
            Path artifact = Objects.requireNonNull(artifacts.get(index), "artifact").toAbsolutePath().normalize();
            if (!Files.isRegularFile(artifact)) {
                throw new IllegalArgumentException("plugin artifact does not exist: " + artifact);
            }
            try {
                urls[index] = artifact.toUri().toURL();
            } catch (IOException exception) {
                throw new IllegalArgumentException("plugin artifact URI cannot be created", exception);
            }
        }
        return new URLClassLoader(urls, ActivityPlugin.class.getClassLoader());
    }

    private static void compensate(final AutoCloseable closeable, final Throwable failure) {
        try {
            closeable.close();
        } catch (Exception | Error cleanup) {
            if (ActivityPluginHandle.combine(failure, cleanup) instanceof Error fatal) throw fatal;
        }
    }
}
