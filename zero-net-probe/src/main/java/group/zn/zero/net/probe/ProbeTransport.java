package group.zn.zero.net.probe;

/** 诊断生成器已支持的传输。线程安全。 @author zn */
public enum ProbeTransport {
    /** 有长度前缀的可靠字节流。 */
    TCP,
    /** 二进制 WebSocket message。 */
    WEBSOCKET,
    /** 一次发送一个完整帧，不保证交付或顺序。 */
    UDP,
    /** 独立 TLS 控制面授权的加密 KCP。 */
    KCP
}
