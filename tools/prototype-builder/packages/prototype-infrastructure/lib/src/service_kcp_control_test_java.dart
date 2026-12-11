const serviceKcpControlTestJava = r'''package group.zn.zero.prototype;

import group.zn.zero.net.ConnectionListener;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.kcp.KcpClient;
import group.zn.zero.net.netty.NettyConnectionAdmission;
import group.zn.zero.net.netty.NettyIoResources;
import group.zn.zero.net.netty.NettyTlsIdentity;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.time.Duration;
import java.util.Base64;
import java.util.HexFormat;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import javax.net.ssl.SSLContext;
import javax.net.ssl.TrustManagerFactory;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 经过真实 TLS 和 KCP 验证服务入口的身份与数据边界。 @author zn */
class ServiceKcpControlTest {
    @TempDir Path temporary;

    @Test void authenticatedTicketCarriesSubjectToProtectedDatagrams() throws Exception {
        var random = new byte[32];
        new SecureRandom().nextBytes(random);
        String token = Base64.getUrlEncoder().withoutPadding().encodeToString(random);
        String hash = HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(
                token.getBytes(java.nio.charset.StandardCharsets.US_ASCII)));
        var file = temporary.resolve("subjects");
        Files.writeString(file, "fixture\t" + hash + "\n");
        var identity = ServiceTestTls.identity(temporary);
        var tls = NettyTlsIdentity.loadPkcs12(identity.store(), identity.password());
        var credentials = ServiceCredentials.load(file.toString(), 1);
        var trust = trust(identity);
        var timeout = Duration.ofSeconds(5);
        var options = ServerOptions.tcp("127.0.0.1", 0).withIoThreads(1, 1);
        try (var execution = ZeroRuntimeExecutors.remoteIo("kcp-test"); var io = NettyIoResources.open(options)) {
            var endpoint = new ServiceKcpEndpoint(options, 0, tls, credentials, (connection, frame) -> {
                var request = ServiceProtocol.decode(frame);
                var body = ServiceJson.parse(request.json());
                assertEquals("fixture", ServiceKcpEndpoint.subject(connection));
                assertEquals(java.util.Set.of("request"), body.keySet());
                return CompletableFuture.completedStage(List.of(ServiceProtocol.encode(request.id(), "{}")));
            }, new ConnectionListener() { }, execution.remoteIoExecutor(), io,
                    new NettyConnectionAdmission(4, 1), 4, timeout, 5000);
            endpoint.start();
            try {
                assertThrows(java.io.IOException.class, () -> ServiceKcpControl.open("127.0.0.1",
                        endpoint.controlPort(), trust, "Z".repeat(43), timeout).close());
                try (var control = ServiceKcpControl.open("127.0.0.1", endpoint.controlPort(), trust, token, timeout)) {
                    assertEquals(2, control.connectInfo().options().transport().protectionId());
                    var reply = new CompletableFuture<ProtocolFrame>();
                    var client = new KcpClient(control.connectInfo(), execution.remoteIoExecutor(), (connection, frame) -> {
                        reply.complete(frame);
                        return CompletableFuture.completedStage(List.of());
                    }, new ConnectionListener() { }, io);
                    try {
                        client.connect().toCompletableFuture().get(5, TimeUnit.SECONDS);
                        var frame = ServiceKcpControl.request(27, ServiceJson.parse("{}"));
                        client.sendFrame(frame).toCompletableFuture().get(5, TimeUnit.SECONDS);
                        assertEquals(27, ServiceProtocol.decode(reply.get(5, TimeUnit.SECONDS)).id());
                    } finally {
                        client.close().toCompletableFuture().get(5, TimeUnit.SECONDS);
                    }
                }
            } finally {
                endpoint.stop();
            }
            assertTrue(endpoint.controlPort() <= 0);
        }
    }

    private static SSLContext trust(final ServiceTestTls.Fixture identity) throws Exception {
        var store = KeyStore.getInstance(KeyStore.getDefaultType());
        store.load(null, null);
        store.setCertificateEntry("fixture", identity.certificate());
        var factory = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
        factory.init(store);
        var context = SSLContext.getInstance("TLS");
        context.init(null, factory.getTrustManagers(), null);
        return context;
    }
}
''';
