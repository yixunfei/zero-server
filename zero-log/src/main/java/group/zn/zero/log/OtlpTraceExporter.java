package group.zn.zero.log;

import java.util.Objects;
import java.util.concurrent.CompletionStage;

/**
 * OTLP exporter 的中立适配器。
 *
 * <p>发送失败在异步阶段结束，不阻塞 span close；transport 的重试、批量和背压由具体 adapter 管理。
 *
 * @author zn
 */
public final class OtlpTraceExporter implements TraceExporter {

    private final OtlpTransport transport;

    /**
     * 创建 OTLP exporter。
     *
     * @param transport OTLP 传输；不可为空。
     */
    public OtlpTraceExporter(final OtlpTransport transport) {
        this.transport = Objects.requireNonNull(transport, "transport");
    }

    /** @see TraceExporter#export(SpanData) */
    @Override
    public CompletionStage<Void> export(final SpanData span) {
        return transport.send(Objects.requireNonNull(span, "span"));
    }
}
