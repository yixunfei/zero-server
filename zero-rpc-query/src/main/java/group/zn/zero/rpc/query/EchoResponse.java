package group.zn.zero.rpc.query;

/** 只读查询结果，不可变且线程安全。@param text 原样返回的受限文本。 @author zn */
public record EchoResponse(String text) {
    /** 校验文本；无外部变更，非法/null/超限输入抛绑定 RPC 错误码的异常。 */
    public EchoResponse { QueryText.encode(text); }
}
