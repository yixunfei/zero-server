package group.zn.zero.social.chat;

import java.util.List;

/** 查询时点的窗口快照；messages按sequence递增并独立不可变，可分页，不是完整历史承诺。
 * @param epoch 进程状态代际。 @param channel 频道。 @param firstSequence 当前窗口首序号，空时0。
 * @param lastSequence 最新提交序号，空时0。 @param historyGap 游标早于保留窗口。
 * @param messages 游标后的有界消息。 @author zn */
public record ChatHistory(String epoch, String channel, long firstSequence, long lastSequence,
        boolean historyGap, List<ChatMessage> messages) {
    /** 防止暴露调用者可变集合。 */
    public ChatHistory { messages = List.copyOf(messages); }
}
