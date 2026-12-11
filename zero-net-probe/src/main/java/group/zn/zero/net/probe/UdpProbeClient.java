package group.zn.zero.net.probe;

import group.zn.zero.protocol.ProtocolFrame;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.SocketTimeoutException;
import java.nio.ByteBuffer;
import java.nio.channels.DatagramChannel;
import java.nio.channels.SelectionKey;
import java.nio.channels.Selector;
import java.util.concurrent.TimeUnit;

/** 一次请求一个独立 UDP socket；只接受指定远端，3 秒总期限，无重发/重组/去重。 @author zn */
public final class UdpProbeClient {
    private UdpProbeClient() { }

    /** 单次发送并核对完整应答；线程安全，结束关闭所有自有资源。
     * @param port 本机服务端口 @param request 合法请求，编码后请求与预期应答都须 <=1200 字节
     * @return 不可变、已校验响应 @throws IOException 超预算、报文异常、IO 失败或期限耗尽；不推断服务端未执行 */
    public static ProbeProtocol.Message exchange(final int port, final ProtocolFrame request) throws IOException {
        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(3);
        byte[] encoded;
        try {
            encoded = UdpProbeCodec.INSTANCE.encode(request);
            UdpProbeCodec.INSTANCE.encode(ProbeProtocol.respond(request));
        } catch (RuntimeException failure) { throw new IOException("invalid UDP probe request or response budget", failure); }
        try (var channel = DatagramChannel.open(); var selector = Selector.open()) {
            channel.configureBlocking(false);
            channel.bind(new InetSocketAddress("127.0.0.1", 0));
            channel.connect(new InetSocketAddress("127.0.0.1", port));
            channel.register(selector, SelectionKey.OP_WRITE);
            ByteBuffer output = ByteBuffer.wrap(encoded);
            while (true) {
                checkDeadline(deadline);
                if (channel.write(output) != 0) { break; }
                ready(channel, selector, SelectionKey.OP_WRITE, deadline);
            }
            if (output.hasRemaining()) { throw new IOException("incomplete datagram write"); }
            // 上限 + 1 保留超长标记，防止把合法前缀加垃圾尾部截断为合法响应。
            ByteBuffer input = ByteBuffer.allocate(UdpProbeCodec.MAX_DATAGRAM + 1);
            while (true) {
                checkDeadline(deadline);
                if (channel.receive(input) != null) { break; }
                ready(channel, selector, SelectionKey.OP_READ, deadline);
            }
            input.flip();
            byte[] bytes = new byte[input.remaining()]; input.get(bytes);
            try { return ProbeProtocol.verify(request, UdpProbeCodec.INSTANCE.decode(bytes)); }
            catch (RuntimeException failure) { throw new IOException("invalid UDP probe response", failure); }
        }
    }

    private static void ready(final DatagramChannel channel, final Selector selector, final int operation,
            final long deadline) throws IOException {
        channel.keyFor(selector).interestOps(operation);
        selector.select(Math.max(1, TimeUnit.NANOSECONDS.toMillis(checkDeadline(deadline))));
        selector.selectedKeys().clear();
        checkDeadline(deadline);
    }

    private static long checkDeadline(final long deadline) throws SocketTimeoutException {
        long remaining = deadline - System.nanoTime();
        if (remaining <= 0) { throw new SocketTimeoutException("UDP probe deadline exceeded; delivery unknown"); }
        return remaining;
    }
}
