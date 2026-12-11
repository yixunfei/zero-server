package group.zn.zero.log;

/**
 * trace 采样策略 SPI。
 *
 * @author zn
 */
@FunctionalInterface
public interface TraceSampler {

    /**
     * 判断新 span 是否采样。
     *
     * @param name span 名称；不可为空。
     * @param parent 父上下文，可为空。
     * @return 采样时为 true。
     */
    boolean sample(String name, TraceContext parent);

    /** @return 全量采样策略。 */
    static TraceSampler always() { return (name, parent) -> true; }

    /** @return 零采样策略。 */
    static TraceSampler never() { return (name, parent) -> false; }
}
