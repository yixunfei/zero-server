package group.zn.zero.runtime.bootstrap;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.runtime.diagnostics.RuntimeErrorCode;
import java.util.Objects;

/**
 * 小型组合根的显式关闭顺序；无资源获取、线程、调度或自动业务重试。
 * 每项仅保存首个失败，重复关闭仍报告历史失败，并允许指定owner补做晚完成清理。
 * @author zn
 */
public final class CloseSequence implements AutoCloseable {
    /** 构造时复制的有序动作。 */
    private final Action[] actions;
    /** 每项首个失败，存储大小仅由装配条目数决定。 */
    private final Throwable[] failures;
    /** 最早失败，重复调用不能清除。 */
    private Throwable firstFailure;
    /** 首个致命错误单独保留，即使同一动作之前已有普通失败。 */
    private Error firstFatal;
    /** 首次关闭后不再执行once动作。 */
    private boolean attempted;

    /**
     * 复制并校验动作；不会执行它们。仅传入当前组合根拥有的资源。
     * @param actions 按实际关闭顺序声明的非空动作；允许空序列。
     */
    public CloseSequence(final Action... actions) {
        this.actions = actions.clone();
        for (Action action : this.actions) Objects.requireNonNull(action, "action");
        failures = new Throwable[actions.length];
    }

    /** @param resource 只调用一次close的自有资源 @return 不获取资源的关闭声明 */
    public static Action once(final AutoCloseable resource) { return new Action(resource, false); }

    /**
     * 声明允许重复close的自有owner；owner须自行保证幂等、有界及晚完成责任。
     * @param resource 每次显式close均委托的owner，不代表业务操作可重试。
     * @return 不获取资源的关闭声明。
     */
    public static Action repeatable(final AutoCloseable resource) { return new Action(resource, true); }

    /**
     * 串行尝试所有应执行的动作，即使前项失败也继续；各项自行承担等待预算。
     * 不从被关闭的执行器任务/回调中调用；调用者负责生命周期线程。
     * @throws ZeroException 任一非致命关闭失败，固定安全错误码；cause及suppressed保留实际原因。
     * @throws Error 任一动作发生Error；仍尝试其余项，原始原因保留。
     */
    @Override public synchronized void close() {
        boolean firstAttempt = !attempted;
        boolean interrupted = Thread.currentThread().isInterrupted();
        attempted = true;
        for (int index = 0; index < actions.length; index++) {
            Action action = actions[index];
            if (!firstAttempt && !action.repeatable) continue;
            try { action.resource.close(); }
            catch (Exception | Error failure) {
                if (failure instanceof InterruptedException) {
                    interrupted = true;
                    Thread.currentThread().interrupt();
                }
                if (failure instanceof Error error && firstFatal == null) firstFatal = error;
                if (failures[index] == null) failures[index] = failure;
                if (firstFailure == null) firstFailure = failure;
            }
        }
        if (interrupted) Thread.currentThread().interrupt();
        if (firstFailure != null) {
            // 每次新包装，避免手动close失败后try-with-resources再次close发生自抑制。
            Throwable report = firstFatal != null ? new CloseError(firstFailure)
                    : ZeroException.of(RuntimeErrorCode.RUNTIME_RESOURCE_CLOSE_FAILED, "resource close failed", firstFailure);
            var seen = java.util.Collections.newSetFromMap(new java.util.IdentityHashMap<Throwable, Boolean>());
            seen.add(firstFailure);
            for (Throwable failure : failures) {
                if (failure != null && seen.add(failure)) report.addSuppressed(failure);
            }
            if (firstFatal != null && seen.add(firstFatal)) report.addSuppressed(firstFatal);
            if (report instanceof Error error) throw error;
            throw (ZeroException) report;
        }
    }

    /** 不可变关闭声明；重复使用声明不会共享尝试/失败状态。 */
    public static final class Action {
        /** 当前owner借出的关闭入口，归拥有它的组合根调度。 */
        private final AutoCloseable resource;
        /** 是否允许后续显式关闭再次委托。 */
        private final boolean repeatable;

        private Action(final AutoCloseable resource, final boolean repeatable) {
            this.resource = Objects.requireNonNull(resource, "resource");
            this.repeatable = repeatable;
        }
    }

    /** 固定安全说明的致命关闭报告，不吞掉Error类别。 */
    private static final class CloseError extends Error {
        /** 序列化版本。 */
        private static final long serialVersionUID = 1L;
        private CloseError(final Throwable cause) { super("resource close failed", cause); }
    }
}
