package group.zn.zero.net.probe;

import group.zn.zero.protocol.ProtocolFrame;
import java.io.EOFException;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.SocketTimeoutException;
import java.nio.ByteBuffer;
import java.nio.channels.SelectionKey;
import java.nio.channels.Selector;
import java.nio.channels.SocketChannel;
import java.util.concurrent.TimeUnit;

/** 每次交换独占一个连接；NIO 总期限覆盖连接、写入、拆包读取，无线程池。 @author zn */
public final class TcpProbeClient {
    private TcpProbeClient() { }

    /** 在 3 秒内执行一次 loopback 交换并释放连接；可并发调用，不重试。
     * @param port 本机端口 @param request 合法请求 @return 已校验的不可变响应
     * @throws IOException 断开、帧错误或总期限耗尽 */
    public static ProbeProtocol.Message exchange(final int port, final ProtocolFrame request) throws IOException {
        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(3);
        byte[] body = ProbeProtocol.FRAME_CODEC.encode(request);
        if (body.length > ProbeProtocol.MAX_BODY) { throw new IOException("frame budget"); }
        try (SocketChannel channel = SocketChannel.open(); Selector selector = Selector.open()) {
            channel.configureBlocking(false);
            channel.register(selector, SelectionKey.OP_CONNECT);
            if (!channel.connect(new InetSocketAddress("127.0.0.1", port))) {
                while (!channel.finishConnect()) { ready(channel, selector, SelectionKey.OP_CONNECT, deadline); }
            }
            ByteBuffer output = ByteBuffer.allocate(body.length + 4).putInt(body.length).put(body).flip();
            transfer(channel, selector, output, true, deadline);
            ByteBuffer prefix = ByteBuffer.allocate(4);
            transfer(channel, selector, prefix, false, deadline);
            int length = prefix.flip().getInt();
            if (length <= 0 || length > ProbeProtocol.MAX_BODY) { throw new IOException("invalid frame length"); }
            ByteBuffer input = ByteBuffer.allocate(length);
            transfer(channel, selector, input, false, deadline);
            try { return ProbeProtocol.verify(request, ProbeProtocol.FRAME_CODEC.decode(input.array())); }
            catch (RuntimeException ex) { throw new IOException("invalid response frame", ex); }
        }
    }

    private static void transfer(final SocketChannel channel, final Selector selector, final ByteBuffer buffer,
            final boolean write, final long deadline) throws IOException {
        while (buffer.hasRemaining()) {
            checkDeadline(deadline);
            int count = write ? channel.write(buffer) : channel.read(buffer);
            if (count < 0) { throw new EOFException("truncated probe response"); }
            if (count == 0) { ready(channel, selector, write ? SelectionKey.OP_WRITE : SelectionKey.OP_READ, deadline); }
        }
    }

    private static void ready(final SocketChannel channel, final Selector selector, final int operation,
            final long deadline) throws IOException {
        channel.keyFor(selector).interestOps(operation);
        selector.select(Math.max(1, TimeUnit.NANOSECONDS.toMillis(checkDeadline(deadline))));
        selector.selectedKeys().clear();
        checkDeadline(deadline);
    }

    private static long checkDeadline(final long deadline) throws SocketTimeoutException {
        long remaining = deadline - System.nanoTime();
        if (remaining <= 0) { throw new SocketTimeoutException("probe deadline exceeded"); }
        return remaining;
    }
}
