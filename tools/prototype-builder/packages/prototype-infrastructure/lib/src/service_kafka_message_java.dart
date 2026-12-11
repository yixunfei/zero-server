import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';

import 'service_runtime_remote_java.dart' show serviceRemoteNamespace;
import 'service_container_addresses.dart';

String serviceKafkaMessageTopic(String projectId, String linkId) =>
    '${serviceRemoteNamespace(projectId)}.message.${sha256.convert(utf8.encode(linkId))}';

String serviceKafkaMessageGroup(String projectId, String linkId) =>
    '${serviceKafkaMessageTopic(projectId, linkId)}.consume';

String serviceKafkaRouteTopic(String projectId, ServiceMessagePlan route) =>
    route.subscription
        ? '${serviceRemoteNamespace(projectId)}.publication.'
            '${sha256.convert(utf8.encode(route.link.sourcePortRef))}'
        : serviceKafkaMessageTopic(projectId, route.id);

String serviceKafkaRouteGroup(String projectId, ServiceMessagePlan route) =>
    route.subscription
        ? '${serviceKafkaRouteTopic(projectId, route)}.group.${sha256.convert(utf8.encode(route.id))}'
        : serviceKafkaMessageGroup(projectId, route.id);

String serviceKafkaMessageRuntimeJava(ServiceAssemblyPlan plan, String projectId, {ServiceContainerSettings? containers}) {
  final routes = plan.messages.where((route) => route.broker != null);
  final publications = routes.any((route) => route.subscription);
  final tracing = plan.tracedServices.isNotEmpty;
  return _runtime
      .replaceAll('@TRACE_IMPORT@', tracing ? 'import group.zn.zero.log.TraceContextPropagator;\n' : '')
      .replaceAll('@TRACE_SEND@', tracing
          ? ', bounded.trace() == null ? "" : TraceContextPropagator.inject(bounded.trace())' : '')
      .replaceAll('@TRACE_RECEIVE@', tracing ? ', request.traceParent()' : '')
      .replaceAll('@NAMESPACE@', serviceRemoteNamespace(projectId))
      .replaceAll('@ROUTES@', routes.map((route) {
        final fields = [route.id, route.source.id, route.target.id,
          serviceKafkaRouteTopic(projectId, route),
          serviceKafkaRouteGroup(projectId, route)];
        final port = publications ? ', ${jsonEncode(route.subscription ? route.link.sourcePortRef : null)}' : '';
        return 'new Route(${fields.map(jsonEncode).join(', ')}, ${route.deadlineMillis}$port)';
      }).join(',\n        '))
      .replaceAll('@PUBLICATION_PORT@', publications ? ', String publicationPort' : '')
      .replaceAll('@PUBLICATION_ROUTE@', publications ? _publicationRoute : '')
      .replaceAll('@PERMISSION@', publications
          ? 'published() ? "service-publication:" + publicationPort : "service-message:" + id'
          : '"service-message:" + id')
      .replaceAll('@TOPICS@', publications ? '.distinct()' : '')
      .replaceAll('@REGISTER@', publications ? '$_registerPublication else ' : '')
      .replaceAll('@WIRE_SERVICE@', publications ? 'route.published() ? route.source() : route.target()' : 'route.target()')
      .replaceAll('@WIRE_METHOD@', publications ? 'route.published() ? route.publicationPort() : route.id()' : 'route.id()')
      .replaceAll('@WIRE_GROUP@', publications ? 'route.signedGroup()' : 'route.group()')
      .replaceAll('@BOOTSTRAP_CASES@', kafkaAddressExpressions(plan, containers ?? ServiceContainerSettings()).entries
          .map((entry) => '                case ${jsonEncode(entry.key)} -> ${entry.value};')
          .join('\n'));
}

const _publicationRoute = r'''
        boolean published() { return publicationPort != null; }
        String signedGroup() { return published() ? topic + ".publication" : group; }''';

const _registerPublication = r'''if (route.published()) {
                peer.adapter().registerOnewayPublication(route.source(), route.publicationPort(), route.topic(),
                        route.group(), route.signedGroup(), request -> receive(calls, route, request));
            }''';

const _runtime = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
@TRACE_IMPORT@import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.RpcResponse;
import group.zn.zero.rpc.RpcWorkScope;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.kafka.KafkaRpcAdapter;
import group.zn.zero.rpc.kafka.KafkaRpcConnectionOptions;
import group.zn.zero.rpc.kafka.KafkaRpcConsumerExecution;
import group.zn.zero.rpc.kafka.KafkaRpcDeployment;
import group.zn.zero.rpc.kafka.KafkaRpcInstanceTopics;
import group.zn.zero.rpc.kafka.KafkaRpcSettings;
import group.zn.zero.runtime.bootstrap.CloseSequence;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import group.zn.zero.security.SecurityContextBridge;
import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.time.Duration;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.TimeUnit;

/** 固定 Kafka 单向关系。发送阶段等待生产确认，接收阶段跟踪实际目标工作。 @author zn */
final class ServiceKafkaMessageRuntime implements AutoCloseable {
    private static final int ENVELOPE_BYTES = 262144;
    private static final List<Route> ROUTES = List.of(
        @ROUTES@);

    private record Route(String id, String source, String target, String topic, String group, int deadlineMillis@PUBLICATION_PORT@) {
        boolean involves(final String service) { return source.equals(service) || target.equals(service); }
        String permission() { return @PERMISSION@; }@PUBLICATION_ROUTE@
    }
    record Prepared(KafkaRpcDeployment deployment, KafkaRpcConnectionOptions connection, KafkaRpcSettings kafka,
            int inflight, int timeoutMillis, int drainMillis, int closeMillis, List<String> topics) { }
    private record Peer(Prepared config, KafkaRpcAdapter adapter, RpcWorkScope outbound) { }

    private final Map<String, Peer> peers = new LinkedHashMap<>();
    private final CompletableFuture<Void> ready = new CompletableFuture<>();
    private final CloseSequence closing;
    private volatile boolean stopped;
    private long stopStarted;

    static boolean selected(final String id) { return ROUTES.stream().anyMatch(route -> route.id().equals(id)); }

    /** 校验所有入选职责的材料和预算，不创建客户端或调用业务工厂。 */
    static Map<String, Prepared> prepare(final List<ServiceSpec> services, final ServiceSettings settings,
            final Map<String, ServiceProcesses.Startup> startups) {
        return prepare(services, settings, startups, new LinkedHashMap<>());
    }

    static Map<String, Prepared> prepare(final List<ServiceSpec> services, final ServiceSettings settings,
            final Map<String, ServiceProcesses.Startup> startups, final Map<String, KafkaRpcDeployment> materials) {
        var prepared = new LinkedHashMap<String, Prepared>();
        for (var spec : services) {
            String id = spec.id();
            var topics = ROUTES.stream().filter(route -> route.involves(id)).map(Route::topic)@TOPICS@.toList();
            if (topics.isEmpty()) continue;
            String prefix = id + ".runtime.rpc.";
            var connection = new KafkaRpcConnectionOptions(settings.number(prefix + "connection.connectTimeoutMillis"),
                    settings.number(prefix + "connection.brokerRequestTimeoutMillis"), settings.number(prefix + "connection.startupTimeoutMillis"),
                    settings.number(prefix + "connection.publishWaitMillis"), settings.number(prefix + "connection.deliveryTimeoutMillis"),
                    settings.number(prefix + "connection.bufferBytes"), settings.number(prefix + "connection.pollMillis"),
                    settings.number(prefix + "connection.maxPollRecords"));
            int inflight = settings.number(prefix + "maxInflight"), close = settings.number(prefix + "closeMillis");
            var deployment = materials.computeIfAbsent(id,
                    service -> KafkaRpcDeployment.load(Path.of(settings.text(service + ".rpc.credentialsFile"))));
            var kafka = deployment.settings("@NAMESPACE@." + id + ".message", startups.get(id).incarnationId(),
                    connection, inflight, close, ENVELOPE_BYTES);
            String brokerBootstrap = switch (id) {
@BOOTSTRAP_CASES@
                default -> kafka.bootstrapServers();
            };
            if (!brokerBootstrap.equals(kafka.bootstrapServers())) {
                throw new IllegalArgumentException("Kafka material bootstrap differs from the selected broker for " + id);
            }
            prepared.put(id, new Prepared(deployment, connection, kafka, inflight,
                    settings.number(prefix + "requestTimeoutMillis"), settings.number(prefix + "drainMillis"), close, topics));
        }
        return java.util.Collections.unmodifiableMap(prepared);
    }

    ServiceKafkaMessageRuntime(final Map<String, Prepared> prepared, final Map<String, ZeroRuntimeExecutors> executions) {
        try {
            for (var entry : prepared.entrySet()) {
                String id = entry.getKey(); var config = entry.getValue();
                // 固定业务主题由部署者预建，只校验存在。这里没有独占主题。
                KafkaRpcInstanceTopics.verifyShared(config.deployment().clientProperties(config.connection()),
                        config.topics(), config.connection().startupTimeoutMillis(), config.closeMillis());
                var executor = executions.get(id).remoteIoExecutor();
                var outbound = new RpcWorkScope(executor, config.inflight());
                var adapter = KafkaRpcAdapter.onewayOnly(config.kafka(), event -> {
                    switch (event.type()) {
                        case ONEWAY_SENT, SEND_FAILED, REQUEST_REJECTED, HANDLER_SUCCEEDED, HANDLER_FAILED, CONSUMER_RESTARTING ->
                            System.getLogger(ServiceKafkaMessageRuntime.class.getName()).log(System.Logger.Level.INFO,
                                    "KAFKA_MESSAGE_" + event.type().name() + " service=" + id);
                        default -> { }
                    }
                }, KafkaRpcConsumerExecution.partitionOrdered(executor));
                adapter.securityMetadataVerifier(config.deployment().verifier());
                peers.put(id, new Peer(config, adapter, outbound));
            }
        } catch (RuntimeException | Error failure) {
            try { cleanup(peers).close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
        closing = cleanup(peers);
    }

    private static CloseSequence cleanup(final Map<String, Peer> peers) {
        return new CloseSequence(List.copyOf(peers.values()).reversed().stream().map(peer -> CloseSequence.once(peer.adapter()))
                .toArray(CloseSequence.Action[]::new));
    }

    /** 注册后验证分区分配。已取到的消息等待全部本地职责发布。 */
    void bind(final ServiceCallRuntime calls) {
        for (var route : ROUTES) {
            var peer = peers.get(route.target());
            if (peer == null) continue;
            @REGISTER@peer.adapter().register(route.target(), route.id(), route.topic(), route.group(),
                    request -> receive(calls, route, request));
        }
        for (var route : ROUTES) {
            var peer = peers.get(route.target());
            if (peer == null) continue;
            peer.adapter().awaitRequestAssignment(route.topic(), route.group(),
                    Duration.ofMillis(peer.config().connection().startupTimeoutMillis()));
        }
    }

    void publish() { ready.complete(null); }

    CompletionStage<Void> send(final String linkId, final String subject, final JsonObject body,
            final ServiceCallContext parent) {
        var route = ROUTES.stream().filter(value -> value.id().equals(linkId)).findFirst().orElseThrow();
        var peer = peers.get(route.source());
        if (peer == null || stopped || !ready.isDone()) throw ZeroException.of(RpcErrorCode.CLOSED);
        long deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(peer.config().timeoutMillis());
        var bounded = parent.limited(deadline, System::nanoTime);
        var actual = peer.outbound().submit(() -> {
            byte[] payload = body.toString().getBytes(StandardCharsets.UTF_8);
            bounded.requireRemaining();
            var until = Instant.now().plusNanos(bounded.remainingNanos()).truncatedTo(ChronoUnit.MILLIS);
            var unsigned = new RpcRequest(UUID.randomUUID().toString(), "", @WIRE_SERVICE@, @WIRE_METHOD@,
                    bounded.traceId(), until, RpcMode.ONEWAY, route.topic(), @WIRE_GROUP@, subject, null, payload@TRACE_SEND@);
            var signed = peer.config().deployment().sign(unsigned, subject, route.permission());
            bounded.requireRemaining();
            return peer.adapter().oneway(signed);
        });
        // 调用方只观察原期限；名额仍由生产确认或实际发送失败释放。
        return actual.toCompletableFuture().orTimeout(bounded.remainingNanos(), TimeUnit.NANOSECONDS).minimalCompletionStage();
    }

    private CompletionStage<RpcResponse> receive(final ServiceCallRuntime calls, final Route route, final RpcRequest request) {
        var identity = SecurityContextBridge.current().orElseThrow();
        if (!identity.permissions().contains(route.permission())) {
            return CompletableFuture.failedFuture(new IllegalArgumentException("SERVICE_MESSAGE_PERMISSION_DENIED"));
        }
        long started = System.nanoTime();
        long max = TimeUnit.MILLISECONDS.toNanos(route.deadlineMillis());
        long budget = Math.min(max, Duration.between(Instant.now(), request.timeoutAt()).toNanos());
        var context = new ServiceCallContext(() -> Math.min(budget - (System.nanoTime() - started),
                Duration.between(Instant.now(), request.timeoutAt()).toNanos()), null, request.traceId());
        return ready.thenCompose(ignored -> {
            if (stopped) throw ZeroException.of(RpcErrorCode.CLOSED);
            context.requireRemaining();
            final JsonObject body = decode(request.payload());
            try {
                return calls.receiveKafkaMessage(route.id(), identity.subject(), body, context@TRACE_RECEIVE@).handle((response, failure) -> {
                    if (failure != null) throw new IllegalStateException("SERVICE_MESSAGE_HANDLER_FAILED");
                    if (!ServiceMessageDispatch.isHandled(response)) throw new IllegalStateException("SERVICE_MESSAGE_HANDLER_UNBOUND");
                    context.requireRemaining();
                    return (RpcResponse) null;
                });
            } catch (RuntimeException failure) {
                if (stopped) throw ZeroException.of(RpcErrorCode.CLOSED);
                throw new IllegalStateException("SERVICE_MESSAGE_ADMISSION_REJECTED");
            }
        });
    }

    private static JsonObject decode(final byte[] bytes) {
        if (bytes.length > ServiceJson.TEXT_BYTES) throw new IllegalArgumentException("SERVICE_MESSAGE_PAYLOAD_TOO_LARGE");
        try { return ServiceJson.parse(StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString()); }
        catch (CharacterCodingException failure) { throw new IllegalArgumentException("SERVICE_MESSAGE_INVALID_UTF8"); }
    }

    synchronized void stop() {
        if (stopped) return;
        stopStarted = System.nanoTime();
        stopped = true;
        ready.completeExceptionally(ZeroException.of(RpcErrorCode.CLOSED));
        peers.values().forEach(peer -> peer.outbound().stop());
    }

    void await(final String id, final long serviceDeadline) {
        var peer = peers.get(id);
        if (peer == null) return;
        long deadline = Math.min(serviceDeadline, stopStarted + TimeUnit.MILLISECONDS.toNanos(peer.config().drainMillis()));
        try { peer.outbound().stop().toCompletableFuture().get(Math.max(0, deadline - System.nanoTime()), TimeUnit.NANOSECONDS); }
        catch (InterruptedException failure) {
            Thread.currentThread().interrupt(); throw new IllegalStateException("Kafka message drain interrupted; result unknown");
        } catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException failure) {
            throw new IllegalStateException("Kafka message drain failed; result unknown");
        }
    }

    @Override public void close() { stop(); closing.close(); }
}
''';
