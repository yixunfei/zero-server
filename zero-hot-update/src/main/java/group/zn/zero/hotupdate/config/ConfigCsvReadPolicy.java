package group.zn.zero.hotupdate.config;

/**
 * CSV 读取资源与表头策略；不可变、线程安全，不负责业务字段解码。
 *
 * @param maxContentBytes 实际输入字节上限，1 至 16 MiB。
 * @param maxRows 数据记录上限，不含表头。
 * @param maxColumns 表头列数上限。
 * @param maxCellBytes 解码后单元格的 UTF-8 字节上限，也适用于表头。
 * @param exactHeaders 是否要求表头与必需列集合完全一致；不要求列顺序。
 * @author zn
 */
public record ConfigCsvReadPolicy(
        int maxContentBytes, long maxRows, int maxColumns, int maxCellBytes, boolean exactHeaders) {

    /** 构造有界策略；非法预算抛出 IllegalArgumentException，无 IO 或数据变更。 */
    public ConfigCsvReadPolicy {
        if (maxContentBytes < 1 || maxContentBytes > 16 * 1024 * 1024
                || maxRows < 1 || maxColumns < 1 || maxCellBytes < 1) {
            throw new IllegalArgumentException("invalid config CSV read budget");
        }
    }

    /** @return 既有手写定义的必需列策略；不可变、线程安全，无副作用。 */
    public static ConfigCsvReadPolicy defaults() {
        return new ConfigCsvReadPolicy(16 * 1024 * 1024, Long.MAX_VALUE,
                Integer.MAX_VALUE, Integer.MAX_VALUE, false);
    }

    /** @return 已确认生成 profile 的完整表头策略；不可变、线程安全，无副作用。 */
    public static ConfigCsvReadPolicy startupProfile() {
        return new ConfigCsvReadPolicy(4 * 1024 * 1024, 10_000, 32, 4096, true);
    }
}
