import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

String serviceLogQueryRuntimeJava(List<ServiceLogQueryPlan> routes) => _runtime.replaceFirst(
    '@SPECS@', routes.map((route) {
      final target = route.collector.output!;
      final values = [route.id, route.service, route.materialKey, target.endpoint,
        '${target.database}.${target.table}', route.collector.input.topic]
          .map(jsonEncode).join(', ');
      final binding = route.binding;
      return 'new Spec($values, Set.of(${binding.subjects.map(jsonEncode).join(', ')}), '
          '${binding.maxPageSize}, ${binding.deadlineMillis}, ${binding.maxInFlight})';
    }).join(',\n        '));

const _runtime = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Semaphore;
import java.util.concurrent.TimeUnit;

/** 在职责网络入口内管理只读日志查询的授权、并发和生命周期。 @author zn */
final class ServiceLogQueryRuntime implements AutoCloseable {
    static final String OPERATION = "readCollectedLogsV1";
    private static final Set<String> REQUEST = Set.of("operation", "relation", "partition", "offset", "limit");
    private static final List<Spec> SPECS = List.of(
        @SPECS@);
    private final Map<String, Route> routes = new LinkedHashMap<>();

    record Spec(String id, String owner, String materialKey, String address, String table, String topic,
                Set<String> subjects, int maxPageSize, int deadlineMillis, int maxInFlight) { }
    record Prepared(Spec spec, ServiceClickHouseLogWriter.Access access) { }
    private record Route(Spec spec, ServiceClickHouseLogReader reader, Semaphore permits) { }

    static List<Prepared> prepare(final List<ServiceSpec> services, final ServiceSettings settings) {
        var selected = services.stream().map(ServiceSpec::id).collect(java.util.stream.Collectors.toUnmodifiableSet());
        var result = new ArrayList<Prepared>();
        for (var spec : SPECS) {
            if (!selected.contains(spec.owner())) continue;
            result.add(new Prepared(spec, ServiceClickHouseLogWriter.access(settings, spec.materialKey(), spec.id())));
        }
        return List.copyOf(result);
    }

    void start(final List<Prepared> selected) {
        for (var item : selected) {
            var spec = item.spec();
            var reader = new ServiceClickHouseLogReader(spec, item.access());
            routes.put(spec.id(), new Route(spec, reader, new Semaphore(spec.maxInFlight())));
        }
    }

    CompletionStage<JsonObject> read(final String owner, final String subject, final JsonObject request,
            final ServiceCallContext context) {
        final Route route;
        final int partition;
        final long offset;
        final int limit;
        try {
            ServiceJson.keys(request, REQUEST);
            route = routes.get(ServiceJson.string(request, "relation"));
            if (route == null || !owner.equals(route.spec().owner()) || !route.spec().subjects().contains(subject)) {
                return error("LOG_QUERY_FORBIDDEN");
            }
            partition = (int) ServiceJson.longValue(request, "partition", 0, Integer.MAX_VALUE);
            offset = ServiceJson.longValue(request, "offset", 0, Long.MAX_VALUE);
            limit = (int) ServiceJson.longValue(request, "limit", 1, route.spec().maxPageSize());
        } catch (IllegalArgumentException failure) {
            return error("LOG_QUERY_INVALID_REQUEST");
        }
        long budget = Math.min(context.remainingNanos(), TimeUnit.MILLISECONDS.toNanos(route.spec().deadlineMillis()));
        if (budget <= 0) return error("LOG_QUERY_DEADLINE");
        if (!route.permits().tryAcquire()) return error("LOG_QUERY_BUSY");
        try {
            return route.reader().read(partition, offset, limit, budget)
                    .whenComplete((result, failure) -> route.permits().release());
        } catch (RuntimeException failure) {
            route.permits().release();
            return error("LOG_QUERY_UNAVAILABLE");
        }
    }

    private static CompletionStage<JsonObject> error(final String code) {
        return CompletableFuture.completedFuture(ServiceJson.error(code));
    }

    @Override public void close() {
        for (var route : new ArrayList<>(routes.values()).reversed()) route.reader().close();
    }
}
''';

const serviceClickHouseLogReaderJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.net.URI;
import java.net.URLEncoder;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.List;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.Flow;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

/** 固定参数化查询，只读账户与写入账户分别配置。 @author zn */
final class ServiceClickHouseLogReader implements AutoCloseable {
    private static final int RESPONSE_BYTES = 131072;
    private static final int WIRE_BYTES = 98304;
    private static final Set<String> ROW = Set.of("offset", "payload", "variants");
    private final ServiceLogQueryRuntime.Spec spec;
    private final ServiceClickHouseLogWriter.Access access;
    private final HttpClient http;
    private final String sql;

    ServiceClickHouseLogReader(final ServiceLogQueryRuntime.Spec spec, final ServiceClickHouseLogWriter.Access access) {
        this.spec = spec;
        this.access = access;
        this.http = HttpClient.newBuilder().followRedirects(HttpClient.Redirect.NEVER)
                .connectTimeout(Duration.ofMillis(spec.deadlineMillis())).build();
        this.sql = "SELECT offset, min(record) AS payload, uniqExact(record) AS variants FROM " + spec.table()
                + " WHERE topic={topic:String} AND partition={part:UInt32} AND offset>={cursor:UInt64}"
                + " GROUP BY offset ORDER BY offset LIMIT {count:UInt16} FORMAT JSONEachRow";
    }

    CompletableFuture<JsonObject> read(final int partition, final long offset, final int limit, final long nanos) {
        long deadline = System.nanoTime() + nanos;
        String endpoint = spec.address() + "/?wait_end_of_query=1&readonly=2"
                + "&max_result_bytes=131072&result_overflow_mode=throw&max_rows_to_read=65536"
                + "&max_bytes_to_read=16777216&read_overflow_mode=throw&max_threads=1"
                + "&max_memory_usage=33554432&max_result_rows=" + (limit + 1)
                + "&max_execution_time=" + Math.max(1, (nanos + 999_999_999L) / 1_000_000_000L)
                + "&param_topic=" + encode(spec.topic()) + "&param_part=" + partition
                + "&param_cursor=" + offset + "&param_count=" + (limit + 1);
        var request = HttpRequest.newBuilder(URI.create(endpoint)).timeout(Duration.ofNanos(nanos))
                .header("X-ClickHouse-User", access.username()).header("X-ClickHouse-Key", access.password())
                .POST(HttpRequest.BodyPublishers.ofString(sql)).build();
        var exchange = http.sendAsync(request, ignored -> new BoundedBody());
        return exchange.thenApply(value -> value)
                .orTimeout(Math.max(0, deadline - System.nanoTime()), TimeUnit.NANOSECONDS)
                .handle((response, failure) -> {
                    if (failure != null) {
                        exchange.cancel(true);
                        return ServiceJson.error(errorCode(failure));
                    }
                    if (response.statusCode() != 200 || response.headers().firstValue("X-ClickHouse-Exception-Code").isPresent()) {
                        String code = response.headers().firstValue("X-ClickHouse-Exception-Code").orElse("");
                        return ServiceJson.error(Set.of("158", "396", "241").contains(code)
                                ? "LOG_QUERY_LIMIT_EXCEEDED" : "LOG_QUERY_UNAVAILABLE");
                    }
                    return decode(response.body(), offset, limit);
                });
    }

    private static JsonObject decode(final byte[] bytes, final long offset, final int limit) {
        var rows = new JsonArray();
        Long next = null;
        long previous = -1;
        try {
            var text = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();
            var lines = text.lines().iterator();
            while (lines.hasNext()) {
                var row = ServiceJson.parse(lines.next());
                ServiceJson.keys(row, ROW);
                long position = ServiceJson.longValue(row, "offset", offset, Long.MAX_VALUE);
                if (position <= previous || next != null) return ServiceJson.error("LOG_QUERY_INVALID_STORAGE_RESPONSE");
                previous = position;
                if (rows.size() == limit) {
                    next = position;
                    continue;
                }
                if (ServiceJson.longValue(row, "variants", 1, Long.MAX_VALUE) != 1) {
                    return ServiceJson.error("LOG_QUERY_COORDINATE_CONFLICT");
                }
                var payload = ServiceJson.parse(ServiceJson.string(row, "payload"));
                if (!"1".equals(ServiceJson.string(payload, "schemaVersion"))) {
                    return ServiceJson.error("LOG_QUERY_INVALID_STORAGE_RESPONSE");
                }
                var entry = new JsonObject();
                entry.addProperty("offset", Long.toString(position));
                entry.add("record", payload);
                rows.add(entry);
            }
        } catch (IllegalArgumentException | java.nio.charset.CharacterCodingException failure) {
            return ServiceJson.error("LOG_QUERY_INVALID_STORAGE_RESPONSE");
        }
        var page = new JsonObject();
        page.add("records", rows);
        page.addProperty("nextOffset", next == null ? null : next.toString());
        var response = ServiceJson.success(page);
        return ServiceJson.encodedBytes(response) <= WIRE_BYTES ? response : ServiceJson.error("LOG_QUERY_LIMIT_EXCEEDED");
    }

    private static String errorCode(final Throwable failure) {
        var cause = failure instanceof CompletionException ? failure.getCause() : failure;
        if (cause instanceof TimeoutException || cause instanceof java.net.http.HttpTimeoutException) return "LOG_QUERY_DEADLINE";
        if (cause instanceof Oversized) return "LOG_QUERY_LIMIT_EXCEEDED";
        return "LOG_QUERY_UNAVAILABLE";
    }

    private static String encode(final String value) { return URLEncoder.encode(value, StandardCharsets.UTF_8); }
    @Override public void close() { http.shutdownNow(); }

    private static final class Oversized extends IOException { }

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
                    result.completeExceptionally(new Oversized());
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
