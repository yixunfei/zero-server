package group.zn.zero.auth;

/** 仅在登录成功响应中发送的凭据；禁止记录 token。 @param token opaque token。
 * @param identity 对应身份。 @author zn */
public record TokenGrant(String token, TokenIdentity identity) {
    /** 返回脱敏文本；线程安全。 @return 固定摘要。 */
    @Override public String toString() { return "TokenGrant[redacted]"; }
}

