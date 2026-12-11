package group.zn.zero.net.netty;

import java.time.Duration;
import java.util.Objects;

/**
 * 从 parent 接受连接起计算的绝对初始化期限；不可变、线程安全，构造不取得资源。
 * 不包含消息读取、业务响应或写出期限；零不表示关闭、默认或无限。
 *
 * @param timeout 整毫秒期限，1..300000 毫秒。
 * @param completion 初始化终点，不可为空。
 * @author zn
 */
public record NettyInitializationOptions(Duration timeout, Completion completion) {
    /** 显式装配的初始化终点；不负责选择或验证身份协议。 */
    public enum Completion {
        /** TCP 注册且可选 TLS 完成；WebSocket 完成 HTTP Upgrade。 */
        TRANSPORT_READY,
        /** 可信认证层通过 ConnectionInitialization 显式确认。 */
        APPLICATION_AUTHENTICATED
    }

    /** 资源取得之前验证期限，拒绝非整毫秒、越界和缺失终点。 */
    public NettyInitializationOptions {
        Objects.requireNonNull(timeout, "timeout");
        Objects.requireNonNull(completion, "completion");
        if (timeout.compareTo(Duration.ofMillis(1)) < 0
                || timeout.compareTo(Duration.ofMillis(300000)) > 0
                || timeout.getNano() % 1000000 != 0) {
            throw new IllegalArgumentException("initialization timeout must be whole milliseconds in 1..300000");
        }
    }

    /** @return 10 秒、传输就绪终点；旧构造入口不强制应用认证。 */
    public static NettyInitializationOptions defaults() {
        return new NettyInitializationOptions(Duration.ofSeconds(10), Completion.TRANSPORT_READY);
    }
}
