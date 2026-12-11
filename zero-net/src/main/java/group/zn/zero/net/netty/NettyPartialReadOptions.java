package group.zn.zero.net.netty;

import java.time.Duration;
import java.util.Objects;

/**
 * 不完整应用帧/消息的绝对读取期限；不可变、线程安全，构造不取得资源。
 * TCP 从解密后的首个应用字节起算；不涵盖未产生明文的部分 TLS record。
 * WS 涵盖部分 wire frame 和整个分片消息，后续字节及控制帧均不续期。
 * 完整帧后的业务执行、写出与无字节空闲不属于本期限。
 * @param timeout 整毫秒 1..300000；无关闭、无限或默认哨兵。
 * @author zn
 */
public record NettyPartialReadOptions(Duration timeout) {
    /** @throws NullPointerException 期限为空。 @throws IllegalArgumentException 期限非法。 */
    public NettyPartialReadOptions {
        Objects.requireNonNull(timeout, "timeout");
        if (timeout.compareTo(Duration.ofMillis(1)) < 0 || timeout.compareTo(Duration.ofMillis(300000)) > 0
                || timeout.getNano() % 1000000 != 0) {
            throw new IllegalArgumentException("partial read timeout must be whole milliseconds in 1..300000");
        }
    }

    /** @return 有界 10 秒默认值；不取得 timer 或其他资源，线程安全。 */
    public static NettyPartialReadOptions defaults() { return new NettyPartialReadOptions(Duration.ofSeconds(10)); }
}
