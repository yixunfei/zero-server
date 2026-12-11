package group.zn.zero.rpc.query;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.error.RpcErrorCode;
import java.util.concurrent.TimeUnit;

/** CLI或外部生命周期线程的有界等待；业务handler与IO线程应继续使用异步接口。 @author zn */
public final class QueryAwait {
    private QueryAwait() { }

    /**
     * 等待已有查询，不发起或重试请求；本地期限到达仍表示远端结果可能未知。
     * @param result 已发起查询的完成阶段；本入口拥有其观察取消权，不可传共享业务future。
     * @param options 与实际QueryRuntime相同的启动快照。
     * @return 成功响应；原业务拒绝保持原错误码。
     * @throws Exception 超时/取消/中断/业务拒绝；中断标记保留，未完成观察者被取消。
     */
    public static EchoResponse response(final java.util.concurrent.CompletionStage<group.zn.zero.rpc.common.RpcResult<EchoResponse>> result,
            final QueryRuntimeOptions options) throws Exception {
        var future = result.toCompletableFuture();
        try {
            var response = future.get(options.requestTimeoutMillis(), TimeUnit.MILLISECONDS);
            if (!response.success()) throw ZeroException.of(response.errorCode(), "query failed", null);
            return response.result();
        } catch (java.util.concurrent.TimeoutException failure) {
            throw ZeroException.of(RpcErrorCode.REQUEST_TIMEOUT, "query deadline exceeded; remote result may be unknown", failure);
        } catch (InterruptedException failure) {
            Thread.currentThread().interrupt();
            throw failure;
        } finally { if (!future.isDone()) future.cancel(true); }
    }

}
