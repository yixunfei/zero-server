package group.zn.zero.log;

import java.util.concurrent.CompletionStage;

/**
 * OTLP 传输适配 SPI。具体 HTTP/gRPC 客户端放在独立 adapter 模块。
 *
 * @author zn
 */
@FunctionalInterface
public interface OtlpTransport {

    /**
     * 发送一个 span 到 OTLP 出口。
     *
     * @param span span 数据；不可为空。
     * @return 异步发送阶段；不可为空。
     */
    CompletionStage<Void> send(SpanData span);
}
