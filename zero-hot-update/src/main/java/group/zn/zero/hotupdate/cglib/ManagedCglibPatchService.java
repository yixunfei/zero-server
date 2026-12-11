package group.zn.zero.hotupdate.cglib;

import java.time.Clock;
import java.util.Objects;
import java.util.function.Predicate;

/**
 * 受审批与审计保护的 CGLIB 修复服务。
 *
 * <p>服务只允许代理方法逻辑替换，不允许字段结构变更或核心类修复。原始 class 字节码
 * 会随请求保存到句柄中，由注入引擎负责最终恢复；引擎失败时立即触发补偿。
 *
 * @author zn
 */
public final class ManagedCglibPatchService {

    private final CglibPatchEngine engine;
    private final Predicate<CglibPatchRequest> approvalPolicy;
    private final CglibPatchAuditSink auditSink;
    private final CglibPatchBackupStore backupStore;
    private final Clock clock;

    /**
     * 创建受管修复服务。
     *
     * @param engine 代理替换引擎；不可为空。
     * @param approvalPolicy 审批和目标类策略；不可为空。
     * @param auditSink 审计 sink；不可为空。
     */
    public ManagedCglibPatchService(
            final CglibPatchEngine engine,
            final Predicate<CglibPatchRequest> approvalPolicy,
            final CglibPatchAuditSink auditSink) {
        this(engine, approvalPolicy, auditSink, new InMemoryCglibPatchBackupStore(), Clock.systemUTC());
    }

    /**
     * 创建带显式 class 备份存储的修复服务。
     *
     * @param engine 代理替换引擎；不可为空。
     * @param approvalPolicy 审批策略；不可为空。
     * @param auditSink 审计 sink；不可为空。
     * @param backupStore 原始 class 备份；不可为空。
     */
    public ManagedCglibPatchService(
            final CglibPatchEngine engine,
            final Predicate<CglibPatchRequest> approvalPolicy,
            final CglibPatchAuditSink auditSink,
            final CglibPatchBackupStore backupStore) {
        this(engine, approvalPolicy, auditSink, backupStore, Clock.systemUTC());
    }

    ManagedCglibPatchService(
            final CglibPatchEngine engine,
            final Predicate<CglibPatchRequest> approvalPolicy,
            final CglibPatchAuditSink auditSink,
            final Clock clock) {
        this(engine, approvalPolicy, auditSink, new InMemoryCglibPatchBackupStore(), clock);
    }

    ManagedCglibPatchService(
            final CglibPatchEngine engine,
            final Predicate<CglibPatchRequest> approvalPolicy,
            final CglibPatchAuditSink auditSink,
            final CglibPatchBackupStore backupStore,
            final Clock clock) {
        this.engine = Objects.requireNonNull(engine, "engine");
        this.approvalPolicy = Objects.requireNonNull(approvalPolicy, "approvalPolicy");
        this.auditSink = Objects.requireNonNull(auditSink, "auditSink");
        this.backupStore = Objects.requireNonNull(backupStore, "backupStore");
        this.clock = Objects.requireNonNull(clock, "clock");
    }

    /**
     * 应用一次受管 CGLIB 修复。
     *
     * @param request 修复请求；不可为空。
     * @return 结果；不可为空；无论成功失败都会写审计。
     */
    public CglibPatchResult apply(final CglibPatchRequest request) {
        Objects.requireNonNull(request, "request");
        CglibPatchResult result = evaluate(request);
        auditSink.record(new CglibPatchAudit(
                request.hotUpdateRequest().version(),
                request.hotUpdateRequest().operator(),
                request.targetClass(),
                result.status(),
                clock.instant(),
                result.message()));
        return result;
    }

    private CglibPatchResult evaluate(final CglibPatchRequest request) {
        if (request.structuralChange()) {
            return new CglibPatchResult(CglibPatchResult.Status.STRUCTURAL_CHANGE_REJECTED,
                    request.targetClass(), "field or class structure changes require plugin replacement");
        }
        if (!approvalPolicy.test(request)) {
            return new CglibPatchResult(CglibPatchResult.Status.REJECTED,
                    request.targetClass(), "patch approval policy rejected target");
        }
        try {
            backupStore.save(operationId(request), request.targetClass(), request.originalClass());
        } catch (RuntimeException exception) {
            return new CglibPatchResult(CglibPatchResult.Status.FAILED,
                    request.targetClass(), "class backup failed: " + exception.getMessage());
        }
        try {
            CglibPatchResult result = Objects.requireNonNull(engine.apply(request), "engine result");
            if (result.status() == CglibPatchResult.Status.APPLIED) {
                return result;
            }
            return restoreAfterFailure(request, result);
        } catch (RuntimeException exception) {
            return restoreAfterFailure(request, new CglibPatchResult(CglibPatchResult.Status.FAILED,
                    request.targetClass(), "patch engine failed: " + exception.getMessage()));
        }
    }

    private CglibPatchResult restoreAfterFailure(
            final CglibPatchRequest request,
            final CglibPatchResult result) {
        try {
            restoreWithBackup(request);
            return result;
        } catch (RuntimeException exception) {
            return new CglibPatchResult(CglibPatchResult.Status.FAILED,
                    request.targetClass(), result.message() + "; restore failed: " + exception.getMessage());
        }
    }

    /**
     * 恢复一次已应用修复并删除备份。
     *
     * @param request 原修复请求；不可为空。
     */
    public void restore(final CglibPatchRequest request) {
        Objects.requireNonNull(request, "request");
        byte[] original = backupStore.find(operationId(request), request.targetClass())
                .orElseThrow(() -> new IllegalStateException("no CGLIB backup exists for patch"));
        restoreWithBackup(request, original);
        backupStore.remove(operationId(request), request.targetClass());
    }

    private void restoreWithBackup(final CglibPatchRequest request) {
        byte[] original = backupStore.find(operationId(request), request.targetClass())
                .orElseThrow(() -> new IllegalStateException("no CGLIB backup exists for patch"));
        restoreWithBackup(request, original);
    }

    private void restoreWithBackup(final CglibPatchRequest request, final byte[] original) {
        CglibPatchRequest backedUpRequest = new CglibPatchRequest(
                request.hotUpdateRequest(), request.targetClass(), request.methodName(), original,
                request.patchedClass(), request.structuralChange());
        engine.restore(backedUpRequest);
    }

    private static String operationId(final CglibPatchRequest request) {
        return request.hotUpdateRequest().type() + ":" + request.hotUpdateRequest().version();
    }
}
