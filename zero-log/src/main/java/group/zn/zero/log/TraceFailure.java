package group.zn.zero.log;

import java.util.Objects;
import java.util.concurrent.CancellationException;
import java.util.concurrent.CompletionException;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeoutException;

/** 追踪只导出固定失败分类，不持有业务异常消息、堆栈、cause或载荷。 @author zn */
public enum TraceFailure {
    /** 业务或技术错误；详细稳定ErrorCode应走安全日志。 */
    FAILURE,
    /** 本地观察期限耗尽，不证明远端未执行。 */
    TIMEOUT,
    /** 观察被取消，不证明实际操作已撤销。 */
    CANCELLED;

    /**
     * 有界拆开标准异步包装，仅返回固定分类，不保存异常对象。
     * @param failure 原失败，不可为空。
     * @return 不含敏感内容的分类；线程安全，无外部资源。
     */
    public static TraceFailure from(final Throwable failure) {
        Throwable current = Objects.requireNonNull(failure, "failure");
        for (int depth = 0; depth < 8 && (current instanceof CompletionException || current instanceof ExecutionException); depth++) {
            Throwable cause = current.getCause();
            if (cause == null || cause == current) break;
            current = cause;
        }
        if (current instanceof CancellationException) return CANCELLED;
        if (current instanceof TimeoutException) return TIMEOUT;
        return FAILURE;
    }
}
