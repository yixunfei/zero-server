package group.zn.zero.rpc.query;

/** 只读查询输入，不可变且线程安全。@param text 严格 UTF-8 文本，最多 4096 字节。 @author zn */
public record EchoRequest(String text) {
    /** 校验文本；无外部变更，非法/null/超限输入抛绑定 RPC 错误码的异常。 */
    public EchoRequest { QueryText.encode(text); }
}
