package group.zn.zero.game.persistence;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.data.error.DataErrorCode;
import java.util.concurrent.CompletionException;

/** 异步仓库错误的统一脱敏映射。 @author zn */
final class RepositoryFailures {
    private RepositoryFailures() { }
    /** 解开异步异常包装。 @param error 异常。 @return 根业务异常。 */
    static Throwable unwrap(Throwable error) {
        while (error instanceof CompletionException && error.getCause() != null) error = error.getCause();
        return error;
    }
    /** 只把确定的 CAS 冲突认作竞争，网络错误不能当作“未写入”。 */
    static boolean conflict(Throwable error) {
        return unwrap(error) instanceof ZeroException failure && failure.errorCode() == DataErrorCode.VERSION_CONFLICT;
    }
    /** 保留领域错误，其余读写错误按未知/不可用区分。 */
    static ZeroException map(Throwable error, GameDataError fallback) {
        if (unwrap(error) instanceof ZeroException failure && failure.errorCode() instanceof GameDataError) return failure;
        return fallback.failure();
    }
}

