package group.zn.zero.rpc.security;

import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityMetadataAssertion;
import group.zn.zero.security.SecurityMetadataVerifier;
import java.io.DataOutputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.security.DigestOutputStream;
import java.security.MessageDigest;
import java.time.Instant;
import java.util.Base64;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;

/**
 * 将既有签名身份绑定到一个完整RPC请求；不取得资源、不授权业务或实现幂等。
 * 路由/载荷摘要进入已有assertionReference，线格式保持兼容；旧未绑定身份不会被本接口接受。
 * 接收方仍须检查目标权限和可信调用来源，防重放/写入记录属于业务提交边界。
 * @author zn
 */
public final class RpcRequestAssertion {
    private RpcRequestAssertion() { }

    /**
     * 为已认证主体创建单次委托；请求期限不得超过身份期限，禁止直接复用已签请求。
     * @param request 未携带安全元数据的不可变请求，载荷和路由已受调用方预算限制。
     * @param context 本次可信身份，关联及追踪须与请求一致；不得从业务JSON直接构造。
     * @param assertion 部署所有者提供的签名器；秘密生命周期仍归调用方。
     * @return 新的不可变请求；原对象不变，不携带认证token。
     * @throws IllegalArgumentException 关联、期限或身份不匹配。
     */
    public static RpcRequest sign(final RpcRequest request, final SecurityContext context,
            final SecurityMetadataAssertion assertion) {
        Objects.requireNonNull(request, "request");
        Objects.requireNonNull(context, "context");
        Objects.requireNonNull(assertion, "assertion");
        Instant now = Instant.now();
        if (request.securityMetadata() != null || context.expired(now)
                || context.authenticatedAt().isAfter(now) || !request.timeoutAt().isAfter(now)
                || request.timeoutAt().isAfter(context.expiresAt())
                || !request.correlationId().equals(context.correlationId())
                || !request.traceId().equals(context.traceId())) {
            throw new IllegalArgumentException("RPC delegation identity or deadline mismatch");
        }
        var metadata = SecurityMetadataAssertion.signed(context, reference(request), assertion);
        return new RpcRequest(request.correlationId(), request.replyTopic(), request.serviceName(),
                request.methodName(), request.traceId(), request.timeoutAt(), request.mode(),
                request.topic(), request.group(), request.partitionKey(), metadata,
                request.payload(), request.traceParent());
    }

    /**
     * 先验证请求绑定，再调用部署验证器；返回可信身份或null，失败不泄漏载荷/签名。
     * 异步验证完成时重新检查原期限，取消观察不取消验证器；不创建线程或重新起算预算。
     * @param request 接收到的不可变请求。
     * @param verifier 已配置密钥/发行者/身份期限规则的可信验证器。
     * @return 只读完成阶段，null表示拒绝；此身份不代表业务权限已经通过。
     */
    public static CompletionStage<SecurityContext> verify(final RpcRequest request,
            final SecurityMetadataVerifier verifier) {
        return verify(request, verifier, Instant::now, System::nanoTime);
    }

    /** 同时保留墙钟期限与入口单调预算；包内时钟入口用于确定性验证回拨/异步交汇。 */
    static CompletionStage<SecurityContext> verify(final RpcRequest request,
            final SecurityMetadataVerifier verifier, final java.util.function.Supplier<Instant> clock,
            final java.util.function.LongSupplier ticker) {
        Objects.requireNonNull(request, "request");
        Objects.requireNonNull(verifier, "verifier");
        long started = ticker.getAsLong();
        var metadata = request.securityMetadata();
        Instant now = clock.get();
        if (metadata == null || !request.timeoutAt().isAfter(now)
                || request.timeoutAt().isAfter(metadata.expiresAt())
                || !request.correlationId().equals(metadata.correlationId())
                || !request.traceId().equals(metadata.traceId())
                || !reference(request).equals(metadata.assertionReference())) {
            return CompletableFuture.<SecurityContext>completedFuture(null).minimalCompletionStage();
        }
        final long remaining;
        try { remaining = java.time.Duration.between(now, request.timeoutAt()).toNanos(); }
        catch (ArithmeticException invalid) {
            return CompletableFuture.<SecurityContext>completedFuture(null).minimalCompletionStage();
        }
        CompletionStage<SecurityContext> verification;
        try { verification = verifier.verify(metadata, now); }
        catch (RuntimeException failure) {
            return CompletableFuture.<SecurityContext>completedFuture(null).minimalCompletionStage();
        }
        if (verification == null) {
            return CompletableFuture.<SecurityContext>completedFuture(null).minimalCompletionStage();
        }
        var result = new CompletableFuture<SecurityContext>();
        verification.whenComplete((context, failure) -> {
            Instant finished = clock.get();
            boolean accepted = failure == null && context != null
                    && ticker.getAsLong() - started < remaining
                    && request.timeoutAt().isAfter(finished) && !context.expired(finished)
                    && metadata.subject().equals(context.subject())
                    && metadata.permissions().containsAll(context.permissions())
                    && metadata.correlationId().equals(context.correlationId())
                    && metadata.traceId().equals(context.traceId());
            result.complete(accepted ? context : null);
        });
        return result.minimalCompletionStage();
    }

    /** 使用长度前缀和明确版本，避免字段拼接歧义；摘要不包含待生成的安全元数据。 */
    private static String reference(final RpcRequest request) {
        try {
            var digest = MessageDigest.getInstance("SHA-256");
            try (var output = new DataOutputStream(new DigestOutputStream(OutputStream.nullOutputStream(), digest))) {
                output.writeInt(1);
                for (String value : java.util.List.of(request.correlationId(), request.replyTopic(),
                        request.serviceName(), request.methodName(), request.traceId(), request.mode().name(),
                        request.topic(), request.group(), request.partitionKey(), request.traceParent())) {
                    byte[] bytes = value.getBytes(StandardCharsets.UTF_8);
                    output.writeInt(bytes.length); output.write(bytes);
                }
                output.writeLong(request.timeoutAt().toEpochMilli());
                byte[] payload = request.payload();
                output.writeInt(payload.length); output.write(payload);
            }
            return "rpc-request-v1:" + Base64.getUrlEncoder().withoutPadding().encodeToString(digest.digest());
        } catch (java.io.IOException | java.security.NoSuchAlgorithmException failure) {
            throw new IllegalStateException("RPC request assertion unavailable", failure);
        }
    }
}
