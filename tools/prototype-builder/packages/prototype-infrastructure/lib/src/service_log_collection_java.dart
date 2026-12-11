import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

import 'service_kafka_log_export_java.dart';

String serviceLogCollectorRuntimeJava(ServiceAssemblyPlan plan) {
  final archive = plan.logCollectors.any((route) => route.archive != null);
  final base = _runtime
    .replaceFirst('@SPECS@', plan.logCollectors.map((route) {
      final output = route.output;
      final values = [
        route.module.id, route.module.ownerRef, route.input.topic,
        route.input.group, route.broker.bootstrap, route.kafkaMaterialKey,
        if (output != null) ...[route.clickhouseMaterialKey, output.endpoint,
          '${output.database}.${output.table}'] else ...[null, null, null],
      ].map(jsonEncode).join(', ');
      final destination = route.archiveOutput;
      final archiveSpec = destination == null ? 'null' :
          'new ServiceWebHdfsLogArchive.Spec(${jsonEncode(route.hadoopMaterialKey)}, '
          '${jsonEncode(destination.nameNode)}, ${jsonEncode(destination.directory)}, '
          'Set.of(${destination.dataNodes.map(jsonEncode).join(', ')}), ${destination.writeTimeoutMillis})';
      return 'new Spec($values, ${route.input.batchSize}, '
          '${output?.writeTimeoutMillis ?? 0}${archive ? ', $archiveSpec' : ''})';
    }).join(',\n        '))
    .replaceFirst('@MATERIAL_PROPERTIES@', serviceKafkaLogMaterialProperties)
    .replaceFirst('@MATERIAL_HELPERS@', serviceKafkaLogMaterialHelpers);
  if (!archive) return base;
  return base
      .replaceFirst('int batchSize, int writeMillis) { }',
          'int batchSize, int writeMillis, ServiceWebHdfsLogArchive.Spec archive) { }')
      .replaceFirst('ServiceClickHouseLogWriter.Access storage) { }',
          'ServiceClickHouseLogWriter.Access storage, ServiceWebHdfsLogArchive.Access hdfs) { }')
      .replaceFirst('ServiceClickHouseLogWriter.access(settings, spec.storageKey(), spec.module())))',
          'spec.storageKey() == null ? null : ServiceClickHouseLogWriter.access(settings, spec.storageKey(), spec.module()),\n'
          '                        spec.archive() == null ? null : ServiceWebHdfsLogArchive.access(settings, spec.archive(), spec.module())))')
      .replaceFirst('try (var writer = new ServiceClickHouseLogWriter(spec.endpoint(), spec.table(),\n                    spec.writeMillis(), configuration.storage())) {',
          'try (var writer = configuration.storage() == null ? null : new ServiceClickHouseLogWriter(spec.endpoint(),\n'
          '                    spec.table(), spec.writeMillis(), configuration.storage());\n'
          '                 var archive = configuration.hdfs() == null ? null : new ServiceWebHdfsLogArchive(spec.archive(), configuration.hdfs())) {')
      .replaceFirst('consume(writer);', 'consume(writer, archive);')
      .replaceFirst('private void consume(final ServiceClickHouseLogWriter writer) throws',
          'private void consume(final ServiceClickHouseLogWriter writer, final ServiceWebHdfsLogArchive archive) throws')
      .replaceFirst('                        writer.write(record);',
          '                        if (archive != null) archive.write(record);\n'
          '                        if (writer != null) writer.write(record);')
      .replaceFirst('spec.batchSize() * spec.writeMillis()',
          'spec.batchSize() * (spec.writeMillis() + (spec.archive() == null ? 0 : spec.archive().writeMillis()))');
}

const _runtime = r'''package group.zn.zero.prototype;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.cert.CertificateFactory;
import java.security.cert.X509Certificate;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.function.Supplier;
import java.util.stream.Collectors;
import org.apache.kafka.clients.consumer.Consumer;
import org.apache.kafka.clients.consumer.KafkaConsumer;
import org.apache.kafka.common.errors.AuthenticationException;
import org.apache.kafka.common.errors.AuthorizationException;
import org.apache.kafka.common.errors.WakeupException;
import org.apache.kafka.common.serialization.ByteArrayDeserializer;

/** Runs only the collectors owned by the selected process. @author zn */
final class ServiceLogCollectorRuntime implements AutoCloseable {
    private static final List<Spec> SPECS = List.of(
        @SPECS@);
    private static final Set<String> KEYS = Set.of("bootstrap", "username", "password", "trustCertificate");
    private final List<Worker> workers = new ArrayList<>();

    record Spec(String module, String service, String topic, String group, String bootstrap,
                        String materialKey, String storageKey, String endpoint, String table,
                        int batchSize, int writeMillis) { }
    record Prepared(Spec spec, Map<String, Object> kafka, ServiceClickHouseLogWriter.Access storage) { }

    static List<Prepared> prepare(final List<ServiceSpec> services, final ServiceSettings settings) {
        var selected = services.stream().map(ServiceSpec::id).collect(Collectors.toUnmodifiableSet());
        return SPECS.stream().filter(spec -> selected.contains(spec.service()))
                .map(spec -> new Prepared(spec, properties(spec, settings),
                        ServiceClickHouseLogWriter.access(settings, spec.storageKey(), spec.module())))
                .toList();
    }

    void start(final List<Prepared> configurations) {
        start(configurations, settings -> new KafkaConsumer<>(settings, new ByteArrayDeserializer(), new ByteArrayDeserializer()));
    }

    void start(final List<Prepared> configurations,
               final java.util.function.Function<Map<String, Object>, Consumer<byte[], byte[]>> consumers) {
        for (var configuration : configurations) {
            var worker = new Worker(configuration, () -> consumers.apply(configuration.kafka()));
            workers.add(worker);
            worker.thread.start();
        }
    }

    @Override public void close() {
        for (var worker : workers) worker.stop();
        var deadline = System.nanoTime() + Duration.ofSeconds(5).toNanos();
        for (var worker : workers) {
            try {
                if (!worker.thread.join(Duration.ofNanos(Math.max(0, deadline - System.nanoTime())))) {
                    throw new IllegalStateException("log collector did not stop: " + worker.spec.module());
                }
            } catch (InterruptedException failure) {
                Thread.currentThread().interrupt();
                throw new IllegalStateException("log collector close interrupted");
            }
        }
    }

    private static final class Worker {
        private final Spec spec;
        private final Prepared configuration;
        private final Supplier<Consumer<byte[], byte[]>> consumers;
        private final Thread thread;
        private volatile boolean stopping;
        private boolean unavailable;
        private long acknowledged;

        Worker(final Prepared configuration, final Supplier<Consumer<byte[], byte[]>> consumers) {
            this.spec = configuration.spec();
            this.configuration = configuration;
            this.consumers = consumers;
            this.thread = Thread.ofVirtual().name("service-log-collector-" + spec.module()).unstarted(this::run);
        }

        void stop() { stopping = true; thread.interrupt(); }

        private void run() {
            try (var writer = new ServiceClickHouseLogWriter(spec.endpoint(), spec.table(),
                    spec.writeMillis(), configuration.storage())) {
                while (!stopping) {
                    try {
                        consume(writer);
                    } catch (ServiceClickHouseLogWriter.InvalidRecord failure) {
                        report("INVALID_RECORD");
                        return;
                    } catch (AuthenticationException | AuthorizationException failure) {
                        report("KAFKA_ACCESS_DENIED");
                        return;
                    } catch (IOException | org.apache.kafka.common.KafkaException failure) {
                        if (stopping) return;
                        if (!unavailable) report(failure instanceof IOException ? "STORAGE_UNAVAILABLE" : "KAFKA_UNAVAILABLE");
                        unavailable = true;
                        Thread.sleep(Duration.ofSeconds(1));
                    }
                }
            } catch (InterruptedException failure) {
                if (!stopping) report("INTERRUPTED");
            } catch (RuntimeException failure) {
                if (!stopping) report("FAILED");
            } finally {
                report("STOPPED committedRecords=" + acknowledged);
            }
        }

        private void consume(final ServiceClickHouseLogWriter writer) throws IOException, InterruptedException {
            var consumer = consumers.get();
            try {
                consumer.subscribe(List.of(spec.topic()));
                while (!stopping) {
                    var batch = consumer.poll(Duration.ofMillis(500));
                    if (batch.isEmpty()) continue;
                    for (var record : batch) {
                        if (stopping) return;
                        writer.write(record);
                    }
                    if (stopping) return;
                    consumer.commitSync(batch.nextOffsets(), Duration.ofSeconds(2));
                    acknowledged += batch.count();
                    if (unavailable) report("RECOVERED");
                    unavailable = false;
                }
            } catch (WakeupException failure) {
                if (!stopping) throw failure;
            } finally {
                Thread.interrupted();
                try { consumer.close(Duration.ofSeconds(2)); }
                catch (RuntimeException failure) { report("KAFKA_CLOSE_FAILED"); }
            }
        }

        private void report(final String event) {
            System.err.println("LOG_COLLECTOR " + spec.module() + " " + event);
        }
    }

    private static Map<String, Object> properties(final Spec spec, final ServiceSettings settings) {
        try {
@MATERIAL_PROPERTIES@            values.put("group.id", spec.group());
            values.put("enable.auto.commit", false);
            values.put("allow.auto.create.topics", false);
            values.put("auto.offset.reset", "earliest");
            values.put("isolation.level", "read_committed");
            values.put("max.poll.records", spec.batchSize());
            values.put("max.poll.interval.ms", Math.max(300_000, spec.batchSize() * spec.writeMillis() + 10_000));
            values.put("fetch.max.bytes", 1_048_576);
            values.put("max.partition.fetch.bytes", 262_144);
            values.put("request.timeout.ms", 10_000);
            values.put("default.api.timeout.ms", 10_000);
            return Map.copyOf(values);
        } catch (IOException | RuntimeException | java.security.cert.CertificateException failure) {
            throw new IllegalArgumentException("invalid Kafka log deployment material for " + spec.module());
        }
    }

@MATERIAL_HELPERS@}
''';

const serviceClickHouseLogWriterJava = r'''package group.zn.zero.prototype;

import com.google.gson.Gson;
import com.google.gson.GsonBuilder;
import com.google.gson.JsonObject;
import com.google.gson.Strictness;
import java.io.IOException;
import java.net.URI;
import java.net.URLEncoder;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.List;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.Flow;
import java.util.concurrent.TimeUnit;
import org.apache.kafka.clients.consumer.ConsumerRecord;

/** Writes one deterministic row per Kafka coordinate and checks the full response. @author zn */
final class ServiceClickHouseLogWriter implements AutoCloseable {
    private static final Gson JSON = new GsonBuilder().setStrictness(Strictness.STRICT).create();
    private static final int MAX_RECORD_BYTES = 131_072;
    private final URI endpoint;
    private final Duration timeout;
    private final Access access;
    private final HttpClient client;

    static final class InvalidRecord extends RuntimeException { }

    record Access(String username, String password) {
        @Override public String toString() { return "ClickHouse access"; }
    }

    static Access access(final ServiceSettings settings, final String key, final String module) {
        try {
            var file = Path.of(settings.text(key));
            if (!file.isAbsolute()) throw new IllegalArgumentException();
            var values = new ServiceSettings.UniqueProperties();
            try (var input = Files.newInputStream(file)) {
                var bytes = ServiceSettings.readExternalInput(input, 4096, "ClickHouse credentials exceed limit");
                values.load(new java.io.StringReader(StandardCharsets.UTF_8.newDecoder()
                        .decode(ByteBuffer.wrap(bytes)).toString()));
            }
            if (!values.stringPropertyNames().equals(Set.of("username", "password"))) throw new IllegalArgumentException();
            String username = values.getProperty("username"), password = values.getProperty("password");
            if (!username.matches("[A-Za-z0-9_-]{1,64}") || !password.matches("[!-~]{16,256}")) {
                throw new IllegalArgumentException();
            }
            return new Access(username, password);
        } catch (IOException | RuntimeException failure) {
            throw new IllegalArgumentException("invalid ClickHouse log deployment material for " + module);
        }
    }

    ServiceClickHouseLogWriter(final String address, final String table, final int millis, final Access access) {
        var query = URLEncoder.encode("INSERT INTO " + table + " (topic, partition, offset, record) FORMAT JSONEachRow",
                StandardCharsets.UTF_8);
        this.endpoint = URI.create(address + "/?wait_end_of_query=1&async_insert=0&query=" + query);
        this.timeout = Duration.ofMillis(millis);
        this.access = access;
        this.client = HttpClient.newBuilder().connectTimeout(timeout).followRedirects(HttpClient.Redirect.NEVER).build();
    }

    void write(final ConsumerRecord<byte[], byte[]> record) throws IOException, InterruptedException {
        var row = new JsonObject();
        row.addProperty("topic", record.topic());
        row.addProperty("partition", record.partition());
        row.addProperty("offset", record.offset());
        row.addProperty("record", wire(record.value()));
        var request = HttpRequest.newBuilder(endpoint).timeout(timeout)
                .header("X-ClickHouse-User", access.username()).header("X-ClickHouse-Key", access.password())
                .POST(HttpRequest.BodyPublishers.ofString(row + "\n")).build();
        var exchange = client.sendAsync(request, ignored -> new EmptyBody());
        try {
            var response = exchange.get(timeout.toMillis(), TimeUnit.MILLISECONDS);
            if (response.statusCode() != 200 || response.headers().firstValue("X-ClickHouse-Exception-Code").isPresent()) {
                throw new IOException("ClickHouse insert not confirmed");
            }
        } catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException failure) {
            throw new IOException("ClickHouse insert not confirmed");
        } finally {
            if (!exchange.isDone()) exchange.cancel(true);
        }
    }

    private static String wire(final byte[] bytes) {
        if (bytes == null || bytes.length == 0 || bytes.length > MAX_RECORD_BYTES) throw new InvalidRecord();
        try {
            var text = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();
            var record = JSON.fromJson(text, JsonObject.class);
            var version = record == null ? null : record.get("schemaVersion");
            if (version == null || !version.isJsonPrimitive() || !version.getAsJsonPrimitive().isString()
                    || !"1".equals(version.getAsString())) throw new InvalidRecord();
            return text;
        } catch (java.nio.charset.CharacterCodingException | com.google.gson.JsonParseException failure) {
            throw new InvalidRecord();
        }
    }

    @Override public void close() { client.shutdownNow(); }

    private static final class EmptyBody implements HttpResponse.BodySubscriber<Void> {
        private final CompletableFuture<Void> completion = new CompletableFuture<>();
        private Flow.Subscription subscription;

        @Override public CompletableFuture<Void> getBody() { return completion; }
        @Override public void onSubscribe(final Flow.Subscription value) {
            subscription = value;
            value.request(Long.MAX_VALUE);
        }
        @Override public void onNext(final List<ByteBuffer> buffers) {
            if (buffers.stream().anyMatch(ByteBuffer::hasRemaining)) {
                subscription.cancel();
                completion.completeExceptionally(new IOException("unexpected ClickHouse response body"));
            }
        }
        @Override public void onError(final Throwable failure) { completion.completeExceptionally(failure); }
        @Override public void onComplete() { completion.complete(null); }
    }
}
''';
