import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

String serviceClickHouseViewJava(List<ClickHouseViewModulePlan> views) {
  final specs = views.map((plan) {
    final view = plan.view;
    final target = [plan.spec.id, plan.spec.ownerRef, plan.materialKey,
      view.endpoint, '${view.database}.${view.name}', view.keyColumn, view.keyType]
        .map(jsonEncode).join(', ');
    return 'new Spec($target, List.of(${view.columns.map(jsonEncode).join(', ')}), '
        '${view.rowLimit}, ${view.timeoutMillis}, ${view.maxInFlight})';
  });
  return _source.replaceFirst('@SPECS@', specs.join(',\n        '));
}

const _source = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.StringReader;
import java.net.URI;
import java.net.URLEncoder;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Flow;
import java.util.concurrent.TimeUnit;

/** One explicitly selected projection, borrowed by the owning service. @author zn */
public final class ServiceClickHouseView {
    private static final int RESPONSE_BYTES = 131072;
    private static final List<Spec> SPECS = List.of(
        @SPECS@);

    private record Spec(String id, String owner, String material, String endpoint, String table, String key,
            String keyType, List<String> columns, int rows, int millis, int slots) { }
    private record Access(String username, String password) {
        @Override public String toString() { return "ClickHouse access"; }
    }
    record Prepared(Spec spec, Access access) { }

    private final Spec spec;
    private final Access access;
    private final HttpClient http;
    private final String sql;
    private final Set<CompletableFuture<?>> active = new LinkedHashSet<>();
    private boolean closed;

    private ServiceClickHouseView(final Prepared prepared) {
        spec = prepared.spec();
        access = prepared.access();
        var projection = spec.columns().stream().map(ServiceClickHouseView::quote).toList();
        var table = java.util.Arrays.stream(spec.table().split("\\.")).map(ServiceClickHouseView::quote).toList();
        sql = "SELECT " + String.join(", ", projection) + " FROM " + String.join(".", table)
                + " WHERE " + quote(spec.key()) + " = {key:" + spec.keyType() + "}"
                + " LIMIT " + (spec.rows() + 1) + " FORMAT JSONEachRow";
        http = HttpClient.newBuilder().connectTimeout(Duration.ofMillis(spec.millis()))
                .followRedirects(HttpClient.Redirect.NEVER).build();
    }

    private static String quote(final String identifier) { return "`" + identifier + "`"; }

    /** Applies the known projection to one equality key. No partial page is returned. */
    public synchronized CompletionStage<List<JsonObject>> query(final String key) {
        if (closed) throw new IllegalStateException("ClickHouse view is closed");
        String argument = checkedKey(key, spec.keyType());
        if (active.size() == spec.slots()) throw new IllegalStateException("ClickHouse view capacity exceeded");
        String endpoint = spec.endpoint() + "/?wait_end_of_query=1&readonly=2&max_result_bytes=" + RESPONSE_BYTES
                + "&max_result_rows=" + (spec.rows() + 1) + "&result_overflow_mode=throw&max_rows_to_read=65536"
                + "&max_bytes_to_read=16777216&read_overflow_mode=throw&max_threads=1&max_memory_usage=33554432"
                + "&max_execution_time=" + ((spec.millis() + 999) / 1000)
                + "&param_key=" + URLEncoder.encode(argument, StandardCharsets.UTF_8);
        var request = HttpRequest.newBuilder(URI.create(endpoint)).timeout(Duration.ofMillis(spec.millis()))
                .header("X-ClickHouse-User", access.username()).header("X-ClickHouse-Key", access.password())
                .POST(HttpRequest.BodyPublishers.ofString(sql)).build();
        var exchange = http.sendAsync(request, ignored -> new BoundedBody());
        active.add(exchange);
        exchange.whenComplete((response, error) -> finished(exchange));
        return exchange.copy().orTimeout(spec.millis(), TimeUnit.MILLISECONDS).handle((response, failure) -> {
            if (failure != null) {
                exchange.cancel(true);
                throw new IllegalStateException("ClickHouse view query failed or timed out");
            }
            return rows(response);
        }).minimalCompletionStage();
    }

    private synchronized void finished(final CompletableFuture<?> exchange) { active.remove(exchange); }

    static String checkedKey(final String key, final String type) {
        if (key == null || key.isEmpty() || key.length() > 256 ||
                !StandardCharsets.UTF_8.newEncoder().canEncode(key) ||
                key.getBytes(StandardCharsets.UTF_8).length > 256 || key.chars().anyMatch(ch -> ch < 32 || ch == 127)) {
            throw new IllegalArgumentException("invalid ClickHouse view key");
        }
        if ("UInt64".equals(type)) {
            if (!key.matches("0|[1-9][0-9]{0,19}")) throw new IllegalArgumentException("invalid UInt64 key");
            Long.parseUnsignedLong(key);
            return key;
        }
        return key.replace("\\", "\\\\");
    }

    private List<JsonObject> rows(final HttpResponse<byte[]> response) {
        if (response.statusCode() != 200 || response.headers().firstValue("X-ClickHouse-Exception-Code").isPresent()) {
            throw new IllegalStateException("ClickHouse view rejected query");
        }
        return readProjection(response.body(), spec.columns(), spec.rows());
    }

    static List<JsonObject> readProjection(final byte[] body, final List<String> projection, final int rowLimit) {
        try {
            var text = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(body)).toString();
            var rows = text.lines().limit(rowLimit + 1L).map(ServiceJson::parse).toList();
            if (rows.size() > rowLimit) throw new IllegalStateException("ClickHouse view row limit exceeded");
            var columns = Set.copyOf(projection);
            if (rows.stream().anyMatch(row -> !columns.equals(row.keySet()))) {
                throw new IllegalStateException("ClickHouse view returned unexpected fields");
            }
            return rows;
        } catch (CharacterCodingException | IllegalArgumentException invalid) {
            throw new IllegalStateException("ClickHouse view returned an invalid projection");
        }
    }

    private void close() {
        final List<CompletableFuture<?>> pending;
        synchronized (this) {
            if (closed) return;
            closed = true;
            pending = List.copyOf(active);
        }
        pending.forEach(exchange -> exchange.cancel(true));
        http.shutdownNow();
        try {
            if (!http.awaitTermination(Duration.ofMillis(spec.millis()))) {
                throw new IllegalStateException("ClickHouse view shutdown deadline exceeded");
            }
        } catch (InterruptedException aborted) {
            Thread.currentThread().interrupt();
            throw new IllegalStateException("ClickHouse view shutdown interrupted", aborted);
        }
    }

    static List<Prepared> prepare(final List<ServiceSpec> services, final ServiceSettings settings) {
        var selected = services.stream().map(ServiceSpec::id).collect(java.util.stream.Collectors.toUnmodifiableSet());
        return SPECS.stream().filter(spec -> selected.contains(spec.owner()))
                .map(spec -> new Prepared(spec, loadAccess(settings, spec))).toList();
    }

    private static Access loadAccess(final ServiceSettings settings, final Spec spec) {
        try {
            var path = Path.of(settings.text(spec.material()));
            if (!path.isAbsolute() || !Files.isRegularFile(path)) throw new IllegalArgumentException();
            var settingsFile = new ServiceSettings.UniqueProperties();
            try (var input = Files.newInputStream(path)) {
                var bytes = ServiceSettings.readExternalInput(input, 4096, "ClickHouse credentials exceed limit");
                settingsFile.load(new StringReader(StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString()));
            }
            if (!settingsFile.stringPropertyNames().equals(Set.of("username", "password"))) throw new IllegalArgumentException();
            String username = settingsFile.getProperty("username"), password = settingsFile.getProperty("password");
            if (!username.matches("[A-Za-z0-9_-]{1,64}") || !password.matches("[!-~]{16,256}")) throw new IllegalArgumentException();
            return new Access(username, password);
        } catch (IOException | RuntimeException invalid) {
            throw new IllegalArgumentException("invalid ClickHouse view material for " + spec.id());
        }
    }

    static final class Runtime implements AutoCloseable {
        private final Map<String, Map<String, ServiceClickHouseView>> byOwner = new LinkedHashMap<>();
        private final List<ServiceClickHouseView> opened = new ArrayList<>();

        Runtime(final List<Prepared> selected) {
            try {
                for (Prepared item : selected) {
                    var view = new ServiceClickHouseView(item);
                    opened.add(view);
                    byOwner.computeIfAbsent(item.spec().owner(), ignored -> new LinkedHashMap<>()).put(item.spec().id(), view);
                }
            } catch (RuntimeException | Error failure) {
                try { close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
                throw failure;
            }
        }

        Map<String, ServiceClickHouseView> forService(final String id) { return byOwner.getOrDefault(id, Map.of()); }

        @Override public void close() {
            RuntimeException failure = null;
            for (var view : opened.reversed()) {
                try { view.close(); }
                catch (RuntimeException error) {
                    if (failure == null) failure = error;
                    else failure.addSuppressed(error);
                }
            }
            opened.clear();
            byOwner.clear();
            if (failure != null) throw failure;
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
                    result.completeExceptionally(new IOException("ClickHouse view response exceeded byte limit"));
                    return;
                }
                var part = new byte[buffer.remaining()];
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
