package group.zn.zero.game.persistence;

import java.util.concurrent.CompletionStage;

/** 外部消息 provider 发布端口；领域不依赖 Kafka 或其他具体驱动。 @author zn */
public interface OutboxPublisher extends AutoCloseable {
    /** 发布一条不可变事件并等待 provider receipt。 */
    CompletionStage<BrokerReceipt> publish(WalletChangedEvent event);

    /** 关闭 provider；未完成发布不得伪造为成功。 */
    @Override
    void close();
}
