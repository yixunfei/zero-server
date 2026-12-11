package group.zn.zero.runtime.bootstrap;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.core.error.SystemErrorCode;
import java.time.Duration;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.Executor;
import java.util.concurrent.Executors;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.ThreadFactory;
import java.util.List;
import java.util.Objects;

/**
 * starter 运行时执行器装配点。
 *
 * <p>本类提供阶段 3 原型所需的执行域装配边界。默认本地装配仍可使用直接执行器；
 * 原型运行可显式使用 starter 管理的 logic、actor、remote IO 和 background 执行器。
 *
 * @author zn
 */
public final class ZeroRuntimeExecutors implements AutoCloseable {

    /**
     * 默认关闭等待时间。
     */
    private static final Duration DEFAULT_CLOSE_TIMEOUT = Duration.ofSeconds(3);

    /**
     * 逻辑执行器。
     */
    private final Executor logicExecutor;

    /**
     * Actor 执行器。
     */
    private final Executor actorExecutor;

    /**
     * 远程 IO 执行器。
     */
    private final Executor remoteIoExecutor;

    /**
     * 后台任务执行器。
     */
    private final Executor backgroundExecutor;

    /**
     * 由本对象拥有并负责关闭的执行器。
     */
    private final List<ExecutorService> ownedServices;

    /**
     * 关闭等待时间。
     */
    private final Duration closeTimeout;

    /**
     * 远程 IO 执行器是否可能在调用线程内联执行。
     */
    private final boolean remoteIoMayInline;

    /**
     * 后台执行器是否可能在调用线程内联执行。
     */
    private final boolean backgroundMayInline;
    /** 按职责隔离的受管计时执行器，冷启动按需创建，统一关闭。 */
    private final java.util.Map<String, java.util.concurrent.ScheduledExecutorService> timers = new java.util.LinkedHashMap<>();
    /** 关闭后禁止再创建计时资源。 */
    private boolean closed;
    /** 首次关闭已经返回成功或失败，始终在本对象监视器下读写。 */
    private boolean closeCompleted;
    /** 原始关闭失败；重复调用不得把失败改成正常返回。 */
    private Throwable closeFailure;

    private ZeroRuntimeExecutors(
            final Executor logicExecutor,
            final Executor actorExecutor,
            final Executor remoteIoExecutor,
            final Executor backgroundExecutor,
            final List<ExecutorService> ownedServices,
            final Duration closeTimeout,
            final boolean remoteIoMayInline,
            final boolean backgroundMayInline) {
        this.logicExecutor = Objects.requireNonNull(logicExecutor, "logicExecutor");
        this.actorExecutor = Objects.requireNonNull(actorExecutor, "actorExecutor");
        this.remoteIoExecutor = Objects.requireNonNull(remoteIoExecutor, "remoteIoExecutor");
        this.backgroundExecutor = Objects.requireNonNull(backgroundExecutor, "backgroundExecutor");
        this.ownedServices = List.copyOf(Objects.requireNonNull(ownedServices, "ownedServices"));
        this.ownedServices.forEach(service -> Objects.requireNonNull(service, "service"));
        this.closeTimeout = Objects.requireNonNull(closeTimeout, "closeTimeout");
        if (closeTimeout.isZero() || closeTimeout.isNegative()) throw new IllegalArgumentException("closeTimeout must be positive");
        closeTimeout.toNanos();
        this.remoteIoMayInline = remoteIoMayInline;
        this.backgroundMayInline = backgroundMayInline;
    }

    /**
     * 创建直接执行器装配。
     *
     * @return 执行器装配；不可为空；不拥有后台线程。
     */
    public static ZeroRuntimeExecutors direct() {
        return new ZeroRuntimeExecutors(
                Runnable::run,
                Runnable::run,
                Runnable::run,
                Runnable::run,
                List.of(),
                DEFAULT_CLOSE_TIMEOUT,
                true,
                true);
    }

    /**
     * 创建仅托管远程 IO 的执行器装配，供 production 同步驱动使用。
     *
     * <p>远程 IO 使用 Java 21 虚拟线程，每任务独立执行；线程在首次提交时创建，关闭由 runtime 管理。
     * 业务必须按驱动容量控制在途请求；此工厂不提供无界业务并发的背压保证。
     *
     * @param threadNamePrefix 受管 IO 线程名前缀；不可为空或空白。
     * @return 线程安全的执行器装配；不可为空，逻辑、Actor 和后台任务在调用线程执行。
     * @throws NullPointerException 前缀为空时抛出。
     * @throws IllegalArgumentException 前缀为空白时抛出。
     */
    public static ZeroRuntimeExecutors remoteIo(final String threadNamePrefix) {
        return remoteIo(threadNamePrefix, DEFAULT_CLOSE_TIMEOUT);
    }

    /** 创建具有明确停止预算的受管 IO 域；构造不启动线程。
     * @param threadNamePrefix 稳定线程前缀。 @param closeTimeout 正关闭/维护等待预算。
     * @return 自有 IO 执行域；线程安全。 @throws IllegalArgumentException 预算或前缀非法。 */
    public static ZeroRuntimeExecutors remoteIo(final String threadNamePrefix, final Duration closeTimeout) {
        requireTimeout(closeTimeout);
        String prefix = requireText(threadNamePrefix, "threadNamePrefix");
        ExecutorService remoteIo = Executors.newThreadPerTaskExecutor(
                Thread.ofVirtual().name(prefix + "-remote-io-", 0).factory());
        return new ZeroRuntimeExecutors(Runnable::run, Runnable::run, remoteIo, Runnable::run,
                List.of(remoteIo), closeTimeout, false, true);
    }

    /**
     * 创建 starter 管理的单线程逻辑执行器装配。
     *
     * <p>该工厂用于兼容完整本地 demo：logic 使用单线程执行器，Actor 仍在调用线程内推进，
     * 避免网络 handler 等待同一个单线程执行器中的 Actor 任务造成自等待。
     *
     * @param threadName 线程名称；不可为空。
     * @return 执行器装配；不可为空；关闭时会停止内部线程池。
     * @throws IllegalArgumentException 当线程名称为空白时抛出。
     */
    public static ZeroRuntimeExecutors singleThreaded(final String threadName) {
        String currentName = Objects.requireNonNull(threadName, "threadName");
        if (currentName.isBlank()) {
            throw new IllegalArgumentException("threadName must not be blank");
        }
        ExecutorService service = Executors.newSingleThreadExecutor(runnable -> {
            Thread thread = new Thread(runnable, currentName);
            thread.setDaemon(true);
            return thread;
        });
        return new ZeroRuntimeExecutors(
                service,
                Runnable::run,
                Runnable::run,
                Runnable::run,
                List.of(service),
                DEFAULT_CLOSE_TIMEOUT,
                true,
                true);
    }

    /**
     * 创建阶段 3 本地原型执行器装配。
     *
     * <p>该工厂会创建独立 logic、actor、remote IO 和 background 执行域。业务代码不应直接
     * 创建线程池，应通过本对象获取执行器并由 starter 统一关闭。
     *
     * @param threadNamePrefix 线程名前缀；不可为空。
     * @return 执行器装配；不可为空；关闭时会停止内部线程池。
     * @throws IllegalArgumentException 当前缀为空白时抛出。
     */
    public static ZeroRuntimeExecutors localPrototype(final String threadNamePrefix) {
        int actorThreads = Math.max(2, Math.min(4, Runtime.getRuntime().availableProcessors()));
        return localPrototype(threadNamePrefix, actorThreads);
    }

    /**
     * 创建阶段 3 本地原型执行器装配。
     *
     * @param threadNamePrefix 线程名前缀；不可为空。
     * @param actorThreads actor 执行器线程数；必须大于 0。
     * @return 执行器装配；不可为空；关闭时会停止内部线程池。
     * @throws IllegalArgumentException 当前缀为空白或 actorThreads 小于 1 时抛出。
     */
    public static ZeroRuntimeExecutors localPrototype(final String threadNamePrefix, final int actorThreads) {
        return localPrototype(threadNamePrefix, actorThreads, DEFAULT_CLOSE_TIMEOUT);
    }

    /** 创建分离执行域并设置累计关闭预算；不切换外部业务线程。
     * @param threadNamePrefix 稳定前缀。 @param actorThreads 正 Actor 线程数。
     * @param closeTimeout 正关闭/维护等待预算。 @return 线程安全的自有执行域。
     * @throws IllegalArgumentException 参数非法。 */
    public static ZeroRuntimeExecutors localPrototype(final String threadNamePrefix, final int actorThreads,
            final Duration closeTimeout) {
        requireTimeout(closeTimeout);
        String prefix = requireText(threadNamePrefix, "threadNamePrefix");
        if (actorThreads < 1) {
            throw new IllegalArgumentException("actorThreads must be positive");
        }
        ExecutorService logic = Executors.newSingleThreadExecutor(namedThreadFactory(prefix + "-logic-"));
        ExecutorService actor = Executors.newFixedThreadPool(actorThreads, namedThreadFactory(prefix + "-actor-"));
        ExecutorService remoteIo = Executors.newThreadPerTaskExecutor(
                Thread.ofVirtual().name(prefix + "-remote-io-", 0).factory());
        ExecutorService background = Executors.newSingleThreadExecutor(namedThreadFactory(prefix + "-background-"));
        return new ZeroRuntimeExecutors(
                logic,
                actor,
                remoteIo,
                background,
                List.of(logic, actor, remoteIo, background),
                closeTimeout,
                false,
                false);
    }

    /**
     * 返回逻辑执行器。
     *
     * @return 逻辑执行器；不可为空；线程安全性由具体实现决定。
     */
    public Executor logicExecutor() {
        return logicExecutor;
    }

    /**
     * 返回 Actor 执行器。
     *
     * <p>该执行器用于 actor-backed 原型调度。返回值不可为空；业务代码不得自行关闭。
     *
     * @return Actor 执行器；不可为空；线程安全性由具体实现决定。
     */
    public Executor actorExecutor() {
        return actorExecutor;
    }

    /**
     * 返回远程 IO 执行器。
     *
     * <p>该执行器用于数据库、RPC、消息队列等不可控远程 IO。返回值不可为空；业务代码不得自行关闭。
     *
     * @return 远程 IO 执行器；不可为空；线程安全性由具体实现决定。
     */
    public Executor remoteIoExecutor() {
        return remoteIoExecutor;
    }

    /** 获取职责独立的受管计时器；仅组合根使用，不允许外部 shutdown。
     * @param role 稳定职责名，禁止业务动态 ID。 @return 同职责复用的计时器；线程安全。 */
    public synchronized java.util.concurrent.ScheduledExecutorService scheduledExecutor(final String role) {
        String name = requireText(role, "role");
        if (closed) throw new IllegalStateException("runtime executors closed");
        return timers.computeIfAbsent(name, key -> {
            var timer = new java.util.concurrent.ScheduledThreadPoolExecutor(1, namedThreadFactory("zero-" + key + "-timer-"));
            timer.setRemoveOnCancelPolicy(true);
            timer.setExecuteExistingDelayedTasksAfterShutdownPolicy(false);
            timer.setContinueExistingPeriodicTasksAfterShutdownPolicy(false);
            return timer;
        });
    }

    /**
     * 返回远程 IO 执行器是否可能在调用线程内联执行。
     *
     * <p>生产网络远程鉴权必须要求该值为 false，避免 Netty IO 线程被不可控远程调用阻塞。</p>
     *
     * @return true 表示 remote IO 任务可能直接在提交线程执行；线程安全。
     */
    public boolean remoteIoMayInline() {
        return remoteIoMayInline;
    }

    /**
     * 返回后台任务执行器。
     *
     * <p>该执行器用于低频 GM、配置刷新和后台统计任务。返回值不可为空；业务代码不得自行关闭。
     *
     * @return 后台任务执行器；不可为空；线程安全性由具体实现决定。
     */
    public Executor backgroundExecutor() {
        return backgroundExecutor;
    }

    /**
     * 返回后台执行器是否可能在提交线程内联执行。
     *
     * <p>受管定时任务必须要求该值为 false，避免用户任务、observer、日志或指标在 timer thread
     * 中执行。该方法只读取构造期不可变能力标记，不提交任务、不修改运行时状态。</p>
     *
     * @return true 表示后台任务可能直接在提交线程执行；线程安全。
     */
    public boolean backgroundMayInline() {
        return backgroundMayInline;
    }

    /** 返回维护等待与执行器关闭的配置预算；每次关闭累计使用，不是每个池独享。
     * @return 正时长；不可变、线程安全。 */
    public Duration closeTimeout() { return closeTimeout; }

    /**
     * 先排空 timer 再关闭工作执行域；线程安全，不关闭借用执行器。
     * 已开始的 timer 可完成最后一次 IO 提交；总等待使用一个单调预算。
     * 正常返回表示自有执行器已实际终止，成功后重复调用幂等；关闭进行中重复调用快速拒绝。
     * 超时不强杀仍运行的任务；失败后重复调用以新异常保留首次失败为原因，不再等待或重置累计预算。
     * 每次包装独立，避免显式 close 失败后 try-with-resources 的隐式 close 发生异常自抑制。
     * @throws ZeroException 关闭进行中、中断、超时或关闭失败；其他资源仍尝试关闭，中断标志恢复。
     */
    @Override
    public void close() {
        List<ExecutorService> timerServices;
        synchronized (this) {
            if (closed) {
                if (!closeCompleted) {
                    throw ZeroException.of(SystemErrorCode.SYSTEM_ERROR, "runtime executor close already in progress", null);
                }
                if (closeFailure != null) {
                    throw ZeroException.of(closeFailure instanceof ZeroException original
                            ? original.errorCode() : SystemErrorCode.SYSTEM_ERROR,
                            "runtime executor close previously failed", closeFailure);
                }
                return;
            }
            closed = true;
            timerServices = new java.util.ArrayList<>(timers.values());
        }
        try { new ExecutorShutdown(closeTimeout).close(timerServices, ownedServices); }
        catch (RuntimeException | Error failure) {
            synchronized (this) { closeFailure = failure; }
            throw failure;
        } finally {
            synchronized (this) { closeCompleted = true; }
        }
    }

    private static void requireTimeout(final Duration timeout) {
        Objects.requireNonNull(timeout, "closeTimeout");
        if (timeout.isZero() || timeout.isNegative()) throw new IllegalArgumentException("closeTimeout must be positive");
        timeout.toNanos();
    }

    private static ThreadFactory namedThreadFactory(final String prefix) {
        AtomicInteger sequence = new AtomicInteger();
        return runnable -> {
            Thread thread = new Thread(runnable, prefix + sequence.incrementAndGet());
            thread.setDaemon(true);
            return thread;
        };
    }

    private static String requireText(final String value, final String name) {
        String current = Objects.requireNonNull(value, name);
        if (current.isBlank()) {
            throw new IllegalArgumentException(name + " must not be blank");
        }
        return current;
    }
}
