package group.zn.zero.net.http;

import group.zn.zero.net.RequestDeadline;
import group.zn.zero.net.ServerOptions;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;

/**
 * HTTP 请求处理器。
 *
 * @author zn
 */
@FunctionalInterface
public interface HttpRequestHandler {

    /**
     * 处理 HTTP 请求。
     *
     * @param request HTTP 请求；不可为空。
     * @return HTTP 响应信号；不可为空；线程安全性由实现声明。
     * @throws group.zn.zero.core.error.ZeroException 处理失败时抛出，必须绑定 ErrorCode。
     */
    CompletionStage<HttpResponse> handle(HttpRequest request);

    /** 可选的连接关闭通知，适用于持有可取消等待资源的处理器。@author zn */
    @FunctionalInterface
    interface WithDisconnect extends HttpRequestHandler {
        /**
         * @param request HTTP 请求；不可为空。
         * @param disconnected 响应完成前连接关闭时完成的只读信号；回调不得阻塞网络线程。
         * @return 实际响应阶段；不可为空。连接关闭不会自动取消该阶段。
         */
        CompletionStage<HttpResponse> handle(HttpRequest request, CompletionStage<Void> disconnected);

        /** 在没有网络连接的调用入口使用不触发的信号。 */
        @Override default CompletionStage<HttpResponse> handle(final HttpRequest request) {
            return handle(request, new CompletableFuture<Void>().minimalCompletionStage());
        }
    }

    /** 保留完整请求进入 HTTP 准入器时的原期限，排队和认证共享该期限。@author zn */
    @FunctionalInterface
    interface WithDeadline extends WithDisconnect {
        /**
         * @param request 完整请求，不可为空
         * @param disconnected 只读连接关闭信号，不取消实际业务
         * @param deadline 原请求期限，不可为空，不得重新分配
         * @return HTTP 响应观察阶段；线程安全性由实现声明
         */
        CompletionStage<HttpResponse> handle(HttpRequest request, CompletionStage<Void> disconnected, RequestDeadline deadline);

        /** 非服务器调用使用默认 HTTP 期限。 */
        @Override default CompletionStage<HttpResponse> handle(final HttpRequest request, final CompletionStage<Void> disconnected) {
            return handle(request, disconnected, RequestDeadline.after(ServerOptions.DEFAULT_HTTP_REQUEST_TIMEOUT));
        }
    }
}
