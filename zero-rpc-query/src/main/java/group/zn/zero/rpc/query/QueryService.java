package group.zn.zero.rpc.query;

import group.zn.zero.rpc.common.RpcMethod;
import group.zn.zero.rpc.common.RpcResult;
import group.zn.zero.rpc.common.RpcService;
import java.util.concurrent.CompletionStage;

/** 查询双端共用接口，局部 v1 契约，不持有游戏状态。 @author zn */
@RpcService(name = "prototype.query", version = 1)
public interface QueryService {
    /**
     * 只读回显，无业务状态变更，允许重复执行；超时不证明远端未执行。
     * @param request 不可为空的严格文本输入。
     * @return 异步不可变 RPC 结果；线程安全。认证/输入/超时失败绑定既有 RPC 错误码。
     */
    @RpcMethod(id = 1, timeoutMillis = 3000, idempotent = true)
    CompletionStage<RpcResult<EchoResponse>> echo(EchoRequest request);
}
