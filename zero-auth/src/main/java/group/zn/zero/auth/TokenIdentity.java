package group.zn.zero.auth;

/** 已验证身份快照；校验后发生的撤销不取消已准入请求。 @param playerId 玩家 ID。
 * @param expiresAtEpochMillis 到期时间。 @author zn */
public record TokenIdentity(String playerId, long expiresAtEpochMillis) { }

