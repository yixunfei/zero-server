package group.zn.zero.net.netty;

import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.InetSocketAddress;
import java.net.SocketTimeoutException;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

/** UDP 接收缓冲必须随配置预算调整，不能默认截断大于 2048 的合法帧。 @author zn */
class UdpReceiveBudgetTest {
    /** 4096 配置接收 3KB 合法帧，超预算报文丢弃计数后仍能服务。 */
    @Test void configuredFrameBudgetControlsReceiveAllocation() throws Exception {
        var codec = new ZeroBinaryFrameCodec();
        var frame = new ProtocolFrame(1, 1, 0, new byte[0], new byte[3000]);
        byte[] body = codec.encode(frame);
        var server = new NettyUdpServer(ServerOptions.udp("127.0.0.1", 0).withIoThreads(1, 1).withMaxFrameLength(4096),
                codec, (connection, request) -> CompletableFuture.completedFuture(List.of(request)),
                new ConnectionListener() { }, Runnable::run);
        try {
            server.start();
            try (var socket = new DatagramSocket(new InetSocketAddress("127.0.0.1", 0))) {
                socket.connect(new InetSocketAddress("127.0.0.1", server.boundPort())); socket.setSoTimeout(3000);
                socket.send(new DatagramPacket(body, body.length));
                var response = new DatagramPacket(new byte[4097], 4097); socket.receive(response);
                assertArrayEquals(body, java.util.Arrays.copyOf(response.getData(), response.getLength()));
                byte[] oversized = java.util.Arrays.copyOf(body, 65000);
                socket.send(new DatagramPacket(oversized, oversized.length)); socket.setSoTimeout(200);
                assertThrows(SocketTimeoutException.class, () -> socket.receive(response));
                assertEquals(1, server.oversizedDatagramCount());
            }
        } finally { server.stop(); }
    }
}
