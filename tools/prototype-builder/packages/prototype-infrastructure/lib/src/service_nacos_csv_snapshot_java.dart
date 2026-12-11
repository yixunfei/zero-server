import 'dart:convert';

import 'package:prototype_application/prototype_application.dart' show ConfigCsvSchema;

String serviceNacosCsvSnapshotSourceJava(ConfigCsvSchema schema) =>
    _source.replaceFirst('@FILES@', schema.tables.map((table) => jsonEncode(table.file)).join(', '));

const _source = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.hotupdate.config.ConfigCsvReadPolicy;
import group.zn.zero.prototype.config.GameConfig;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.Flow;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

/** A bounded Nacos read supplying the existing typed CSV loader. @author zn */
final class ServiceNacosCsvSnapshotSource {
    record Selection(String endpoint, String namespace, String group, String dataId, int timeoutMillis) { }
    private static final List<String> FILES = List.of(@FILES@);
    private static final int RESPONSE_BYTES = ServiceJson.TEXT_BYTES;

    private final URI uri;
    private final Path tokenFile;
    private final Duration timeout;
    private final ConfigCsvReadPolicy policy;

    ServiceNacosCsvSnapshotSource(final Selection selection, final String material, final ConfigCsvReadPolicy policy) {
        uri = URI.create(selection.endpoint() + "/nacos/v3/client/cs/config?namespaceId=" + selection.namespace()
                + "&groupName=" + selection.group() + "&dataId=" + selection.dataId());
        tokenFile = Path.of(material);
        timeout = Duration.ofMillis(selection.timeoutMillis());
        this.policy = policy;
    }

    GameConfig loadAtStartup() { return load(true); }

    GameConfig loadForRefresh() { return load(false); }

    private GameConfig load(final boolean startup) {
        var files = snapshot(response());
        try {
            var directory = Files.createTempDirectory("zero-nacos-csv-");
            var staged = new ArrayList<Path>();
            try {
                for (String name : FILES) {
                    Path target = directory.resolve(name).normalize();
                    if (!directory.equals(target.getParent())) throw new IllegalArgumentException("invalid CSV file name");
                    byte[] content = ServiceJson.string(files, name).getBytes(StandardCharsets.UTF_8);
                    if (content.length > policy.maxContentBytes()) throw new IllegalArgumentException("CSV input limit exceeded");
                    staged.add(target);
                    Files.write(target, content, java.nio.file.StandardOpenOption.CREATE_NEW);
                }
                return startup ? GameConfig.load(directory, policy) : GameConfig.loadOnManagedIo(directory, policy);
            } finally {
                for (Path target : staged) Files.deleteIfExists(target);
                Files.delete(directory);
            }
        } catch (IOException failure) {
            throw new IllegalArgumentException("Nacos CSV snapshot staging failed");
        }
    }

    static JsonObject snapshot(final String body) {
        var envelope = ServiceJson.parse(body);
        var code = envelope.get("code");
        var data = envelope.get("data");
        if (code == null || !code.isJsonPrimitive() || !code.getAsJsonPrimitive().isNumber()
                || !"0".equals(code.getAsString()) || data == null || !data.isJsonObject()) {
            throw new IllegalArgumentException("Nacos rejected the configuration read");
        }
        var content = ServiceJson.string(data.getAsJsonObject(), "content");
        var snapshot = ServiceJson.parse(content);
        ServiceJson.keys(snapshot, Set.of("schemaHash", "tables"));
        if (!GameConfig.schemaHash().equals(ServiceJson.string(snapshot, "schemaHash")) ||
                !snapshot.get("tables").isJsonObject()) throw new IllegalArgumentException("invalid Nacos CSV schema");
        var files = snapshot.getAsJsonObject("tables");
        ServiceJson.keys(files, Set.copyOf(FILES));
        return files;
    }

    private String response() {
        var client = HttpClient.newBuilder().connectTimeout(timeout).followRedirects(HttpClient.Redirect.NEVER).build();
        CompletableFuture<HttpResponse<byte[]>> exchange = null;
        try {
            var request = HttpRequest.newBuilder(uri).timeout(timeout)
                    .header("accessToken", token()).GET().build();
            exchange = client.sendAsync(request, ignored -> new BoundedBody());
            var result = exchange.get(timeout.toMillis(), TimeUnit.MILLISECONDS);
            if (result.statusCode() != 200) throw new IllegalArgumentException("Nacos configuration unavailable");
            return StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(result.body())).toString();
        } catch (InterruptedException failure) {
            Thread.currentThread().interrupt();
            throw new IllegalArgumentException("Nacos configuration read interrupted");
        } catch (IOException | ExecutionException | TimeoutException failure) {
            throw new IllegalArgumentException("Nacos configuration read failed");
        } finally {
            if (exchange != null) exchange.cancel(true);
            client.shutdownNow();
        }
    }

    private String token() throws IOException {
        if (!tokenFile.isAbsolute() || !Files.isRegularFile(tokenFile)) {
            throw new IllegalArgumentException("Nacos token requires an external file");
        }
        try (var input = Files.newInputStream(tokenFile)) {
            var bytes = ServiceSettings.readExternalInput(input, 4096, "Nacos token exceeds limit");
            String value = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString().strip();
            if (!value.matches("[A-Za-z0-9._~-]{16,4096}")) throw new IllegalArgumentException("invalid Nacos token");
            return value;
        }
    }

    private static final class BoundedBody implements HttpResponse.BodySubscriber<byte[]> {
        private final ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        private final CompletableFuture<byte[]> result = new CompletableFuture<>();
        private Flow.Subscription subscription;
        @Override public CompletableFuture<byte[]> getBody() { return result; }
        @Override public void onSubscribe(final Flow.Subscription value) { subscription = value; value.request(1); }
        @Override public void onNext(final List<ByteBuffer> buffers) {
            for (var buffer : buffers) {
                if (buffer.remaining() > RESPONSE_BYTES - bytes.size()) {
                    subscription.cancel();
                    result.completeExceptionally(new IOException("Nacos response exceeds limit"));
                    return;
                }
                byte[] part = new byte[buffer.remaining()];
                buffer.get(part);
                bytes.writeBytes(part);
            }
            subscription.request(1);
        }
        @Override public void onError(final Throwable failure) { result.completeExceptionally(failure); }
        @Override public void onComplete() { result.complete(bytes.toByteArray()); }
    }
}
''';
