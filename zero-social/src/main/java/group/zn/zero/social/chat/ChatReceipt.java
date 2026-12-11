package group.zn.zero.social.chat;

import group.zn.zero.social.ReceiptStatus;
import java.util.Optional;

/** 本人消息收据查询，不表达客户端送达状态。
 * @param epoch 当前owner代际。 @param status 查询时点状态。 @param message 仅COMMITTED有值。
 * @author zn */
public record ChatReceipt(String epoch, ReceiptStatus status, Optional<ChatMessage> message) { }
