package group.zn.zero.auth;

/** 游戏服务只依赖此只读 token 校验口；调用发生在外部受管 IO 执行域。 @author zn */
public interface TokenVerifier {
    /** 读取权威 token 状态；线程安全、无本地有效身份缓存。
     * @param token 客户端 token。 @return 不可变身份。
     * @throws group.zn.zero.core.error.ZeroException 过期、撤销或依赖故障时拒绝。 */
    TokenIdentity verify(String token);
}

