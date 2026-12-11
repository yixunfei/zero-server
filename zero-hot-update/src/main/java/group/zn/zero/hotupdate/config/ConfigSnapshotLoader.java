package group.zn.zero.hotupdate.config;

import java.time.Instant;

/** 无发布副作用的初始快照加载端口；不创建执行器或运行期重载服务。 @author zn */
public final class ConfigSnapshotLoader {
    private ConfigSnapshotLoader() { }

    /**
     * 阻塞加载一个 v1 候选，不向其他读取者发布；应在受管 IO 执行器上调用。
     * 方法可并发调用，源文件在调用期间须静止；不改变文件或全局状态。
     * @param definition 含 typed decoder 和读取策略的表定义。
     * @param <K> 主键类型。
     * @param <V> 值类型；调用者负责保证值不可变。
     * @return 不可变且按 CSV 排序的快照，可为空表；值的线程安全由 V 保证。
     * @throws group.zn.zero.core.error.ZeroException 读取、解析、预算或解码/校验失败。
     */
    public static <K, V> ConfigTableSnapshot<K, V> load(final ConfigTableDefinition<K, V> definition) {
        return CsvConfigTableLoader.load(definition, 1, Instant.now());
    }
}
