const serviceWebHdfsLogArchiveJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonParser;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.net.URI;
import java.net.URLDecoder;
import java.net.URLEncoder;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.cert.CertificateFactory;
import java.time.Duration;
import java.util.LinkedHashMap;
import java.util.HexFormat;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.Flow;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import javax.net.ssl.SSLContext;
import javax.net.ssl.TrustManagerFactory;
import org.apache.kafka.clients.consumer.ConsumerRecord;

/** 归档以 Kafka 坐标命名，按完整响应和已有文件字节确认。 @author zn */
final class ServiceWebHdfsLogArchive implements AutoCloseable {
    private static final Set<String> MATERIAL_KEYS = Set.of("delegationTokenFile", "trustCertificate");
    private static final String API = "/webhdfs/v1";
    private static final int METADATA_BYTES = 4096;
    private final Spec spec;
    private final String delegation;
    private final Set<String> dataNodes;
    private final HttpClient http;

    record Spec(String materialKey, String nameNode, String directory, Set<String> dataNodes, int writeMillis) { }
    record Access(String delegation, SSLContext tls) {
        @Override public String toString() { return "WebHDFS access"; }
    }

    static Access access(final ServiceSettings settings, final Spec spec, final String module) {
        try {
            var material = new ServiceSettings.UniqueProperties();
            material.load(new java.io.StringReader(readText(settings.text(spec.materialKey()), METADATA_BYTES)));
            if (!material.stringPropertyNames().equals(MATERIAL_KEYS)) throw new IllegalArgumentException();
            var delegation = readText(material.getProperty("delegationTokenFile"), METADATA_BYTES).strip();
            if (!delegation.matches("[A-Za-z0-9_-]{32,2048}")) throw new IllegalArgumentException();
            var trust = KeyStore.getInstance(KeyStore.getDefaultType());
            trust.load(null);
            var certificates = CertificateFactory.getInstance("X.509").generateCertificates(
                    new ByteArrayInputStream(readFile(material.getProperty("trustCertificate"), 65536)));
            if (certificates.isEmpty()) throw new IllegalArgumentException();
            int index = 0;
            for (var certificate : certificates) trust.setCertificateEntry("webhdfs-" + index++, certificate);
            var managers = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
            managers.init(trust);
            var tls = SSLContext.getInstance("TLS");
            tls.init(null, managers.getTrustManagers(), null);
            return new Access(delegation, tls);
        } catch (IOException | java.security.GeneralSecurityException | RuntimeException failure) {
            throw new IllegalArgumentException("invalid Hadoop log deployment material for " + module);
        }
    }

    ServiceWebHdfsLogArchive(final Spec spec, final Access access) {
        this.spec = spec;
        this.delegation = access.delegation();
        this.dataNodes = spec.dataNodes().stream().map(node -> node.toLowerCase(Locale.ROOT))
                .collect(java.util.stream.Collectors.toUnmodifiableSet());
        this.http = HttpClient.newBuilder().sslContext(access.tls()).followRedirects(HttpClient.Redirect.NEVER)
                .connectTimeout(Duration.ofMillis(spec.writeMillis())).build();
    }

    void write(final ConsumerRecord<byte[], byte[]> record) throws IOException, InterruptedException {
        var wire = ServiceClickHouseLogWriter.wire(record.value());
        var bytes = (wire + "\n").getBytes(StandardCharsets.UTF_8);
        var path = spec.directory() + "/" + fileName(record);
        long deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(spec.writeMillis());
        if (confirmed(path, bytes, deadline)) return;
        var temporary = spec.directory() + "/.pending-" + UUID.randomUUID();
        boolean published = false;
        try {
            var written = transfer("PUT", temporary, "CREATE", "&overwrite=false&createparent=false&permission=600",
                    bytes, METADATA_BYTES, deadline);
            if (written.statusCode() != 201 || written.body().length != 0) throw unconfirmed();
            var rename = nameNode("PUT", temporary, "RENAME", "&destination=" + encode(path) + "&renameoptions=NONE",
                    METADATA_BYTES, deadline);
            published = rename.statusCode() == 200 && rename.body().length == 0;
            if (!confirmed(path, bytes, deadline)) throw unconfirmed();
        } catch (InterruptedException interrupted) {
            Thread.currentThread().interrupt();
            throw interrupted;
        } finally {
            if (!published && !Thread.currentThread().isInterrupted()) {
                try { nameNode("DELETE", temporary, "DELETE", "&recursive=false", METADATA_BYTES, deadline); }
                catch (IOException cleanup) {
                    System.getLogger(ServiceWebHdfsLogArchive.class.getName()).log(System.Logger.Level.DEBUG,
                            "WebHDFS temporary archive cleanup deferred");
                }
            }
        }
    }

    private static String fileName(final ConsumerRecord<byte[], byte[]> record) {
        var suffix = "-p" + record.partition() + "-o" + record.offset() + ".json";
        var topic = record.topic();
        if (topic.length() + suffix.length() <= 255) return topic + suffix;
        try {
            var hash = MessageDigest.getInstance("SHA-256").digest(topic.getBytes(StandardCharsets.UTF_8));
            return "_" + HexFormat.of().formatHex(hash) + suffix;
        } catch (NoSuchAlgorithmException failure) {
            throw new IllegalStateException("SHA-256 unavailable", failure);
        }
    }

    private boolean confirmed(final String path, final byte[] expected, final long deadline)
            throws IOException, InterruptedException {
        var status = nameNode("GET", path, "GETFILESTATUS", "", METADATA_BYTES, deadline);
        if (status.statusCode() == 404) return false;
        if (status.statusCode() != 200) throw unconfirmed();
        try {
            var file = JsonParser.parseString(new String(status.body(), StandardCharsets.UTF_8))
                    .getAsJsonObject().getAsJsonObject("FileStatus");
            if (!"FILE".equals(file.get("type").getAsString()) || file.get("length").getAsLong() != expected.length) {
                throw unconfirmed();
            }
        } catch (RuntimeException failure) {
            throw unconfirmed();
        }
        var open = transfer("GET", path, "OPEN", "&length=" + (expected.length + 1), null, expected.length, deadline);
        if (open.statusCode() != 200 || !java.util.Arrays.equals(open.body(), expected)) throw unconfirmed();
        return true;
    }

    private HttpResponse<byte[]> nameNode(final String method, final String path, final String operation,
            final String options, final int limit, final long deadline) throws IOException, InterruptedException {
        var uri = URI.create(spec.nameNode() + API + path + "?op=" + operation + "&delegation=" + delegation + options);
        return send(method, uri, null, limit, deadline);
    }

    private HttpResponse<byte[]> transfer(final String method, final String path, final String operation,
            final String options, final byte[] body, final int limit, final long deadline)
            throws IOException, InterruptedException {
        var initial = nameNode(method, path, operation, options, METADATA_BYTES, deadline);
        if (initial.statusCode() != 307) throw unconfirmed();
        URI target;
        try {
            target = URI.create(initial.headers().firstValue("Location").orElseThrow());
            var query = parameters(target.getRawQuery());
            if (!"https".equals(target.getScheme()) || target.getHost() == null || target.getPort() < 1
                    || !dataNodes.contains(target.getHost().toLowerCase(Locale.ROOT) + ":" + target.getPort())
                    || target.getRawUserInfo() != null || target.getRawFragment() != null
                    || !(API + path).equals(target.getRawPath()) || !operation.equals(query.get("op"))
                    || !delegation.equals(query.get("delegation"))) throw unconfirmed();
        } catch (RuntimeException invalid) {
            throw unconfirmed();
        }
        return send(method, target, body, limit, deadline);
    }

    private HttpResponse<byte[]> send(final String method, final URI uri, final byte[] bytes, final int limit,
            final long deadline) throws IOException, InterruptedException {
        long remaining = deadline - System.nanoTime();
        if (remaining <= 0) throw unconfirmed();
        var request = HttpRequest.newBuilder(uri).timeout(Duration.ofNanos(remaining));
        var publisher = HttpRequest.BodyPublishers.noBody();
        if (bytes != null) {
            request.header("Content-Type", "application/octet-stream");
            publisher = HttpRequest.BodyPublishers.ofByteArray(bytes);
        }
        var exchange = http.sendAsync(request.method(method, publisher).build(), ignored -> new BoundedBody(limit));
        try {
            return exchange.get(Math.max(0, deadline - System.nanoTime()), TimeUnit.NANOSECONDS);
        } catch (ExecutionException | TimeoutException failure) {
            throw unconfirmed();
        } finally {
            if (!exchange.isDone()) exchange.cancel(true);
        }
    }

    private static Map<String, String> parameters(final String input) {
        var result = new LinkedHashMap<String, String>();
        for (String pair : input.split("&", -1)) {
            int divider = pair.indexOf('=');
            if (divider < 1 || result.putIfAbsent(URLDecoder.decode(pair.substring(0, divider), StandardCharsets.UTF_8),
                    URLDecoder.decode(pair.substring(divider + 1), StandardCharsets.UTF_8)) != null) {
                throw new IllegalArgumentException();
            }
        }
        return result;
    }

    private static String readText(final String location, final int limit) throws IOException {
        return StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(readFile(location, limit))).toString();
    }

    private static byte[] readFile(final String location, final int limit) throws IOException {
        var path = Path.of(location);
        if (!path.isAbsolute()) throw new IllegalArgumentException();
        try (var input = Files.newInputStream(path)) {
            return ServiceSettings.readExternalInput(input, limit, "WebHDFS material exceeds limit");
        }
    }

    private static String encode(final String value) { return URLEncoder.encode(value, StandardCharsets.UTF_8); }
    private static IOException unconfirmed() { return new IOException("WebHDFS log archive unconfirmed"); }
    @Override public void close() { http.shutdownNow(); }

    private static final class BoundedBody implements HttpResponse.BodySubscriber<byte[]> {
        private final int limit;
        private final ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        private final CompletableFuture<byte[]> body = new CompletableFuture<>();
        private Flow.Subscription subscription;

        BoundedBody(final int limit) { this.limit = limit; }
        @Override public CompletableFuture<byte[]> getBody() { return body; }
        @Override public void onSubscribe(final Flow.Subscription value) { subscription = value; value.request(1); }
        @Override public void onNext(final List<ByteBuffer> buffers) {
            for (var buffer : buffers) {
                if (buffer.remaining() > limit - bytes.size()) {
                    subscription.cancel();
                    body.completeExceptionally(unconfirmed());
                    return;
                }
                var part = new byte[buffer.remaining()];
                buffer.get(part);
                bytes.writeBytes(part);
            }
            subscription.request(1);
        }
        @Override public void onError(final Throwable failure) { body.completeExceptionally(failure); }
        @Override public void onComplete() { body.complete(bytes.toByteArray()); }
    }
}
''';
