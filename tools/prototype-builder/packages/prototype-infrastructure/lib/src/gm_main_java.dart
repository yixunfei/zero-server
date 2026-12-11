import 'package:prototype_application/prototype_application.dart';

/// 独立入口委托共享生命周期组件。
String gmMainJava(GmMaintenanceSchema schema) =>
    r'''package group.zn.zero.prototype.gm;
import java.nio.file.Path;
import java.util.concurrent.CountDownLatch;
/** 独立 GM 入口。 @author zn */
public final class GmMain implements AutoCloseable {
    /** 自有组件。 */
    private final GmComponent component;
    /** 构造未监听组件；失败向调用者传播。 */
    public GmMain(int port, String operator, String reviewer, Path auditPath) {
        component = new GmComponent(port, operator, reviewer, auditPath);
    }
    /** 线程安全启动；关闭后拒绝。 */
    public void start() { component.start(); }
    /** 返回实际端口。 */
    public int port() { return component.port(); }
    /** 幂等关闭所有资源。 */
    @Override public void close() { component.close(); }
    /** 运行参数为可选端口和秒数；凭据只读环境，审计固定在当前工程 var 下。
     * @param args 0–2 个非秘密参数。线程安全入口；写审计、监听回环；失败非零退出。 */
    public static void main(String[] args) {
        try {
            if (args.length > 2) throw new IllegalArgumentException("arguments");
            int port = args.length == 0 ? __PORT__ : Integer.parseInt(args[0]);
            int seconds = args.length < 2 ? 0 : Integer.parseInt(args[1]);
            if (port < 0 || port > 65535 || seconds < 0 || seconds > 3600) throw new IllegalArgumentException("range");
            try (var app = new GmMain(port, System.getenv("ZERO_GM_OPERATOR_TOKEN"),
                    System.getenv("ZERO_GM_REVIEWER_TOKEN"), Path.of("var", "gm-audit.jsonl"))) {
                Thread hook = new Thread(() -> {
                    try { app.close(); }
                    catch (RuntimeException failure) { System.err.println("ZERO-GM-CLOSE-FAILED"); }
                }, "gm-shutdown");
                Runtime.getRuntime().addShutdownHook(hook);
                try {
                    app.start();
                    System.out.println("GM_LISTEN 127.0.0.1:" + app.port());
                    if (seconds == 0) new CountDownLatch(1).await(); else Thread.sleep(seconds * 1000L);
                } finally {
                    try { Runtime.getRuntime().removeShutdownHook(hook); }
                    catch (IllegalStateException shuttingDown) { app.close(); }
                }
            }
        } catch (Exception failure) {
            if (failure instanceof InterruptedException) Thread.currentThread().interrupt();
            System.err.println("ZERO-GM-START-OR-RUN-FAILED");
            System.exit(1);
        }
    }
}
'''
        .replaceAll('__PORT__', '${schema.httpPort}');

const gmComponentJava = r'''package group.zn.zero.prototype.gm;

import group.zn.zero.gm.GmAuditRecordStore;
import group.zn.zero.gm.GmAuditAppendResult;
import group.zn.zero.gm.GmAuditRecord;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.netty.NettyHttpServer;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import group.zn.zero.security.SecurityMetadataVerifier;
import java.nio.file.Path;
import java.time.Clock;
import java.time.Duration;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.Executor;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.Semaphore;

/** 独立本机 GM 生命周期入口；退出失败只打印固定错误码。 @author zn */
public final class GmComponent implements AutoCloseable {
    /** 自有受管 IO，关闭累计等待 3 秒。 */
    private final ZeroRuntimeExecutors executors;
    /** 业务入口。 */
    private final GmApplication application;
    /** HTTP 独占 NIO 资源，关闭使用框架 5 秒预算。 */
    private final NettyHttpServer server;
    /** 全局在途任务上限。 */
    private final Semaphore admission = new Semaphore(32);
    /** 幂等关闭状态。 */
    private boolean closed;
    /** 永久关闭准入标记。 */
    private boolean admissionClosed;

    /** 构造但不监听；凭据非法/审计损坏时拒绝启动，无维护变更。 */
    public GmComponent(int port, String operator, String reviewer, Path auditPath) {
        this(port, operator, reviewer, auditPath, GmCapability.NONE);
    }
    /** 显式组合可选能力；调用方负责能力执行域的关闭。 */
    public GmComponent(int port, String operator, String reviewer, Path auditPath, GmCapability capability) {
        var createdExecutors = ZeroRuntimeExecutors.remoteIo("gm-local", Duration.ofSeconds(3));
        GmApplication createdApplication = null;
        try {
            executors = createdExecutors;
            var file = new GmAuditFileStore(auditPath);
            createdApplication = new GmApplication(operator, reviewer, file,
                    new TimedGmAuditStore(file, executors.remoteIoExecutor()), Clock.systemUTC(), capability);
            application = createdApplication;
            var options = ServerOptions.http("127.0.0.1", port).withIoThreads(1, 1)
                    .withMaxFrameLength(65536).withHttpRequestTimeout(Duration.ofSeconds(5));
            Executor bounded = task -> {
                if (!admission.tryAcquire()) throw new RejectedExecutionException("gm capacity");
                try { executors.remoteIoExecutor().execute(() -> { try { task.run(); } finally { admission.release(); } }); }
                catch (RuntimeException failure) { admission.release(); throw failure; }
            };
            server = new NettyHttpServer(options, request -> CompletableFuture.completedFuture(application.handle(request)),
                    bounded, SecurityMetadataVerifier.failClosed(), null, Duration.ofSeconds(3), 32);
        } catch (RuntimeException | Error failure) {
            if (createdApplication != null) {
                try { createdApplication.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            }
            try { createdExecutors.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }
    /** 启动监听；失败由调用方 close 清理。 */
    public synchronized void start() {
        if (closed || admissionClosed) throw new IllegalStateException("closed");
        server.start();
    }
    /** 永久关闭业务、审批和 CAS 准入；线程安全。 */
    public synchronized void closeAdmission() { admissionClosed = true; application.close(); }
    /** 返回实际端口，无状态变更。 */
    public int port() { return server.boundPort(); }

    /** 先阻断业务，再关闭网络和执行域；保留所有关闭失败，线程安全。 */
    @Override public synchronized void close() {
        if (closed) return;
        closed = true;
        Throwable primary = null;
        try { closeAdmission(); } catch (RuntimeException | Error failure) { primary = failure; }
        try { server.stop(); } catch (RuntimeException | Error failure) {
            if (primary == null) primary = failure; else primary.addSuppressed(failure);
        }
        try { executors.close(); } catch (RuntimeException | Error failure) {
            if (primary == null) primary = failure; else primary.addSuppressed(failure);
        }
        if (primary instanceof Error fatal) throw fatal;
        if (primary instanceof RuntimeException cause) throw cause;
    }

}
''';

/// IO 等待期限与失效隔离；不宣称可强杀不可中断文件系统调用。
const gmTimedAuditJava = r'''package group.zn.zero.prototype.gm;

import group.zn.zero.gm.GmAuditRecordStore;
import group.zn.zero.gm.GmAuditAppendResult;
import group.zn.zero.gm.GmAuditRecord;
import java.util.concurrent.Callable;
import java.util.concurrent.Executor;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;

/** 文件 IO 超时后永久隔离写入口，防止继续提交业务；生命周期属于统一 IO 域。 @author zn */
final class TimedGmAuditStore implements GmAuditRecordStore {
    /** 实际文件存储。 */
    private final GmAuditRecordStore store;
    /** 受管执行域。 */
    private final Executor executor;
    /** 任意 IO 失败后阻断后续调用。 */
    private volatile boolean failed;
    TimedGmAuditStore(GmAuditRecordStore store, Executor executor) { this.store = store; this.executor = executor; }
    /** 最多等待 3 秒，失败向审计链传播；不会静默重试。 */
    @Override public GmAuditAppendResult append(GmAuditRecord record) { return call(() -> store.append(record)); }
    /** 有界精确重复检查，集合语义不适用。 */
    @Override public boolean containsExact(GmAuditRecord record) { return call(() -> store.containsExact(record)); }
    private <T> T call(Callable<T> action) {
        if (failed) throw new IllegalStateException("audit isolated");
        var task = new FutureTask<>(action);
        try { executor.execute(task); return task.get(3, TimeUnit.SECONDS); }
        catch (Exception failure) {
            failed = true; task.cancel(true);
            if (failure instanceof InterruptedException) Thread.currentThread().interrupt();
            throw new IllegalStateException("audit unavailable", failure);
        }
    }
}
''';
