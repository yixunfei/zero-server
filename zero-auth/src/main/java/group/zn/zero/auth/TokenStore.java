package group.zn.zero.auth;

/** 登录服务 token 写口；同步 IO，由组合根注入执行域调用。 @author zn */
public interface TokenStore extends TokenVerifier {
    /** 原子创建有限期 token；线程安全。 @param playerId 玩家 ID。 @return 新凭据。
     * @throws group.zn.zero.core.error.ZeroException 失败时不得返回凭据。 */
    TokenGrant issue(String playerId);
    /** 撤销给定 token；线程安全、幂等。 @param token 凭据。
     * @throws group.zn.zero.core.error.ZeroException 后端不可用时不伪报成功。 */
    void revoke(String token);
    /** 固定窗口限流，计数存于共享后端；线程安全。
     * @param subject 入口派生的 IP 或规范化账号。 @param limit 窗口上限。 @param windowMillis 窗口毫秒。
     * @throws group.zn.zero.core.error.ZeroException 达到上限或后端不可用。 */
    void limit(String subject, int limit, long windowMillis);
}

