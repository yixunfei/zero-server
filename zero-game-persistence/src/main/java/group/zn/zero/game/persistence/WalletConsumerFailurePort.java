package group.zn.zero.game.persistence;

/** 消费者永久失败隔离端口；成功写入后才允许提交 Kafka offset。 @author zn */
public interface WalletConsumerFailurePort {
    /** 原 record 上持久记录尝试次数；未到重试时间抛 WalletConsumerRetryException，存储失败直接传播。 */
    int beginAttempt(WalletConsumerFailure record);

    /** 持久记录暂时失败和下次时间；写入失败不得推进 Kafka 位点。 */
    void retry(WalletConsumerFailure failure, java.time.Duration delay);

    /** 应用已确认后记录状态；失败时可按 inbox 去重重试。 */
    void applied(WalletConsumerFailure record);

    /** 持久化或幂等确认一条失败记录。 */
    void record(WalletConsumerFailure failure);
}
