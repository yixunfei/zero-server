package group.zn.zero.data.json.http;

import group.zn.zero.data.json.BoundedDocumentMemoryStore;
import group.zn.zero.data.json.JsonDocumentApi;
import group.zn.zero.data.json.JsonDocumentRepository;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.netty.NettyHttpServer;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.net.URI;
import java.net.ServerSocket;
import java.net.InetAddress;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.file.Path;
import java.time.Duration;
import java.util.Map;
import java.util.concurrent.CopyOnWriteArrayList;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 真实 loopback Netty 与 Java HttpClient 的身份/传输验收。 @author zn */
class DocumentHttpNetworkTest {
    /** 外部身份配置目录。 */
    @TempDir Path directory;

    @Test void realHttpOverloadSurvivesTimeoutAndRecoversAfterOperationExits() throws Exception {
        var release = new java.util.concurrent.CountDownLatch(1);
        var entered = new java.util.concurrent.CountDownLatch(1);
        var first = new java.util.concurrent.atomic.AtomicBoolean(true);
        try (var runtime = ZeroRuntimeExecutors.remoteIo("http-overload-test"); var client = HttpClient.newHttpClient();
             var handler = new DocumentHttpHandler(text -> {
                 if (first.getAndSet(false)) {
                     entered.countDown();
                     try { assertTrue(release.await(5, java.util.concurrent.TimeUnit.SECONDS)); }
                     catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new IllegalStateException(failure); }
                 }
                 return "{\"ok\":true,\"result\":{}}";
             }, HttpTestSupport.auth(directory, "\"read\""), runtime.remoteIoExecutor(), runtime.scheduledExecutor("http"),
                     1, Duration.ofMillis(500), event -> { })) {
            var server = new NettyHttpServer(ServerOptions.http("127.0.0.1", 0).withIoThreads(1, 1),
                    handler, runtime.remoteIoExecutor());
            server.start();
            try {
                var request = HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + server.boundPort() + "/v1/documents/execute"))
                        .timeout(Duration.ofSeconds(4)).header("Authorization", "Bearer " + HttpTestSupport.TOKEN)
                        .header("Content-Type", "application/json").POST(HttpRequest.BodyPublishers.ofString(
                                HttpTestSupport.body("read", "data.players"))).build();
                var pending = client.sendAsync(request, HttpResponse.BodyHandlers.ofString());
                assertTrue(entered.await(3, java.util.concurrent.TimeUnit.SECONDS));
                assertEquals(503, pending.get(3, java.util.concurrent.TimeUnit.SECONDS).statusCode());
                assertEquals(429, client.send(request, HttpResponse.BodyHandlers.ofString()).statusCode());
                release.countDown();
                long deadline = System.nanoTime() + Duration.ofSeconds(3).toNanos();
                int status;
                do { status = client.send(request, HttpResponse.BodyHandlers.ofString()).statusCode(); }
                while (status == 429 && System.nanoTime() < deadline);
                assertEquals(200, status);
            } finally {
                release.countDown();
                handler.drain(Duration.ofSeconds(3));
                server.stop();
            }
        } finally { release.countDown(); }
    }

    @Test void realHttpRejectsCredentialsAndMetadataAndReleasesPort() throws Exception {
        var api = new JsonDocumentApi(Map.of("data.players", new JsonDocumentRepository("http-v1", "data.players",
                new BoundedDocumentMemoryStore(100, 1_048_576))));
        var observations = new CopyOnWriteArrayList<DocumentHttpObservation>();
        int port;
        try (var runtime = ZeroRuntimeExecutors.remoteIo("http-network-test"); var client = HttpClient.newHttpClient();
             var handler = new DocumentHttpHandler(api::execute, HttpTestSupport.auth(directory, "\"read\",\"create\""),
                     runtime.remoteIoExecutor(), runtime.scheduledExecutor("http"), 64, Duration.ofSeconds(3), observations::add)) {
            var server = new NettyHttpServer(ServerOptions.http("127.0.0.1", 0).withIoThreads(1, 1)
                    .withMaxFrameLength(65536).withHttpRequestTimeout(Duration.ofSeconds(10)), handler, runtime.remoteIoExecutor());
            server.start();
            port = server.boundPort();
            URI uri = URI.create("http://127.0.0.1:" + port + "/v1/documents/execute");
            try {
                String create = """
                        {"operation":"create","domain":"data.players","id":"p1","expectedVersion":"0","operationId":"op1","document":{"secret":"not-in-observation"}}
                        """;
                var request = HttpRequest.newBuilder(uri).header("Authorization", "Bearer " + HttpTestSupport.TOKEN)
                        .header("Content-Type", "application/json").POST(HttpRequest.BodyPublishers.ofString(create)).build();
                var response = client.send(request, HttpResponse.BodyHandlers.ofString());
                assertEquals(200, response.statusCode());
                assertEquals("no-store", response.headers().firstValue("cache-control").orElseThrow());
                assertTrue(response.headers().firstValue("x-trace-id").isPresent());
                var unauthenticated = HttpRequest.newBuilder(uri).POST(HttpRequest.BodyPublishers.ofString(create)).build();
                assertEquals(401, client.send(unauthenticated, HttpResponse.BodyHandlers.ofString()).statusCode());
                var malformed = HttpRequest.newBuilder(uri).header("Authorization", "Bearer " + HttpTestSupport.TOKEN)
                        .header("Content-Type", "application/json").POST(HttpRequest.BodyPublishers.ofString("{broken")).build();
                assertEquals(400, client.send(malformed, HttpResponse.BodyHandlers.ofString()).statusCode());
                var metadata = HttpRequest.newBuilder(uri).header("Authorization", "Bearer " + HttpTestSupport.TOKEN)
                        .header(group.zn.zero.security.SecurityMetadataHttpCodec.HEADER, "untrusted")
                        .POST(HttpRequest.BodyPublishers.ofString(create)).build();
                assertEquals(401, client.send(metadata, HttpResponse.BodyHandlers.ofString()).statusCode());
                assertTrue(handler.drain(Duration.ofSeconds(3)));
                assertFalse(observations.toString().contains(HttpTestSupport.TOKEN));
                assertFalse(observations.toString().contains("not-in-observation"));
                assertTrue(observations.stream().anyMatch(event -> event.subject().equals("test-service") && event.status() == 200));
            } finally { handler.close(); server.stop(); }
        }
        try (var socket = new ServerSocket(port, 1, InetAddress.getLoopbackAddress())) {
            assertEquals(port, socket.getLocalPort());
        }
    }
}
