package group.zn.zero.social.chat;

import group.zn.zero.social.internal.SocialInputs;

/** 正数预算；窗口可滑动，收据保留到本进程owner生命周期结束，满时拒绝新意图。
 * @param maxChannels 固定频道数。 @param maxSubjects 已发送主体数。
 * @param maxMessagesPerChannel 每频道窗口消息数。 @param maxMessagesTotal 总窗口消息数。
 * @param maxMessageBytes 单条UTF-8文本字节。 @param maxWindowBytesPerChannel 每频道文本字节。
 * @param maxWindowBytesTotal 总窗口文本字节。 @param maxReceiptsPerChannel 每频道收据数。
 * @param maxReceiptsTotal 总收据数。 @param maxSendsPerWindow 主体在固定窗口允许的新消息数。
 * @param rateWindowMillis 速率窗口毫秒。 @param maxQueryMessages 单次查询条数。
 * @author zn */
public record ChatLimits(int maxChannels, int maxSubjects, int maxMessagesPerChannel, int maxMessagesTotal,
        int maxMessageBytes, int maxWindowBytesPerChannel, int maxWindowBytesTotal,
        int maxReceiptsPerChannel, int maxReceiptsTotal, int maxSendsPerWindow,
        int rateWindowMillis, int maxQueryMessages) {
    /** 配置检查先于任何组件状态或外部资源取得。 */
    public ChatLimits {
        for (int count : new int[] {maxChannels, maxSubjects, maxMessagesPerChannel, maxMessagesTotal,
                maxReceiptsPerChannel, maxReceiptsTotal, maxSendsPerWindow, maxQueryMessages}) {
            SocialInputs.positive(count, 1_000_000);
        }
        SocialInputs.positive(maxMessageBytes, 65_536);
        SocialInputs.positive(maxWindowBytesPerChannel, 64 * 1024 * 1024);
        SocialInputs.positive(maxWindowBytesTotal, 256 * 1024 * 1024);
        SocialInputs.positive(rateWindowMillis, 3_600_000);
        if (maxMessagesPerChannel > maxMessagesTotal || maxMessageBytes > maxWindowBytesPerChannel
                || maxWindowBytesPerChannel > maxWindowBytesTotal || maxReceiptsPerChannel > maxReceiptsTotal
                || maxQueryMessages > maxMessagesPerChannel) throw new IllegalArgumentException("conflicting chat limits");
    }
    /** @return 有界参考默认；调用方可显式覆盖，不存在0表示无限的语义。 */
    public static ChatLimits defaults() {
        return new ChatLimits(16, 1024, 100, 1600, 1024, 102_400, 1_638_400, 4096, 16_384, 20, 1000, 100);
    }
}
