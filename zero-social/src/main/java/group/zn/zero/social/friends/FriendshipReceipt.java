package group.zn.zero.social.friends;

import group.zn.zero.social.ReceiptStatus;
import java.util.Optional;

/** 主体的原始提交结果，不随之后的关系变化覆盖。
 * @param epoch 当前owner代际。 @param status 查询时点状态。 @param relationship 仅COMMITTED有值。
 * @author zn */
public record FriendshipReceipt(String epoch, ReceiptStatus status, Optional<Friendship> relationship) { }
