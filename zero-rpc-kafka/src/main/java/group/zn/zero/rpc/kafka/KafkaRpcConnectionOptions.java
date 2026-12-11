package group.zn.zero.rpc.kafka;

/**
 * Kafka连接和发布预算；不改变逻辑重试、身份或16KiB消息边界，无资源取得。
 * @param connectTimeoutMillis 每次建立连接上限，包含TLS/SASL，1..300000毫秒。
 * @param brokerRequestTimeoutMillis 单次broker请求等待，1..300000毫秒。
 * @param startupTimeoutMillis 两阶段topic启动检查的共同期限，1..300000毫秒。
 * @param publishWaitMillis 发布提交等待元数据/缓冲的上限，1..300000毫秒。
 * @param deliveryTimeoutMillis 发布进入producer后的完成期限，1..300000毫秒。
 * @param bufferBytes producer总缓冲，16384..67108864字节，不代表JVM总内存。
 * @param pollMillis consumer每次poll观察上限，1..1000毫秒。
 * @param maxPollRecords 每次poll最多交付记录，1..1024条，处理仍受有界网关约束。
 * @author zn
 */
public record KafkaRpcConnectionOptions(int connectTimeoutMillis, int brokerRequestTimeoutMillis,
        int startupTimeoutMillis, int publishWaitMillis, int deliveryTimeoutMillis,
        int bufferBytes, int pollMillis, int maxPollRecords) {
    /** 取得客户端之前拒绝非法预算，不用0同时表示默认、关闭或无限。 */
    public KafkaRpcConnectionOptions {
        range(connectTimeoutMillis, 1, 300_000);
        range(brokerRequestTimeoutMillis, 1, 300_000);
        range(startupTimeoutMillis, 1, 300_000);
        range(publishWaitMillis, 1, 300_000);
        range(deliveryTimeoutMillis, 1, 300_000);
        range(bufferBytes, 16_384, 67_108_864);
        range(pollMillis, 1, 1000);
        range(maxPollRecords, 1, 1024);
        if (startupTimeoutMillis < brokerRequestTimeoutMillis || deliveryTimeoutMillis < brokerRequestTimeoutMillis) {
            throw new IllegalArgumentException("startup and delivery budgets must cover broker request budget");
        }
    }

    /** @return 明确的有界默认快照，线程安全，不创建客户端或线程。 */
    public static KafkaRpcConnectionOptions defaults() {
        return new KafkaRpcConnectionOptions(1000, 1000, 10_000, 500, 2000, 1_048_576, 100, 16);
    }

    private static void range(final int value, final int minimum, final int maximum) {
        if (value < minimum || value > maximum) throw new IllegalArgumentException("invalid Kafka RPC connection budget");
    }
}
