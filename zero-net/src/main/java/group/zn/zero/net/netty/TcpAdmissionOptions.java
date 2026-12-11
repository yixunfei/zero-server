package group.zn.zero.net.netty;

import java.time.Duration;
import java.util.Objects;

/** TLS 握手前的 socket 准入；不替代认证/业务限流。不可变、线程安全。
 * @param maxConnections 已准入且未关闭的 socket 上限；每 listener 另有一个有界拒绝暂存槽
 * @param tlsHandshakeTimeout TLS 握手期限 @author zn */
public record TcpAdmissionOptions(int maxConnections, Duration tlsHandshakeTimeout) {
    /** 校验有界配置，不创建资源。 */
    public TcpAdmissionOptions {
        Objects.requireNonNull(tlsHandshakeTimeout);
        if (maxConnections < 1 || tlsHandshakeTimeout.toMillis() < 1
                || tlsHandshakeTimeout.compareTo(Duration.ofMinutes(1)) > 0) {
            throw new IllegalArgumentException("invalid TCP admission options");
        }
    }
    /** @return 默认 256 个准入连接及 Netty 默认 TLS 期限；无副作用。 */
    public static TcpAdmissionOptions defaults() { return new TcpAdmissionOptions(256, Duration.ofSeconds(10)); }
}
