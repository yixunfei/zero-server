package group.zn.zero.rpc.query;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.common.RpcResult;
import group.zn.zero.rpc.error.RpcErrorCode;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeoutException;
import org.junit.jupiter.api.Test;

/** 两个CLI共用的实际等待与期限/中断交汇，不依赖broker或延长测试等待。 @author zn */
class QueryMainWaitTest {
    /** 本地观察先到期仍为请求超时，不能误报未发送或悄然重试。 */
    @Test void observerDeadlineReportsTimeoutAndCancelsOnlyItsFuture() throws Exception {
        var pending = new CompletableFuture<RpcResult<EchoResponse>>();
        var options = new QueryRuntimeOptions(1, 2, 90, 100, false, 1000, 4, 8);
        var failure = assertThrows(ZeroException.class, () -> QueryAwait.response(pending, options));
        assertEquals(RpcErrorCode.REQUEST_TIMEOUT, failure.errorCode());
        assertInstanceOf(TimeoutException.class, failure.getCause());
        assertTrue(pending.isCancelled());
        assertEquals("ok", QueryAwait.response(CompletableFuture.completedFuture(
                RpcResult.success(new EchoResponse("ok"))), options).text());
        var rejected = assertThrows(ZeroException.class, () -> QueryAwait.response(
                CompletableFuture.completedFuture(RpcResult.<EchoResponse>failure(RpcErrorCode.INVALID_REQUEST, "invalid")), options));
        assertEquals(RpcErrorCode.INVALID_REQUEST, rejected.errorCode());
    }

    /** 入口中断标记保留给后续资源清理，测试结束清除本测试设置的标记。 */
    @Test void interruptionIsPreservedAndPendingObservationCancelled() {
        var pending = new CompletableFuture<RpcResult<EchoResponse>>();
        try {
            Thread.currentThread().interrupt();
            assertThrows(InterruptedException.class, () -> QueryAwait.response(pending, QueryRuntimeOptions.defaults()));
            assertTrue(Thread.currentThread().isInterrupted());
            assertTrue(pending.isCancelled());
        } finally { Thread.interrupted(); }
    }
}
