package group.zn.zero.net.probe;

import java.util.HashSet;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.Executor;
import java.util.concurrent.RejectedExecutionException;

/** UDP 提交前准入，待执行和运行任务共用预算；不创建线程池，所有状态受自身锁保护。 @author zn */
final class ProbeTaskAdmission implements Executor, AutoCloseable {
    /** 借用执行器。 */
    private final Executor delegate;
    /** 同时在途上限。 */
    private final int capacity;
    /** 尚未完成的任务；只在自身锁内修改。 */
    private final Set<Admission> admitted = new HashSet<>();
    /** 关闭后禁止新任务。 */
    private boolean closed;

    ProbeTaskAdmission(final Executor delegate, final int capacity) {
        this.delegate = Objects.requireNonNull(delegate, "delegate");
        if (capacity <= 0) { throw new IllegalArgumentException("positive capacity required"); }
        this.capacity = capacity;
    }

    /** 原子预留名额后提交；线程安全。@param command 非空任务
     * @throws RejectedExecutionException 已关闭、超预算或底层拒绝；失败释放名额 */
    @Override public void execute(final Runnable command) {
        Admission task = new Admission(Objects.requireNonNull(command, "command"));
        synchronized (this) {
            if (closed || admitted.size() >= capacity) { throw new RejectedExecutionException("UDP probe admission exhausted"); }
            admitted.add(task);
        }
        try { delegate.execute(task); }
        catch (RuntimeException | Error failure) { finish(task); throw failure; }
    }

    synchronized int inFlight() { return admitted.size(); }

    private synchronized void finish(final Admission task) { admitted.remove(task); }

    /** 停止准入并取消未运行任务；运行任务实际退出后释放名额，不关闭借用执行器，线程安全。 */
    @Override public synchronized void close() {
        closed = true;
        admitted.removeIf(task -> !task.running);
    }

    /** 一次准入状态，迟到的底层执行不会重跑已取消任务。 */
    private final class Admission implements Runnable {
        /** 业务计算。 */
        private final Runnable command;
        /** 已开始运行；只在外层锁内访问。 */
        private boolean running;

        Admission(final Runnable command) { this.command = command; }

        @Override public void run() {
            synchronized (ProbeTaskAdmission.this) {
                if (!admitted.contains(this) || running) { return; }
                running = true;
            }
            try { command.run(); }
            finally { finish(this); }
        }
    }
}
