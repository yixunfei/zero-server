package group.zn.zero.log;

import java.util.concurrent.CompletionStage;

/**
 * trace exporter 抽象。
 *
 * <p>实现必须异步处理外部 IO，导出失败不应阻塞业务 span 关闭路径。
 *
 * @author zn
 */
@FunctionalInterface
public interface TraceExporter extends AutoCloseable {

    /**
     * 异步导出一个已结束 span。
     *
     * @param span 已结束 span；不可为空。
     * @return 导出完成阶段；不可为空。
     */
    CompletionStage<Void> export(SpanData span);

    /** @throws Exception 释放 exporter 资源失败时抛出。 */
    @Override
    default void close() throws Exception {
        // 默认 exporter 没有外部资源。
    }
}
