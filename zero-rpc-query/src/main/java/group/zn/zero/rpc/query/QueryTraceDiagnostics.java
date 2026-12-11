package group.zn.zero.rpc.query;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.log.LogErrorCode;
import group.zn.zero.log.SpanData;
import java.io.PrintStream;
import java.util.List;

/** 所选诊断追踪的有界关闭报告；不输出任意属性、身份、载荷或异常正文。 @author zn */
final class QueryTraceDiagnostics {
    private QueryTraceDiagnostics() { }

    /** 借用输出流，不关闭；只有runtime已验证的固定角色和有界span快照可以调用。 */
    static void write(final PrintStream output, final String role, final List<SpanData> spans,
            final QueryTracing.Snapshot snapshot, final long evicted, final boolean complete) {
        if (!role.equals("caller") && !role.equals("provider") || spans.size() > 4096) throw QuerySettings.invalid();
        String phase = complete ? "complete" : "incomplete";
        for (SpanData span : spans) {
            var context = span.context();
            output.println("QUERY_TRACE operation=rpc.query role=" + role + " phase=" + phase
                    + " trace=" + context.traceId() + " span=" + context.spanId()
                    + " parent=" + (context.parentSpanId() == null ? "-" : context.parentSpanId())
                    + " kind=" + span.kind().name() + " started=" + span.startedAt() + " ended=" + span.endedAt()
                    + " status=" + (span.error() == null ? "OK" : span.error().name())
                    + " attempts=" + count(span, "rpc.attempts") + " unknownOutcomes=" + count(span, "rpc.unknown_outcomes"));
        }
        output.println("QUERY_TRACE_SUMMARY role=" + role + " phase=" + phase + " retained=" + spans.size()
                + " evicted=" + evicted + " active=" + snapshot.active() + " omitted=" + snapshot.omitted()
                + " exporting=" + snapshot.export().inFlight() + " exportFailures=" + snapshot.exportFailures()
                + " observationFailures=" + snapshot.observationFailures());
        if (output.checkError()) throw ZeroException.of(LogErrorCode.SINK_FAILED, "query trace diagnostic output failed", null);
    }

    /** 只允许固定键的0..8计数，不将任意业务属性作为输出。 */
    private static String count(final SpanData span, final String key) {
        String value = span.attributes().get(key);
        return value != null && value.length() == 1 && value.charAt(0) >= '0' && value.charAt(0) <= '8' ? value : "-";
    }
}
