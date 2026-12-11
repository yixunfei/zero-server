package group.zn.zero.game.persistence;

import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Optional;

/**
 * Outbox 投递状态端口；实现必须用事件 ID 和 lease token 做条件更新。
 * @author zn
 */
public interface OutboxStore {
    /** 原子领取到期事件；结果有界且按存储顺序返回。 */
    List<OutboxClaim> claimDue(String owner, Instant now, int limit, Duration lease);

    /** broker 成功确认后推进 PUBLISHED；旧 lease 必须返回 false。 */
    boolean markPublished(OutboxClaim claim, BrokerReceipt receipt, Instant now);

    /** 可重试或未知结果后安排下一次发送；旧 lease 必须返回 false。 */
    boolean markRetry(OutboxClaim claim, PublishOutcome outcome, String errorCode, Duration retryDelay);

    /** 永久失败后进入 DEAD；旧 lease 必须返回 false。 */
    boolean markDead(OutboxClaim claim, PublishOutcome outcome, String errorCode, Instant now);

    /** 可信运维确认后将 DEAD 事件按原 ID/hash 重新排队并推进 generation。 */
    boolean replayDead(OutboxReplayRequest request);

    /** 按原始事件 ID 读取完整事件。 */
    Optional<WalletChangedEvent> find(String sourceId, String eventId);
}
