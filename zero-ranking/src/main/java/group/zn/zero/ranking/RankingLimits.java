package group.zn.zero.ranking;

/**
 * 内存排行榜的每实例硬预算；仅正数，无无限/关闭哨兵，不创建资源。
 * @param maxBoards 活跃榜单赛季总数，包含取消但尚未退役的榜单。
 * @param maxEntriesPerBoard 单榜玩家上限。
 * @param maxEntriesTotal 全实例玩家条目上限，同一玩家在不同榜分别计数。
 * @param maxReceiptsPerBoard 单榜精确评分收据上限。
 * @param maxReceiptsTotal 全实例收据上限；收据只经明确确认或赛季退役释放。
 * @param maxQueryEntries 单次Top查询上限。
 * @param maxIdentifierLength 每个标识的UTF-16代码单元上限；限制所有保留键的内存大小。
 * @author zn
 */
public record RankingLimits(int maxBoards, int maxEntriesPerBoard, int maxEntriesTotal,
        int maxReceiptsPerBoard, int maxReceiptsTotal, int maxQueryEntries, int maxIdentifierLength) {
    /** 构造前校验范围与跨字段预算；非法配置不创建榜单或索引。 */
    public RankingLimits {
        bounded(maxBoards, 10_000);
        bounded(maxEntriesPerBoard, 1_000_000);
        bounded(maxEntriesTotal, 1_000_000);
        bounded(maxReceiptsPerBoard, 1_000_000);
        bounded(maxReceiptsTotal, 1_000_000);
        bounded(maxQueryEntries, 1000);
        bounded(maxIdentifierLength, 1024);
        if (maxEntriesPerBoard > maxEntriesTotal || maxReceiptsPerBoard > maxReceiptsTotal
                || maxQueryEntries > maxEntriesPerBoard) {
            throw new IllegalArgumentException("ranking per-board budget exceeds total or query exceeds entries");
        }
    }

    /** 有界默认，保留原单榜收据65536与Top100；总量现在也受限。 */
    public static RankingLimits defaults() {
        return new RankingLimits(64, 100_000, 1_000_000, 65_536, 262_144, 100, 128);
    }

    private static void bounded(final int value, final int maximum) {
        if (value < 1 || value > maximum) throw new IllegalArgumentException("ranking budget out of range");
    }
}
