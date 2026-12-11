import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

String serviceKafkaLogExportRuntimeJava(ServiceAssemblyPlan plan) =>
    _runtime.replaceFirst('@SPECS@', plan.logExports.map((route) {
      final binding = route.binding;
      final identifiers = [route.module.id, route.module.ownerRef, binding.topic,
        route.broker.bootstrap, route.materialKey].map(jsonEncode).join(', ');
      return 'new Spec($identifiers, ${binding.queueCapacity}, '
          '${binding.deliveryTimeoutMillis}, ${binding.closeTimeoutMillis})';
    }).join(',\n        '))
    .replaceFirst('@MATERIAL_PROPERTIES@', serviceKafkaLogMaterialProperties)
    .replaceFirst('@MATERIAL_HELPERS@', serviceKafkaLogMaterialHelpers);

const _runtime = r'''package group.zn.zero.prototype;

import group.zn.zero.runtime.bootstrap.CloseSequence;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.cert.CertificateFactory;
import java.security.cert.X509Certificate;
import java.time.Duration;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.TimeUnit;
import java.util.stream.Collectors;
import org.apache.kafka.clients.admin.Admin;
import org.apache.kafka.clients.admin.DescribeTopicsOptions;
import org.apache.kafka.clients.producer.KafkaProducer;
import org.apache.kafka.clients.producer.ProducerConfig;
import org.apache.kafka.common.serialization.StringSerializer;

/** Owns only the log producers selected by the current process. @author zn */
final class ServiceKafkaLogExportRuntime implements AutoCloseable {
    private static final List<Spec> SPECS = List.of(
        @SPECS@);
    private static final Set<String> KEYS = Set.of("bootstrap", "username", "password", "trustCertificate");
    private final Map<String, ServiceKafkaLogPublisher> publishers = new LinkedHashMap<>();

    private record Spec(String module, String service, String topic, String bootstrap,
                        String materialKey, int capacity, int deliveryMillis, int closeMillis) { }
    record Prepared(Spec spec, Map<String, Object> properties) { }

    static List<Prepared> prepare(final List<ServiceSpec> services, final ServiceSettings settings) {
        var selected = services.stream().map(ServiceSpec::id).collect(Collectors.toUnmodifiableSet());
        return SPECS.stream().filter(spec -> selected.contains(spec.service()))
                .map(spec -> new Prepared(spec, properties(spec, settings))).toList();
    }

    void start(final List<Prepared> configurations) {
        for (var prepared : configurations) {
            var spec = prepared.spec();
            KafkaProducer<String, String> producer = null;
            try {
                verifyTopic(spec.topic(), prepared.properties());
                producer = new KafkaProducer<>(prepared.properties(), new StringSerializer(), new StringSerializer());
                var publisher = new ServiceKafkaLogPublisher(producer, spec.module(), spec.topic(),
                        spec.capacity(), spec.closeMillis());
                publishers.put(spec.module(), publisher);
            } catch (RuntimeException | Error failure) {
                Throwable reported = failure instanceof Error ? failure :
                        new IllegalStateException("cannot open Kafka log exporter for " + spec.module());
                if (producer != null) {
                    try { producer.close(Duration.ZERO); } catch (RuntimeException closeFailure) {
                        reported.addSuppressed(new IllegalStateException("Kafka log producer cleanup failed"));
                    }
                }
                if (reported instanceof Error error) throw error;
                throw (RuntimeException) reported;
            }
        }
    }

    ServiceKafkaLogPublisher get(final String module) { return publishers.get(module); }

    @Override public void close() {
        var actions = new java.util.ArrayList<>(publishers.values()).reversed().stream()
                .map(CloseSequence::once).toArray(CloseSequence.Action[]::new);
        new CloseSequence(actions).close();
    }

    private static void verifyTopic(final String topic, final Map<String, Object> properties) {
        var admin = Admin.create(properties);
        try {
            admin.describeTopics(List.of(topic), new DescribeTopicsOptions().timeoutMs(2000))
                    .allTopicNames().get(2500, TimeUnit.MILLISECONDS);
        } catch (InterruptedException failure) {
            Thread.currentThread().interrupt();
            throw new IllegalStateException("Kafka log topic check interrupted");
        } catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException failure) {
            throw new IllegalStateException("Kafka log topic unavailable");
        } finally {
            admin.close(Duration.ZERO);
        }
    }

    private static Map<String, Object> properties(final Spec spec, final ServiceSettings settings) {
        try {
@MATERIAL_PROPERTIES@            values.put(ProducerConfig.ACKS_CONFIG, "all");
            values.put(ProducerConfig.ENABLE_IDEMPOTENCE_CONFIG, true);
            values.put(ProducerConfig.MAX_BLOCK_MS_CONFIG, 2000);
            values.put(ProducerConfig.REQUEST_TIMEOUT_MS_CONFIG, 1000);
            values.put(ProducerConfig.LINGER_MS_CONFIG, 0);
            values.put(ProducerConfig.DELIVERY_TIMEOUT_MS_CONFIG, spec.deliveryMillis());
            values.put(ProducerConfig.BUFFER_MEMORY_CONFIG, 262_144);
            values.put(ProducerConfig.MAX_REQUEST_SIZE_CONFIG, 131_072);
            return Map.copyOf(values);
        } catch (IOException | RuntimeException | java.security.cert.CertificateException failure) {
            throw new IllegalArgumentException("invalid Kafka log deployment material for " + spec.module());
        }
    }

@MATERIAL_HELPERS@}
''';

const serviceKafkaLogMaterialProperties = r'''            var material = new ServiceSettings.UniqueProperties();
            try (var input = Files.newInputStream(absolute(settings.text(spec.materialKey())))) {
                var bytes = ServiceSettings.readExternalInput(input, 16_384, "Kafka log material exceeds limit");
                material.load(new java.io.StringReader(StandardCharsets.UTF_8.newDecoder()
                        .decode(java.nio.ByteBuffer.wrap(bytes)).toString()));
            }
            if (!material.stringPropertyNames().equals(KEYS)) throw new IllegalArgumentException();
            var bootstrap = material.getProperty("bootstrap");
            var username = material.getProperty("username");
            var password = material.getProperty("password");
            if ((spec.bootstrap() != null && !spec.bootstrap().equals(bootstrap))
                    || !validBootstrap(bootstrap) || !username.matches("[A-Za-z0-9_-]{1,64}")
                    || !password.matches("[A-Za-z0-9_-]{32,128}")) throw new IllegalArgumentException();
            var values = new LinkedHashMap<String, Object>();
            values.put("bootstrap.servers", bootstrap);
            values.put("security.protocol", "SASL_SSL");
            values.put("sasl.mechanism", "PLAIN");
            values.put("sasl.jaas.config", "org.apache.kafka.common.security.plain.PlainLoginModule required username=\""
                    + username + "\" password=\"" + password + "\";");
            values.put("ssl.truststore.type", "PEM");
            values.put("ssl.truststore.certificates", certificates(absolute(material.getProperty("trustCertificate"))));
            values.put("ssl.endpoint.identification.algorithm", "https");
''';

const serviceKafkaLogMaterialHelpers = r'''    private static Path absolute(final String path) {
        var file = Path.of(path);
        if (!file.isAbsolute()) throw new IllegalArgumentException();
        return file;
    }

    private static boolean validBootstrap(final String value) {
        if (value.length() > 2048) return false;
        var endpoints = value.split(",", -1);
        if (endpoints.length > 16) return false;
        for (var endpoint : endpoints) {
            if (!endpoint.matches("[A-Za-z0-9][A-Za-z0-9.-]{0,252}:[0-9]{1,5}")) return false;
            int port = Integer.parseInt(endpoint.substring(endpoint.lastIndexOf(':') + 1));
            if (port < 1 || port > 65535) return false;
        }
        return true;
    }

    private static String certificates(final Path path) throws IOException, java.security.cert.CertificateException {
        byte[] bytes;
        try (var input = Files.newInputStream(path)) {
            bytes = ServiceSettings.readExternalInput(input, 65_536, "Kafka log trust bundle exceeds limit");
        }
        var chain = CertificateFactory.getInstance("X.509").generateCertificates(new ByteArrayInputStream(bytes));
        if (chain.isEmpty()) throw new IllegalArgumentException();
        var pem = new StringBuilder();
        for (var cert : chain) {
            ((X509Certificate) cert).checkValidity();
            pem.append("-----BEGIN CERTIFICATE-----\n").append(Base64.getMimeEncoder(64, new byte[]{10})
                    .encodeToString(cert.getEncoded())).append("\n-----END CERTIFICATE-----\n");
        }
        return pem.toString();
    }
''';

const serviceKafkaLogPublisherJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.log.ZeroLogRecord;
import java.time.Duration;
import java.util.ArrayDeque;
import java.util.concurrent.ExecutionException;
import org.apache.kafka.clients.producer.Producer;
import org.apache.kafka.clients.producer.ProducerRecord;

/** Keeps Kafka I/O off log callers and accounts for actual acknowledgements. @author zn */
final class ServiceKafkaLogPublisher implements AutoCloseable {
    private final Producer<String, String> producer;
    private final String topic;
    private final int capacity;
    private final Duration closeBudget;
    private final ArrayDeque<ZeroLogRecord> queue = new ArrayDeque<>();
    private final Thread worker;
    private final Object closeLock = new Object();
    private boolean closing;
    private boolean cleanupAttempted;
    private boolean active;
    private long published;
    private long rejected;
    private long failed;
    private long abandoned;

    ServiceKafkaLogPublisher(final Producer<String, String> producer, final String module,
                             final String topic, final int capacity, final int closeMillis) {
        this.producer = producer;
        this.topic = topic;
        this.capacity = capacity;
        this.closeBudget = Duration.ofMillis(closeMillis);
        this.worker = Thread.ofVirtual().name("service-log-" + module).unstarted(this::sendLoop);
        worker.start();
    }

    synchronized void offer(final ZeroLogRecord record) {
        if (closing || queue.size() + (active ? 1 : 0) >= capacity) {
            rejected++;
            return;
        }
        queue.addLast(record);
        notifyAll();
    }

    synchronized ServiceLocalLog.ExportSnapshot snapshot() {
        return new ServiceLocalLog.ExportSnapshot(queue.size(), active, published, rejected, failed, abandoned, closing);
    }

    private synchronized ZeroLogRecord next() throws InterruptedException {
        while (queue.isEmpty() && !closing) wait();
        active = !queue.isEmpty();
        return queue.pollFirst();
    }

    private void sendLoop() {
        try {
            ZeroLogRecord record;
            while ((record = next()) != null) send(record);
        } catch (InterruptedException failure) {
            Thread.currentThread().interrupt();
        } finally {
            synchronized (this) {
                abandoned += queue.size() + (active ? 1 : 0);
                queue.clear();
                active = false;
                closing = true;
            }
        }
    }

    private void send(final ZeroLogRecord record) throws InterruptedException {
        try {
            producer.send(new ProducerRecord<>(topic, record.module(), encode(record))).get();
        } catch (ExecutionException | RuntimeException failure) {
            completeSend(false);
            return;
        }
        completeSend(true);
    }

    // Counts expose actual completion while keeping broker exceptions out of diagnostics.
    private synchronized void completeSend(final boolean acknowledged) {
        if (acknowledged) published++; else failed++;
        active = false;
    }

    @Override public void close() {
        synchronized (closeLock) {
            if (cleanupAttempted) return;
            cleanupAttempted = true;
            drainAndClose();
        }
    }

    private void drainAndClose() {
        synchronized (this) { closing = true; notifyAll(); }
        RuntimeException problem = null;
        boolean interrupted = false;
        try {
            if (!worker.join(closeBudget)) {
                worker.interrupt();
                problem = new IllegalStateException("Kafka log export drain expired");
            }
        } catch (InterruptedException failure) {
            interrupted = true;
            worker.interrupt();
            problem = new IllegalStateException("Kafka log export drain interrupted");
        }
        try {
            producer.close(Duration.ZERO);
        } catch (RuntimeException failure) {
            var cleanup = new IllegalStateException("Kafka log producer cleanup failed");
            if (problem == null) problem = cleanup; else problem.addSuppressed(cleanup);
        } finally {
            if (interrupted) Thread.currentThread().interrupt();
        }
        if (problem != null) throw problem;
    }

    private static String encode(final ZeroLogRecord record) {
        var json = new JsonObject();
        json.addProperty("schemaVersion", record.schemaVersion());
        json.addProperty("time", record.time().toString());
        json.addProperty("level", record.level().name());
        json.addProperty("logType", record.logType().name());
        json.addProperty("serviceName", record.serviceName());
        json.addProperty("instanceId", record.instanceId());
        json.addProperty("module", record.module());
        json.addProperty("operation", record.operation());
        json.addProperty("result", record.result().name());
        json.addProperty("traceId", record.traceId());
        if (record.errorCode() != null) json.addProperty("errorCode", record.errorCode().code());
        json.addProperty("message", record.message());
        var fields = new JsonObject();
        record.fields().forEach(fields::addProperty);
        json.add("fields", fields);
        return json.toString();
    }
}
''';
