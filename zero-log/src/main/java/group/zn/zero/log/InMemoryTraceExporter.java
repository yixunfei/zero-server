package group.zn.zero.log;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;

/**
 * 有界内存 exporter，供本地原型与测试使用。
 *
 * @author zn
 */
public final class InMemoryTraceExporter implements TraceExporter {

    private final int capacity;
    private final List<SpanData> spans = new ArrayList<>();
    /** 环形保留容量不足时的累计淘汰数，不把有限快照称完整历史。 */
    private long evicted;

    /**
     * 创建有界 exporter。
     *
     * @param capacity 最大 span 数；必须为正。
     */
    public InMemoryTraceExporter(final int capacity) {
        if (capacity <= 0) {
            throw new IllegalArgumentException("capacity must be positive");
        }
        this.capacity = capacity;
    }

    /** @see TraceExporter#export(SpanData) */
    @Override
    public synchronized CompletionStage<Void> export(final SpanData span) {
        if (spans.size() == capacity) {
            spans.removeFirst();
            evicted++;
        }
        spans.add(span);
        return CompletableFuture.completedFuture(null);
    }

    /** @return 有序不可变 span 快照；线程安全。 */
    public synchronized List<SpanData> spans() { return List.copyOf(spans); }
    /** @return 被保留容量淘汰的累计span数；线程安全，无敏感标签。 */
    public synchronized long evictedSpans() { return evicted; }
}
