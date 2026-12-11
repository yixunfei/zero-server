package __PACKAGE__;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertEquals;
import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.kcp.KcpClient;
import group.zn.zero.net.lifecycle.ProductionNetworkConnectionAttributes;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.buffer.ZeroReader;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.Timeout;

/** 真实 KCP socket 收发与撤销；控制连接是测试替身，不证明外部身份/TLS。 @author zn */
@Timeout(30)
class LocalGameKcpTest {
    @Test void selectedBusinessProtocolUsesKcpAndIdentityPolicy() throws Exception {
        try (var workers = ZeroRuntimeExecutors.singleThreaded("kcp-business-test");
                var server = __SERVER_CLASS__.start(__SERVER_CLASS__.overrides(Map.of("zero.net.port", "0")))) {
            var control = new LocalKcpTestControl();
            var info = server.controlPlane(control).acquire().toCompletableFuture().get(3, TimeUnit.SECONDS);
            var received = new CompletableFuture<ProtocolFrame>();
            var client = new KcpClient(info, workers.logicExecutor(), (connection, frame) -> {
                received.complete(frame); return CompletableFuture.completedFuture(List.of());
            }, new ConnectionListener() { }, null);
            try {
                client.connect().toCompletableFuture().get(3, TimeUnit.SECONDS);
                var request = new __PACKAGE__.generated.dto.GameLoginProtocolDTO();
                request.accountId = "kcp-test"; request.token = "fixture"; request.traceId = "kcp-trace";
                client.sendFrame(new ProtocolFrame(__PACKAGE__.generated.protocol.ProtocolIds.GAME_LOGIN_PROTOCOL,
                        1, 0, null, __CLIENT_LOGIN_PAYLOAD__)).toCompletableFuture().get(3, TimeUnit.SECONDS);
                var response = received.get(3, TimeUnit.SECONDS);
                if ("local-demo".equals("__WIZARD_LOGIN__")) {
                    __CLIENT_LOGIN_RESPONSE__
                    assertEquals("kcp-test", login.accountId);
                } else {
                    assertEquals(group.zn.zero.protocol.ProtocolFeature.ERROR.mask(), response.flags());
                }
            } finally { client.close().toCompletableFuture().get(3, TimeUnit.SECONDS); }
        }
    }

    private static byte[] encodeLogin(final __PACKAGE__.generated.dto.GameLoginProtocolDTO request) {
        try (var writer = new group.zn.zero.protocol.buffer.ZeroWriter()) {
            __PACKAGE__.generated.dto.codec.GameLoginProtocolDTOCodec.INSTANCE.write(writer, request);
            return writer.toByteArray();
        }
    }

    @Test void exchangesFramesAndRejectsUntrustedControl() throws Exception {
        try (var workers = ZeroRuntimeExecutors.singleThreaded("kcp-test");
                var server = __SERVER_CLASS__.start(__SERVER_CLASS__.overrides(Map.of("zero.net.port", "0")),
                        (connection, frame) -> CompletableFuture.completedFuture(List.of(frame)))) {
            var control = new LocalKcpTestControl();
            control.attributes().remove(ProductionNetworkConnectionAttributes.SECURITY_CONTEXT);
            assertThrows(Exception.class, () -> server.controlPlane(control).acquire().toCompletableFuture().join());
            var trustedControl = new LocalKcpTestControl();
            var plane = server.controlPlane(trustedControl);
            var info = plane.acquire().toCompletableFuture().get(3, TimeUnit.SECONDS);
            var received = new CompletableFuture<ProtocolFrame>();
            var client = new KcpClient(info, workers.logicExecutor(), (connection, frame) -> {
                received.complete(frame);
                return CompletableFuture.completedFuture(List.of());
            }, new ConnectionListener() { }, null);
            try {
                client.connect().toCompletableFuture().get(3, TimeUnit.SECONDS);
                byte[] payload = new byte[] {1, 3, 5};
                client.sendFrame(new ProtocolFrame(42, 1, 0, null, payload)).toCompletableFuture().get(3, TimeUnit.SECONDS);
                assertArrayEquals(payload, received.get(3, TimeUnit.SECONDS).payload());
                plane.revoke(info.ticket().conv()).toCompletableFuture().get(3, TimeUnit.SECONDS);
            } finally {
                client.close().toCompletableFuture().get(3, TimeUnit.SECONDS);
            }
            assertEquals(KcpClient.State.CLOSED, client.state());
        }
    }
}
