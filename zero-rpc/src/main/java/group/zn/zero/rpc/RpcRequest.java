package group.zn.zero.rpc;

import java.time.Instant;
import group.zn.zero.security.SecurityMetadataSnapshot;

/**
 * RPC 请求。
 *
 * @param correlationId 关联 ID。
 * @param replyTopic 响应 topic。
 * @param serviceName 服务名。
 * @param methodName 方法名。
 * @param traceId 链路追踪标识。
 * @param timeoutAt 超时时间。
 * @param mode 调用模式。
 * @param topic 传输 topic；为空时由传输层按服务名生成。
 * @param group 传输消费组；为空时由传输层配置决定。
 * @param partitionKey 分区键；为空时由传输层按 correlationId 处理。
 * @param securityMetadata 跨进程安全元数据快照；可为空表示本地或未认证调用。
 * @param payload 业务负载。
 * @param traceParent 可选观测上下文；空或55位可见ASCII，不作为身份授权。
 * @author zn
 */
public record RpcRequest(
        String correlationId,
        String replyTopic,
        String serviceName,
        String methodName,
        String traceId,
        Instant timeoutAt,
        RpcMode mode,
        String topic,
        String group,
        String partitionKey,
        SecurityMetadataSnapshot securityMetadata,
        byte[] payload,
        String traceParent) {

    /** 当前观测传播字段的互通预算；ASCII字符数等于线格式字节数。 */
    public static final int MAX_TRACE_PARENT_CHARACTERS = 55;

    /** 创建未携带父span的既有请求；安全元数据和载荷语义保持。 */
    public RpcRequest(final String correlationId, final String replyTopic, final String serviceName,
            final String methodName, final String traceId, final Instant timeoutAt, final RpcMode mode,
            final String topic, final String group, final String partitionKey,
            final SecurityMetadataSnapshot securityMetadata, final byte[] payload) {
        this(correlationId, replyTopic, serviceName, methodName, traceId, timeoutAt, mode,
                topic, group, partitionKey, securityMetadata, payload, "");
    }

    /**
     * 创建 RPC 请求。
     *
     * @param correlationId 关联 ID；不可为空。
     * @param replyTopic 响应 topic；不可为空。
     * @param serviceName 服务名；不可为空。
     * @param methodName 方法名；不可为空。
     * @param traceId 链路追踪标识；不可为空。
     * @param timeoutAt 超时时间；不可为空。
     * @param mode 调用模式；不可为空。
     * @param payload 业务负载；可为空。
     * @throws NullPointerException 当标准字段为空时抛出。
     */
    public RpcRequest(
            final String correlationId,
            final String replyTopic,
            final String serviceName,
            final String methodName,
            final String traceId,
            final Instant timeoutAt,
            final RpcMode mode,
            final byte[] payload) {
        this(correlationId, replyTopic, serviceName, methodName, traceId, timeoutAt, mode, "", "", "", null, payload);
    }

    /** Creates a request preserving the pre-metadata constructor shape. */
    public RpcRequest(
            final String correlationId, final String replyTopic, final String serviceName,
            final String methodName, final String traceId, final Instant timeoutAt, final RpcMode mode,
            final String topic, final String group, final String partitionKey, final byte[] payload) {
        this(correlationId, replyTopic, serviceName, methodName, traceId, timeoutAt, mode,
                topic, group, partitionKey, null, payload);
    }


    /** Validates and defensively copies request fields. */
    public RpcRequest {
        java.util.Objects.requireNonNull(correlationId, "correlationId");
        java.util.Objects.requireNonNull(replyTopic, "replyTopic");
        java.util.Objects.requireNonNull(serviceName, "serviceName");
        java.util.Objects.requireNonNull(methodName, "methodName");
        java.util.Objects.requireNonNull(traceId, "traceId");
        java.util.Objects.requireNonNull(timeoutAt, "timeoutAt");
        java.util.Objects.requireNonNull(mode, "mode");
        topic = topic == null ? "" : topic;
        group = group == null ? "" : group;
        partitionKey = partitionKey == null ? "" : partitionKey;
        traceParent = validatedTraceParent(traceParent);
        payload = payload == null ? new byte[0] : payload.clone();
    }

    /**
     * 替换可选父上下文；不改变身份/载荷，不自动追踪或重发。
     * @param value 空或有界ASCII上下文，null表示移除；语义由选定追踪adapter校验。
     * @return 不可变请求；载荷重新防御性复制，线程安全。
     */
    public RpcRequest withTraceParent(final String value) {
        return new RpcRequest(correlationId, replyTopic, serviceName, methodName, traceId, timeoutAt,
                mode, topic, group, partitionKey, securityMetadata, payload, value);
    }

    /** 只校验中立传输预算；不引入日志依赖或复制W3C语义解析。 */
    static String validatedTraceParent(final String value) {
        if (value == null || value.isEmpty()) return "";
        if (value.length() != MAX_TRACE_PARENT_CHARACTERS) throw new IllegalArgumentException("trace parent length is invalid");
        for (int index = 0; index < value.length(); index++) {
            char character = value.charAt(index);
            if (character < 0x21 || character > 0x7e) throw new IllegalArgumentException("trace parent must be visible ASCII");
        }
        return value;
    }

    /**
     * 返回业务负载副本。
     *
     * @return 可变字节数组副本；可能为空数组；无序；线程安全。
     */
    @Override
    public byte[] payload() {
        return payload.clone();
    }
}
