package group.zn.zero.hotupdate.config;

import java.util.Objects;
import java.util.Optional;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.atomic.AtomicReference;

/**
 * 远程配置读取与失败策略门面。
 *
 * <p>本类不创建线程；调用方应通过受管执行器调用 provider。KEEP_LAST 仅保留成功快照，
 * 不会把远程配置发布误认为跨节点事务。
 *
 * @author zn
 */
public final class RemoteConfigManager implements AutoCloseable {

    private final RemoteConfigProvider provider;
    private final RemoteConfigFailurePolicy failurePolicy;
    private final AtomicReference<RemoteConfigSnapshot> lastSnapshot = new AtomicReference<>();
    private final AtomicReference<Throwable> lastFailure = new AtomicReference<>();
    private final AtomicReference<AutoCloseable> subscription = new AtomicReference<>();
    /** 实例锁串行 provider 生命周期；通知只取状态锁，注销可等待迟到通知退出。 */
    private final Object stateLock = new Object();
    /** 串行投递业务监听器，调用期间不占状态锁。 */
    private final Object deliveryLock = new Object();
    /** 只有最近一次注册的回调可以发布快照。 */
    private long subscriptionGeneration;
    /** 每个 manager 绑定一个配置地址，避免 KEEP_LAST 返回其他配置的数据。 */
    private RemoteConfigKey boundKey;
    /** 生命周期操作串行写入，通知和拉取完成路径通过状态锁读取。 */
    private boolean closed;
    /** DISABLE_PROVIDER 后不再接受请求。 */
    private boolean disabled;
    /** 同时只允许一个拉取，防止旧请求覆盖新快照。 */
    private boolean refreshing;
    /** 订阅更新的代际；阻止拉取覆盖较新的订阅通知。 */
    private long revision;

    /**
     * 创建远程配置门面。
     *
     * @param provider provider；不可为空。
     * @param failurePolicy 失败策略；不可为空。
     */
    public RemoteConfigManager(
            final RemoteConfigProvider provider,
            final RemoteConfigFailurePolicy failurePolicy) {
        this.provider = Objects.requireNonNull(provider, "provider");
        this.failurePolicy = Objects.requireNonNull(failurePolicy, "failurePolicy");
    }

    /**
     * 串行读取快照；不解析供应商版本格式，供应商必须保证订阅版本单调。
     *
     * @param request 请求；不可为空。
     * @return 成功快照，KEEP_LAST 失败时返回旧快照，其它失败完成异常。
     */
    public synchronized CompletionStage<RemoteConfigSnapshot> refresh(final RemoteConfigRequest request) {
        Objects.requireNonNull(request, "request");
        long startedRevision;
        synchronized (stateLock) {
            requireActive(request.key());
            if (refreshing) return CompletableFuture.failedFuture(new IllegalStateException("refresh already in progress"));
            refreshing = true;
            startedRevision = revision;
        }
        var unit = java.util.concurrent.TimeUnit.NANOSECONDS;
        try {
            var fetched = Objects.requireNonNull(provider.fetch(request), "provider fetch result");
            return fetched.toCompletableFuture().copy()
                    .orTimeout(unit.convert(request.timeout()), unit)
                    .thenApply(snapshot -> acceptSnapshot(snapshot, startedRevision))
                    .exceptionallyCompose(this::handleFailure)
                    .whenComplete((ignored, failure) -> finishRefresh())
                    .minimalCompletionStage();
        } catch (RuntimeException failure) {
            try { return handleFailure(failure); }
            finally { finishRefresh(); }
        } catch (Error failure) {
            finishRefresh();
            throw failure;
        }
    }

    private void finishRefresh() { synchronized (stateLock) { refreshing = false; } }

    private RemoteConfigSnapshot acceptSnapshot(final RemoteConfigSnapshot snapshot, final long expected) {
        synchronized (stateLock) {
            requireActive(Objects.requireNonNull(snapshot, "provider snapshot").key());
            if (expected == revision) lastSnapshot.set(snapshot);
            lastFailure.set(null);
            return lastSnapshot.get();
        }
    }

    private void requireActive(final RemoteConfigKey key) {
        if (closed || disabled) throw new IllegalStateException("remote configuration provider is inactive");
        if (boundKey == null) boundKey = key;
        else if (!boundKey.equals(key)) throw new IllegalArgumentException("manager is bound to a different config key");
    }

    /**
     * 注册订阅，并在收到更新时替换最后成功快照。
     * 替换或关闭会丢弃尚未准入的旧通知。已准入的监听器可完成，须快速返回。
     *
     * @param key 配置地址；不可为空。
     * @param listener 应用监听器；不可为空。
     */
    public synchronized void subscribe(final RemoteConfigKey key, final RemoteConfigListener listener) {
        Objects.requireNonNull(key, "key");
        Objects.requireNonNull(listener, "listener");
        long generation;
        synchronized (stateLock) {
            requireActive(key);
            generation = ++subscriptionGeneration;
        }
        AutoCloseable previous = subscription.getAndSet(null);
        if (previous != null) {
            try { previous.close(); }
            catch (Exception failure) { lastFailure.set(failure); throw new IllegalStateException("subscription close failed", failure); }
        }
        synchronized (stateLock) {
            if (closed || disabled || generation != subscriptionGeneration) return;
        }
        AutoCloseable created;
        try {
            created = Objects.requireNonNull(provider.subscribe(key, snapshot -> {
                // 已退役的通知直接退出，即使此前的业务监听器尚占投递锁。
                synchronized (stateLock) {
                    if (closed || disabled || generation != subscriptionGeneration) return;
                }
                synchronized (deliveryLock) {
                    synchronized (stateLock) {
                        if (closed || disabled || generation != subscriptionGeneration) return;
                        requireActive(Objects.requireNonNull(snapshot, "provider snapshot").key());
                        revision++;
                        lastSnapshot.set(snapshot);
                        lastFailure.set(null);
                    }
                    listener.onSnapshot(snapshot);
                }
            }), "subscription");
        } catch (RuntimeException | Error failure) {
            synchronized (stateLock) {
                if (generation == subscriptionGeneration) subscriptionGeneration++;
            }
            throw failure;
        }
        // provider 可在本线程同步推送首个快照；应用监听器可能重入关闭或替换订阅。
        synchronized (stateLock) {
            if (!closed && !disabled && generation == subscriptionGeneration) {
                subscription.set(created);
                return;
            }
        }
        try { created.close(); }
        catch (Exception failure) { throw new IllegalStateException("superseded subscription close failed", failure); }
    }

    /**
     * 返回最后成功快照。
     *
     * @return 可选快照；线程安全。
     */
    public Optional<RemoteConfigSnapshot> lastSnapshot() {
        return Optional.ofNullable(lastSnapshot.get());
    }

    /**
     * 返回最后一次 provider 失败。
     *
     * @return 可选异常；线程安全。
     */
    public Optional<Throwable> lastFailure() {
        return Optional.ofNullable(lastFailure.get());
    }

    private CompletionStage<RemoteConfigSnapshot> handleFailure(final Throwable exception) {
        Throwable failure = unwrap(exception);
        synchronized (stateLock) {
            lastFailure.set(failure);
            if (closed) return CompletableFuture.failedFuture(failure);
            if (failurePolicy == RemoteConfigFailurePolicy.KEEP_LAST) {
                RemoteConfigSnapshot snapshot = lastSnapshot.get();
                if (snapshot != null) return CompletableFuture.completedFuture(snapshot);
            }
        }
        if (failurePolicy == RemoteConfigFailurePolicy.DISABLE_PROVIDER) {
            disable(failure);
        }
        return CompletableFuture.failedFuture(failure);
    }

    private synchronized void disable(final Throwable failure) {
        synchronized (stateLock) {
            if (closed || disabled) return;
            disabled = true;
        }
        AutoCloseable current = subscription.getAndSet(null);
        if (current != null) {
            try { current.close(); } catch (Exception cleanup) {
                if (failure != cleanup) failure.addSuppressed(cleanup);
            }
        }
    }

    private static Throwable unwrap(final Throwable exception) {
        if (exception instanceof java.util.concurrent.CompletionException completion
                && completion.getCause() != null) {
            return completion.getCause();
        }
        return exception;
    }

    /**
     * 关闭订阅并释放 provider。
     *
     * @throws Exception provider 释放失败时抛出。
     */
    @Override
    public synchronized void close() throws Exception {
        synchronized (stateLock) {
            if (closed) return;
            closed = true;
        }
        AutoCloseable current = subscription.getAndSet(null);
        Exception failure = null;
        if (current != null) {
            try { current.close(); } catch (Exception cleanup) { failure = cleanup; }
        }
        try { provider.close(); } catch (Exception cleanup) {
            if (failure == null) failure = cleanup; else if (failure != cleanup) failure.addSuppressed(cleanup);
        }
        if (failure != null) throw failure;
    }
}
