/*
 * ${generatedMarker}. Do not edit manually.
 */
package ${packageName};

<#list imports as import>
import ${import};
</#list>

/**
 * 生成协议事件分发器。
 * 注册操作线程不安全：在启动阶段完成注册并安全发布，或由调用方串行化注册和分发。
 * 注册完成后可并发分发，业务状态的线程安全性由 BO 及其执行域保证。
 */
public final class GeneratedProtocolDispatcher {

    /**
     * 协议处理器表。
     */
    private final Map<Integer, Handler> handlers = new HashMap<>();

    /** 类型化异步处理器；启动时注册后安全发布。 */
    private final Map<Integer, java.util.function.Function<ZeroReader,
            java.util.concurrent.CompletionStage<Object>>> asyncHandlers = new HashMap<>();
<#if hasJsonHandlers>
    /** JSON payload 同步处理器；仅为声明 json-gson 的协议注册。 */
    private final Map<Integer, JsonHandler> jsonHandlers = new HashMap<>();

    /** JSON payload 异步处理器；仅为声明 json-gson 的协议注册。 */
    private final Map<Integer, java.util.function.Function<byte[],
            java.util.concurrent.CompletionStage<Object>>> asyncJsonHandlers = new HashMap<>();
</#if>
<#list registrations as registration>

    /**
     * ${registration.boName} 业务接口。
     */
    private ${registration.boName} ${registration.fieldName};
</#list>

<#list registrations as registration>
    /** 注册类型化异步 BO；与同步入口独立，结果由框架直接返回。
     * @param bo 异步业务。 @param <R> 返回类型；启动线程调用，重复注册替换原处理器。 */
    public <R> void ${registration.registerName}Async(final ${registration.boName}.Async<R> bo) {
        Objects.requireNonNull(bo, "bo");
<#list registration.handlers as handler>
        asyncHandlers.put(ProtocolIds.${handler.protocolConstant}, payload -> {
            ${handler.requestMessage} request = ${handler.codecName}.INSTANCE.read(payload);
            requireFullyRead(payload);
            return Objects.requireNonNull(bo.${handler.methodName}(${handler.arguments}), "business stage")
                    .thenApply(value -> (Object) value);
        });
<#if handler.jsonEnabled>
        asyncJsonHandlers.put(ProtocolIds.${handler.protocolConstant}, payload -> {
            ${handler.requestMessage} request = ${handler.jsonCodecName}.INSTANCE.decode(
                    GeneratedProtocolDefinitions.require(ProtocolIds.${handler.protocolConstant}), payload);
            return Objects.requireNonNull(bo.${handler.methodName}(${handler.arguments}), "business stage")
                    .thenApply(value -> (Object) value);
        });
</#if>
</#list>
    }
<#list registration.handlers as handler>

    /** 为同一异步 BO 创建类型化帧端点，供本地或 TCP 入口共用。
     * @param bo 业务。 @param responseId 响应号。 @param responseCodec 响应 codec。
     * @param <R> 结果类型。 @return 无状态端点；线程安全性由 BO 决定。 */
    public static <R> group.zn.zero.protocol.AsyncProtocolEndpoint<${handler.requestMessage}, ${handler.resultType}>
            endpoint${registration.boName}${handler.methodName}(final ${registration.boName}.Async<R> bo,
            final int responseId, final group.zn.zero.protocol.codec.ZeroPayloadCodec<${handler.resultType}> responseCodec) {
        Objects.requireNonNull(bo, "bo");
        return new group.zn.zero.protocol.AsyncProtocolEndpoint<>(ProtocolIds.${handler.protocolConstant},
                ${handler.codecName}.INSTANCE, responseId, responseCodec, request -> bo.${handler.methodName}(${handler.arguments}));
    }
<#if handler.jsonEnabled>

    /** 创建与声明 json-gson 的请求定义相匹配的异步 JSON 帧端点。 */
    public static <R> group.zn.zero.protocol.AsyncProtocolEndpoint<${handler.requestMessage}, ${handler.resultType}>
            endpoint${registration.boName}${handler.methodName}Json(final ${registration.boName}.Async<R> bo,
            final int responseId, final group.zn.zero.protocol.codec.ZeroPayloadCodec<${handler.resultType}> responseCodec) {
        Objects.requireNonNull(bo, "bo");
        var definition = GeneratedProtocolDefinitions.require(ProtocolIds.${handler.protocolConstant});
        return new group.zn.zero.protocol.AsyncProtocolEndpoint<>(ProtocolIds.${handler.protocolConstant},
                ${handler.jsonCodecName}.INSTANCE.asPayloadCodec(definition), responseId, responseCodec,
                request -> bo.${handler.methodName}(${handler.arguments}));
    }
</#if>
</#list>
</#list>

    /** 分发并等待真实异步业务完成；不阻塞、不收集跨请求状态。
     * @param protocolId 协议号。 @param payload 请求内容。 @return 实际结果或失败阶段；线程安全。
     * 未注册、解码失败或 BO 同步失败均转为失败阶段。 */
    public java.util.concurrent.CompletionStage<Object> dispatchAsync(final int protocolId, final byte[] payload) {
        try {
            var handler = asyncHandlers.get(protocolId);
            if (handler == null) throw ZeroException.of(ProtocolErrorCode.PROTOCOL_NOT_FOUND);
            return handler.apply(ZeroReader.readOnly(Objects.requireNonNull(payload, "payload")));
        } catch (RuntimeException failure) {
            return java.util.concurrent.CompletableFuture.failedFuture(failure);
        }
    }
<#if hasJsonHandlers>

    /** 分发 JSON payload 并等待真实异步业务完成。 */
    public java.util.concurrent.CompletionStage<Object> dispatchJsonAsync(final int protocolId, final byte[] payload) {
        try {
            var handler = asyncJsonHandlers.get(protocolId);
            if (handler == null) throw ZeroException.of(ProtocolErrorCode.PROTOCOL_NOT_FOUND);
            return handler.apply(Objects.requireNonNull(payload, "payload"));
        } catch (RuntimeException failure) {
            return java.util.concurrent.CompletableFuture.failedFuture(failure);
        }
    }
</#if>
<#list registrations as registration>

    /**
     * 注册 ${registration.boName}。
     *
     * @param bo 业务接口；不可为空。
     * @throws NullPointerException 当业务接口为空时抛出。
     */
    public void ${registration.registerName}(final ${registration.boName} bo) {
        this.${registration.fieldName} = Objects.requireNonNull(bo, "bo");
<#list registration.handlers as handler>
        handlers.put(ProtocolIds.${handler.protocolConstant}, payload -> {
            ${handler.requestMessage} request = ${handler.codecName}.INSTANCE.read(payload);
            requireFullyRead(payload);
            ${registration.fieldName}.${handler.methodName}(${handler.arguments});
        });
<#if handler.jsonEnabled>
        jsonHandlers.put(ProtocolIds.${handler.protocolConstant}, payload -> {
            ${handler.requestMessage} request = ${handler.jsonCodecName}.INSTANCE.decode(
                    GeneratedProtocolDefinitions.require(ProtocolIds.${handler.protocolConstant}), payload);
            ${registration.fieldName}.${handler.methodName}(${handler.arguments});
        });
</#if>
</#list>
    }
</#list>

    /**
     * 分发协议 payload。
     *
     * @param protocolId 协议号。
     * @param payload payload 字节；不可为空。
     * 调用期间数组必须保持稳定；同步读取后仅向 BO 传递自持有 DTO。
     * @return true 表示找到并执行处理器；false 表示没有匹配处理器。
     * @throws NullPointerException 当 payload 为空时抛出。
     * @throws ZeroException payload 畸形或存在对象外尾随数据时抛出，且不执行 BO。
     */
    public boolean dispatch(final int protocolId, final byte[] payload) {
        Objects.requireNonNull(payload, "payload");
        Handler handler = handlers.get(protocolId);
        if (handler == null) {
            return false;
        }
        handler.handle(ZeroReader.readOnly(payload));
        return true;
    }
<#if hasJsonHandlers>

    /** 分发 JSON payload。
     * @param protocolId 协议号。 @param payload UTF-8 JSON payload。
     * @return true 表示找到并执行处理器；false 表示没有匹配 JSON 协议。
     */
    public boolean dispatchJson(final int protocolId, final byte[] payload) {
        Objects.requireNonNull(payload, "payload");
        JsonHandler handler = jsonHandlers.get(protocolId);
        if (handler == null) {
            return false;
        }
        handler.handle(payload);
        return true;
    }
</#if>

    /**
     * 直接分发不可变帧；业务仍接收既有 DTO/参数，内容自持有且无需释放。
     * @param frame 协议帧，不可为空。
     * @return 是否找到处理器；变更业务状态，线程安全性由 BO 决定。
     * @throws NullPointerException 帧为空。
     * @throws ZeroException payload 畸形或存在对象外尾随数据时抛出，且不执行 BO。
     */
    public boolean dispatchFrame(final group.zn.zero.protocol.ProtocolFrame frame) {
        Objects.requireNonNull(frame, "frame");
        Handler handler = handlers.get(frame.protocolId());
        if (handler == null) {
            return false;
        }
        handler.handle(frame.payloadReader());
        return true;
    }

    /** 在业务产生副作用前验证完整消息；对象内扩展字段已由 codec 消费。 */
    private static void requireFullyRead(final ZeroReader payload) {
        if (payload.isReadable()) {
            throw ZeroException.of(ProtocolErrorCode.DECODE_FAILED,
                    "payload has trailing bytes: " + payload.readableBytes(), null);
        }
    }

    /**
     * 生成协议处理器。
     */
    @FunctionalInterface
    private interface Handler {

        /**
         * 处理 payload。
         *
         * @param payload 独占游标的只读读取器；不可为空。
         */
        void handle(ZeroReader payload);
    }
<#if hasJsonHandlers>

    /** JSON payload handler。 */
    @FunctionalInterface
    private interface JsonHandler {

        /** @param payload UTF-8 JSON payload；不可为空。 */
        void handle(byte[] payload);
    }
</#if>
}
