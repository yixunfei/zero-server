package group.zn.zero.net.probe;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ProtocolFrameCodec;
import java.util.List;

/** UDP 单报文双向预算；复用既有帧，纯计算且线程安全。 @author zn */
public final class UdpProbeCodec implements ProtocolFrameCodec {
    /** UDP payload 中完整帧上限，不含 IP/UDP 头。 */
    public static final int MAX_DATAGRAM = 1200;
    /** 无状态共享实例。 */
    public static final UdpProbeCodec INSTANCE = new UdpProbeCodec();

    private UdpProbeCodec() { }

    /** 编码一个完整报文，不加 TCP 长度前缀。@param frame 不可变帧
     * @return 独立有序字节数组，非空，不修改输入，线程安全 @throws ZeroException 编码后超预算 */
    @Override public byte[] encode(final ProtocolFrame frame) {
        if (encodedLength(frame) > MAX_DATAGRAM) { throw tooLarge(); }
        return ProbeProtocol.FRAME_CODEC.encode(frame);
    }

    /** 校验数据报完整性后解码；线程安全。@param bytes 完整报文，非空
     * @return 不可变帧 @throws ZeroException 空/超长/格式错误，不接受截断或尾随数据 */
    @Override public ProtocolFrame decode(final byte[] bytes) {
        if (bytes.length == 0 || bytes.length > MAX_DATAGRAM) { throw tooLarge(); }
        return ProbeProtocol.FRAME_CODEC.decode(bytes);
    }

    /** @param frame 帧 @return 编码后完整字节数；线程安全，无变更 @throws ZeroException 帧不合法 */
    @Override public int encodedLength(final ProtocolFrame frame) {
        return ProbeProtocol.FRAME_CODEC.encodedLength(frame);
    }

    /** 处理诊断请求并限制响应；不产生 IO。@param request 已解码帧
     * @return 不可变有序列表，超响应预算时为空，否则一个响应；线程安全 */
    public static List<ProtocolFrame> responses(final ProtocolFrame request) {
        ProtocolFrame response = ProbeProtocol.respond(request);
        return INSTANCE.encodedLength(response) > MAX_DATAGRAM ? List.of() : List.of(response);
    }

    private static ZeroException tooLarge() {
        return ZeroException.of(ProbeErrorCode.INVALID_PAYLOAD, "UDP probe requires 1..1200 frame bytes", null);
    }
}
