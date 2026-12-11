package group.zn.zero.data.json.http;

/**
 * 脱敏请求结果；线程安全，不含 token、正文、ID、原始头或后端异常。
 * @param traceId 服务端追踪 ID。 @param subject 已认证主体，未认证为空。
 * @param domain 已授权域，未授权为空。 @param operation 已授权操作，未授权为空。
 * @param status HTTP 状态。 @param errorCode 稳定错误码，成功为空。 @param elapsedNanos 单调耗时。
 * @author zn
 */
public record DocumentHttpObservation(String traceId, String subject, String domain, String operation,
        int status, String errorCode, long elapsedNanos) { }
