import 'dart:convert';
import 'package:crypto/crypto.dart';

/// 仅生成项目组合声明和生命周期；签名/准入/主题准备复用框架实现。
String serviceRemoteNamespace(String projectId) =>
    'zero.service.${sha256.convert(utf8.encode(projectId)).toString().substring(0, 16)}';

/// 与StaticOwnerRpcRoutes的长度定界摘要一致，供部署ACL限定实际启动前缀。
String serviceOwnerEndpointPrefix(
        String projectId, String service, String process, String kind) =>
    '${serviceRemoteNamespace(projectId)}.owner.$kind.'
    '${sha256.convert(utf8.encode('${service.length}:$service${process.length}:$process'))}.';

String _bootstrapCheck(Map<String, String> bootstrapByService) {
  if (bootstrapByService.isEmpty) return '';
  return '''
            String brokerBootstrap = switch (spec.id()) {
${bootstrapByService.entries.map((entry) => '                case ${jsonEncode(entry.key)} -> ${entry.value};').join('\n')}
                default -> kafka.bootstrapServers();
            };
            if (!brokerBootstrap.equals(kafka.bootstrapServers())) {
                throw new IllegalArgumentException("Kafka material bootstrap differs from the selected broker for " + spec.id());
            }
''';
}

String serviceRemoteRuntimeJava(String projectId,
        {bool state = false,
        bool tracing = false,
        bool readRetry = false,
        bool discovery = false,
        Map<String, String> bootstrapByService = const {},
        Map<String, String>? bootstrapExpressions}) =>
    _remote
        .replaceAll('@NAMESPACE@', serviceRemoteNamespace(projectId))
        .replaceAll('@BOOTSTRAP_CHECK@', _bootstrapCheck(bootstrapExpressions ?? bootstrapByService.map((key, value) => MapEntry(key, jsonEncode(value)))))
        .replaceAll('@DISCOVERY_FIELD@', discovery ? _discoveryField : '')
        .replaceAll('@DISCOVERY_SUPPORT@', discovery ? _discoverySupport : '')
        .replaceAll('@EXCLUSIVE_PEER_ARG@',
            discovery ? ', ServiceDiscoveredRpcRoutes.isTarget(id)' : '')
        .replaceAll('@EXCLUSIVE_PEER_PARAMETER@',
            discovery ? ', final boolean exclusiveRequests' : '')
        .replaceAll('@EXCLUSIVE_PEER_FIELD@',
            discovery ? 'private final boolean exclusiveRequests;' : '')
        .replaceAll(
            '@EXCLUSIVE_PEER_INIT@',
            discovery
                ? 'this.exclusiveRequests = exclusiveRequests;\n            if (exclusiveRequests) adapter.enableExclusiveRequestDrain();\n            '
                : '')
        .replaceAll(
            '@EXCLUSIVE_DRAIN_START@',
            discovery
                ? '\n            if (peer.exclusiveRequests) peer.adapter.sealExclusiveRequests();'
                : '')
        .replaceAll(
            '@EXCLUSIVE_DRAIN_WAIT@',
            discovery
                ? ',\n                    peer.exclusiveRequests ? peer.adapter.sealExclusiveRequests().toCompletableFuture() : CompletableFuture.completedFuture(null)'
                : '')
        .replaceAll(
            '@DISCOVERED_ENDPOINT@', discovery ? _discoveredEndpoint : '')
        .replaceAll(
            '@SKIP_DISCOVERED_SHARED_TOPIC@',
            discovery
                ? 'if (link.discoverTarget()) continue;\n                    '
                : '')
        .replaceAll(
            '@EXCLUSIVE_DISCOVERED_TOPIC@',
            discovery
                ? 'if (ServiceDiscoveredRpcRoutes.isTarget(id)) exclusive.add(config.topic());\n                '
                : '')
        .replaceAll(
            '@FIXED_TOPIC@', discovery ? ' && !link.discoverTarget()' : '')
        .replaceAll('@RESOLVE_INSTANCE@', discovery ? _resolveInstance : '')
        .replaceAll(
            '@OBSERVE_DISCOVERY@',
            discovery
                ? 'if (link.discoverTarget()) return observeUntil(actual, context, source.timer);\n        '
                : '')
        .replaceAll(
            '@DISCOVERY_TIMER_FIELD@',
            discovery
                ? 'private final java.util.concurrent.ScheduledExecutorService timer;'
                : '')
        .replaceAll('@DISCOVERY_TIMER_INIT@',
            discovery ? 'this.timer = timer;\n            ' : '')
        .replaceAll(
            '@RPC_TIMER_INIT@',
            discovery || readRetry
                ? 'var timer = execution.scheduledExecutor("rpc");\n            '
                : '')
        .replaceAll('@RETRY_IMPORTS@', readRetry ? _readRetryImports : '')
        .replaceAll('@RETRY_POLICY_FIELD@',
            readRetry ? ', RpcRetryPolicy readRetry' : '')
        .replaceAll(
            '@RETRY_PREPARE@',
            readRetry
                ? 'var readRetry = retryPolicy(spec.id(), settings, prefix);\n            '
                : '')
        .replaceAll('@RETRY_POLICY_ARG@', readRetry ? ', readRetry' : '')
        .replaceAll('@RETRY_PEER_FIELD@',
            readRetry ? 'private final RpcRetryExecutor retry;' : '')
        .replaceAll('@RETRY_PEER_INIT@', readRetry ? _readRetryInit : '')
        .replaceAll(
            '@RPC_TIMER@',
            discovery || readRetry
                ? 'timer'
                : 'execution.scheduledExecutor("rpc")')
        .replaceAll(
            '@RETRY_PEER_STOP@',
            readRetry
                ? 'for (var peer : peers.values()) if (peer.retry != null) peer.retry.close();'
                : '')
        .replaceAll('@RETRY_STOP@',
            readRetry ? '\n            if (retry != null) retry.close();' : '')
        .replaceAll(
            '@RETRY_SUBMIT@',
            readRetry
                ? '''if (link.retryReadOnly()) {
                return readWithRetry(source, link, subject, body, context@INSTANCE_ARG@@TRACE_ARG@);
            }
            '''
                : '')
        .replaceAll('@RETRY_SUPPORT@', readRetry ? _readRetrySupport : '')
        .replaceAll('@INSTANCE_ARG@', discovery ? ', instance' : '')
        .replaceAll(
            '@INSTANCE_PARAMETER@',
            discovery
                ? ', final ServiceDiscoveredRpcRoutes.Endpoint instance'
                : '')
        .replaceAll(
            '@REQUEST_TOPIC@',
            discovery
                ? 'instance == null ? requestTopic(link.target()) : instance.topic()'
                : 'requestTopic(link.target())')
        .replaceAll(
            '@REQUEST_GROUP@',
            discovery
                ? 'instance == null ? group(link.target()) : instance.group()'
                : 'group(link.target())')
        .replaceAll(
            '@RETRY_DISPATCH@',
            tracing
                ? '(trace == null ? dispatch(source, signed, parent) : '
                    'trace.observe("service.rpc.transport", TraceSpanKind.INTERNAL, parent, '
                    'ignored -> dispatch(source, signed, parent)))'
                : 'dispatch(source, signed, parent)')
        .replaceAll(
            '@OWNED_REQUEST_TOPIC@',
            state
                ? '''if (ServiceCallRuntime.links().stream().anyMatch(link -> link.remote() && link.stateDomainRef() != null && link.target().equals(id))) {
                    topics.remove(config.topic()); exclusive.add(config.topic());
                }
                '''
                : '')
        .replaceAll(
            '@STATE_FIELD@',
            state
                ? '''private ServiceStateQueries queries;
    void queries(final ServiceStateQueries value) { queries = java.util.Objects.requireNonNull(value); }'''
                : '')
        .replaceAll(
            '@PAYLOAD_BYTES@',
            state
                ? 'group.zn.zero.ownership.rpc.FencedRpcPayload.MAX_BYTES'
                : 'ServiceJson.TEXT_BYTES')
        .replaceAll(
            '@ENDPOINT@',
            state
                ? '''if (ServiceCallRuntime.links().stream().anyMatch(link -> link.remote() && link.stateDomainRef() != null
                    && link.target().equals(spec.id()))) {
                var endpoint = group.zn.zero.ownership.rpc.StaticOwnerRpcRoutes.serviceEndpoint(NAMESPACE, spec.id(),
                        new group.zn.zero.ownership.ProcessIncarnation(startup.processId(), startup.incarnationId()));
                topic = endpoint.requestTopic(); consumerGroup = endpoint.consumerGroup();
            }'''
                : '')
        .replaceAll(
            '@RECEIVE@',
            state
                ? '''CompletionStage<JsonObject> handled;
                        if (link.stateDomainRef() == null) {
                            handled = calls.receive(link.id(), identity.subject(), decode(request.payload()), remaining, request.traceId()@TRACE_HEADER@);
                        } else {
                            var envelope = group.zn.zero.ownership.rpc.FencedRpcPayload.decode(request.payload());
                            var owner = envelope.lease().owner();
                            if (!owner.processId().equals(target.prepared.startup().processId())
                                    || !owner.incarnationId().equals(target.prepared.startup().incarnationId())) {
                                throw new IllegalArgumentException("signed state request belongs to another process incarnation");
                            }
                            handled = calls.receive(link.id(), identity.subject(), decode(envelope.payload()), remaining,
                                    request.traceId(), envelope.lease()@TRACE_HEADER@);
                        }'''
                : '''var handled = calls.receive(link.id(), identity.subject(), decode(request.payload()), remaining, request.traceId()@TRACE_HEADER@);''')
        .replaceAll('@TRACE_HEADER@', tracing ? ', request.traceParent()' : '')
        .replaceAll(
            '@TRACE_IMPORT@',
            tracing
                ? 'import group.zn.zero.log.TraceContextPropagator;\nimport group.zn.zero.log.TraceSpanKind;\n'
                : '')
        .replaceAll(
            '@TRACE_CONTEXT@', tracing ? '.withTrace(parent.trace())' : '')
        .replaceAll(
            '@TRACE_SEND@',
            tracing
                ? ', parent.trace() == null ? "" : TraceContextPropagator.inject(parent.trace())'
                : '')
        .replaceAll(
            '@STATE_SEND@',
            state
                ? '''if (link.stateDomainRef() != null) {
            try {
                var intent = ServiceStateProtocol.intent(subject, body);
                if ("receipt".equals(ServiceJson.string(body, "operation"))) {
                    var receipt = @RECEIPT_LOOKUP@;
                    return CompletableFuture.completedFuture(ServiceStateProtocol.response(receipt));
                }
                if (!"idempotentWrite".equals(link.semantics())) throw new IllegalArgumentException("state commit requires its persistent idempotent contract");
                var target = @OWNER_LOOKUP@;
                topic = target.provider().requestTopic(); consumerGroup = target.provider().consumerGroup();
                payload = new group.zn.zero.ownership.rpc.FencedRpcPayload(target.lease(), payload).encode();
            } catch (group.zn.zero.ownership.OwnershipException failure) {
                return CompletableFuture.completedFuture(ServiceStateProtocol.failure(failure));
            }
        }'''
                : '')
        .replaceAll(
            '@TRACE_PARAMETER@', tracing ? ', final ServiceTracing trace' : '')
        .replaceAll('@TRACE_ARG@', tracing ? ', trace' : '')
        .replaceAll(
            '@RECEIPT_LOOKUP@',
            _measure('service.rpc.receipt',
                'queries.lookup(link, intent, parent)', tracing))
        .replaceAll(
            '@OWNER_LOOKUP@',
            _measure(
                'service.rpc.locate', 'queries.resolve(link, parent)', tracing))
        .replaceAll(
            '@TRACE_DISPATCH@',
            tracing
                ? '''if (trace != null) return trace.observe("service.rpc.transport", TraceSpanKind.INTERNAL, parent,
                ignored -> dispatch(source, signed, parent));'''
                : '');

String _measure(String name, String action, bool tracing) => tracing
    ? 'trace == null ? $action : trace.measure("$name", parent, () -> $action)'
    : action;

const _readRetryImports = '''import group.zn.zero.rpc.client.RpcRetryExecutor;
import group.zn.zero.rpc.client.RpcRetryPolicy;
import group.zn.zero.rpc.common.RpcResult;
''';

const _readRetryInit = '''retry = prepared.readRetry() == null ? null
                    : new RpcRetryExecutor(prepared.readRetry(), prepared.pending(), execution.remoteIoExecutor(), timer);
            ''';

const _discoveryField = r'''
    private ServiceDiscoveredRpcRoutes discoveredRoutes;
    void discovery(final ServiceDiscoveryRuntime discovery) {
        discoveredRoutes = new ServiceDiscoveredRpcRoutes(discovery);
    }
''';

const _discoveredEndpoint =
    r'''if (ServiceDiscoveredRpcRoutes.isTarget(spec.id())) {
                var endpoint = ServiceDiscoveredRpcRoutes.endpoint(spec.id(), startup.incarnationId());
                topic = endpoint.topic(); consumerGroup = endpoint.group();
            }''';

const _resolveInstance =
    r'''ServiceDiscoveredRpcRoutes.Endpoint instance = null;
            if (link.discoverTarget()) {
                context.requireRemaining();
                instance = discoveredRoutes.select(link);
                context.requireRemaining();
                if (stopped) throw ZeroException.of(RpcErrorCode.CLOSED);
            }''';

const _discoverySupport = r'''
    /** Advertise an instance only after the real request consumer has a partition. */
    void awaitDiscoveredTargets() {
        for (var entry : peers.entrySet()) {
            if (!ServiceDiscoveredRpcRoutes.isTarget(entry.getKey())) continue;
            var peer = entry.getValue();
            peer.adapter.awaitRequestAssignment(peer.prepared.topic(), peer.prepared.group(),
                    java.time.Duration.ofMillis(peer.prepared.connection().startupTimeoutMillis()));
        }
    }

    /** The caller may stop waiting while the real lookup still owns its slot. */
    private static CompletionStage<JsonObject> observeUntil(final CompletionStage<JsonObject> actual,
            final ServiceCallContext context, final java.util.concurrent.ScheduledExecutorService timer) {
        var observation = new CompletableFuture<JsonObject>();
        actual.whenComplete((value, failure) -> {
            if (failure == null) observation.complete(value); else observation.completeExceptionally(failure);
        });
        if (!observation.isDone()) {
            var deadline = timer.schedule(() -> observation.completeExceptionally(ZeroException.of(RpcErrorCode.REQUEST_TIMEOUT)),
                    context.remainingNanos(), TimeUnit.NANOSECONDS);
            observation.whenComplete((value, failure) -> deadline.cancel(false));
        }
        return observation.minimalCompletionStage();
    }
''';

const _readRetrySupport = r'''
    private static RpcRetryPolicy retryPolicy(final String service, final ServiceSettings settings, final String rpcPrefix) {
        if (ServiceCallRuntime.links().stream().noneMatch(link -> link.retryReadOnly() && link.source().equals(service))) {
            return null;
        }
        String prefix = rpcPrefix + "retry.";
        return new RpcRetryPolicy(settings.number(prefix + "maxAttempts"), settings.number(prefix + "attemptTimeoutMillis"),
                settings.number(prefix + "initialBackoffMillis"), settings.number(prefix + "maxBackoffMillis"),
                settings.number(prefix + "jitterPercent"));
    }

    private CompletionStage<JsonObject> readWithRetry(final Peer source, final ServiceCallRuntime.Link link,
            final String subject, final JsonObject body, final ServiceCallContext parent@INSTANCE_PARAMETER@@TRACE_PARAMETER@) {
        if (source.retry == null || link.stateDomainRef() != null || !"readOnly".equals(link.semantics())) {
            throw new IllegalStateException("read retry requires an assembled stateless read-only link");
        }
        byte[] payload = body.toString().getBytes(StandardCharsets.UTF_8);
        long remaining = parent.remainingNanos();
        if (remaining <= 0) throw ZeroException.of(RpcErrorCode.REQUEST_TIMEOUT);
        var original = new RpcRequest(link.id(), source.prepared.kafka().replyTopic(), link.target(), link.id(), parent.traceId(),
                Instant.now().plusNanos(remaining), RpcMode.REQUEST_RESPONSE, new byte[0]);
        return source.retry.executeReadOnly(original, remaining,
                until -> tryRead(source, link, subject, payload, parent, until@INSTANCE_ARG@@TRACE_ARG@))
                .thenApply(outcome -> {
                    if (outcome.success()) return outcome.result();
                    throw ZeroException.of(outcome.errorCode(), "remote service rejected or outcome unknown", null);
                });
    }

    private CompletionStage<RpcResult<JsonObject>> tryRead(final Peer source, final ServiceCallRuntime.Link link,
            final String subject, final byte[] payload, final ServiceCallContext parent, final Instant until@INSTANCE_PARAMETER@@TRACE_PARAMETER@) {
        if (stopped) return CompletableFuture.completedStage(RpcResult.failure(RpcErrorCode.CLOSED, ""));
        long remaining = parent.remainingNanos();
        Instant now = Instant.now();
        Instant original = now.plusNanos(Math.max(0, remaining));
        Instant deadline = (until.isBefore(original) ? until : original).truncatedTo(java.time.temporal.ChronoUnit.MILLIS);
        if (!deadline.isAfter(now)) return CompletableFuture.completedStage(RpcResult.failure(RpcErrorCode.REQUEST_TIMEOUT, ""));
        var unsigned = new RpcRequest(UUID.randomUUID().toString(), source.prepared.kafka().replyTopic(), link.target(), link.id(),
                parent.traceId(), deadline, RpcMode.REQUEST_RESPONSE, @REQUEST_TOPIC@, @REQUEST_GROUP@,
                subject, null, payload@TRACE_SEND@);
        var signed = source.prepared.deployment().sign(unsigned, subject, permission(link.id()));
        return @RETRY_DISPATCH@.handle((value, failure) -> {
            Throwable current = failure;
            while (current instanceof java.util.concurrent.CompletionException && current.getCause() != null) {
                current = current.getCause();
            }
            if (current == null) return RpcResult.success(value);
            if (current instanceof ZeroException zero) return RpcResult.failure(zero.errorCode(), "");
            return RpcResult.failure(RpcErrorCode.INVOCATION_FAILED, "");
        });
    }
''';

const _remote = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.RpcMode;
@TRACE_IMPORT@import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.RpcResponse;
import group.zn.zero.rpc.RpcWorkScope;
@RETRY_IMPORTS@import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.kafka.KafkaRpcAdapter;
import group.zn.zero.rpc.kafka.KafkaRpcConnectionOptions;
import group.zn.zero.rpc.kafka.KafkaRpcConsumerExecution;
import group.zn.zero.rpc.kafka.KafkaRpcDeployment;
import group.zn.zero.rpc.kafka.KafkaRpcSettings;
import group.zn.zero.rpc.kafka.KafkaRpcInstanceTopics;
import group.zn.zero.rpc.observer.RpcTransportObserver;
import group.zn.zero.rpc.security.RpcRequestGate;
import group.zn.zero.rpc.spi.RpcHandlerRegistration;
import group.zn.zero.runtime.bootstrap.CloseSequence;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.time.Instant;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.TimeUnit;

/** 所选跨进程链路的唯一组合；每服务一个peer，执行器仍由ServiceApplication拥有。 @author zn */
final class ServiceRemoteRuntime implements AutoCloseable {
    static final String NAMESPACE = "@NAMESPACE@";
    static final int ENVELOPE_BYTES = 262144;
    record Prepared(KafkaRpcDeployment deployment, KafkaRpcConnectionOptions connection, KafkaRpcSettings kafka,
            int pending, int timeoutMillis, int drainMillis, int closeMillis,
            ServiceProcesses.Startup startup, String topic, String group@RETRY_POLICY_FIELD@) { }
    private final Map<String, Peer> peers = new LinkedHashMap<>();
    private final CloseSequence closing;
    private volatile boolean stopped;
    @STATE_FIELD@
    @DISCOVERY_FIELD@

    /** 所选服务的全部材料/参数先预检，不取得Kafka或执行域，不调用业务工厂。 */
    static Map<String, Prepared> prepare(final List<ServiceSpec> selected, final ServiceSettings settings,
            final Map<String, ServiceProcesses.Startup> startups) {
        return prepare(selected, settings, startups, new LinkedHashMap<>());
    }

    static Map<String, Prepared> prepare(final List<ServiceSpec> selected, final ServiceSettings settings,
            final Map<String, ServiceProcesses.Startup> startups, final Map<String, KafkaRpcDeployment> materials) {
        var result = new LinkedHashMap<String, Prepared>();
        for (var spec : selected) {
            if (ServiceCallRuntime.links().stream().noneMatch(link -> link.remote()
                    && (link.source().equals(spec.id()) || link.target().equals(spec.id())))) continue;
            String prefix = spec.id() + ".runtime.rpc.";
            @RETRY_PREPARE@var connection = new KafkaRpcConnectionOptions(settings.number(prefix + "connection.connectTimeoutMillis"),
                    settings.number(prefix + "connection.brokerRequestTimeoutMillis"), settings.number(prefix + "connection.startupTimeoutMillis"),
                    settings.number(prefix + "connection.publishWaitMillis"), settings.number(prefix + "connection.deliveryTimeoutMillis"),
                    settings.number(prefix + "connection.bufferBytes"), settings.number(prefix + "connection.pollMillis"),
                    settings.number(prefix + "connection.maxPollRecords"));
            int pending = settings.number(prefix + "maxInflight"), close = settings.number(prefix + "closeMillis");
            var deployment = materials.computeIfAbsent(spec.id(),
                    id -> KafkaRpcDeployment.load(Path.of(settings.text(id + ".rpc.credentialsFile"))));
            var startup = java.util.Objects.requireNonNull(startups.get(spec.id()), "selected process startup");
            String topic = requestTopic(spec.id()), consumerGroup = group(spec.id());
            @ENDPOINT@
            @DISCOVERED_ENDPOINT@
            var kafka = deployment.settings(serviceNamespace(spec.id()), startup.incarnationId(),
                    connection, pending, close, ENVELOPE_BYTES);
@BOOTSTRAP_CHECK@            result.put(spec.id(), new Prepared(deployment, connection, kafka, pending,
                    settings.number(prefix + "requestTimeoutMillis"), settings.number(prefix + "drainMillis"), close, startup, topic, consumerGroup@RETRY_POLICY_ARG@));
        }
        return java.util.Collections.unmodifiableMap(result);
    }

    /** 在业务工厂之前建立所选资源；任一失败关闭已取得peer，借用执行域由外层关闭。 */
    ServiceRemoteRuntime(final Map<String, Prepared> prepared, final Map<String, ZeroRuntimeExecutors> executions,
            final Map<String, ServiceCredentials> credentials) {
        try {
            for (var entry : prepared.entrySet()) {
                String id = entry.getKey(); var config = entry.getValue();
                var topics = new java.util.LinkedHashSet<String>();
                for (var link : ServiceCallRuntime.links()) if (link.remote()) {
                    @SKIP_DISCOVERED_SHARED_TOPIC@if (link.stateDomainRef() == null && (link.source().equals(id) || link.target().equals(id))) topics.add(requestTopic(link.target()));
                    else if (link.stateDomainRef() != null && link.target().equals(id)) topics.add(config.topic());
                }
                var exclusive = new ArrayList<String>();
                exclusive.add(config.kafka().replyTopic());
                @OWNED_REQUEST_TOPIC@@EXCLUSIVE_DISCOVERED_TOPIC@var ownedTopics = KafkaRpcInstanceTopics.open(
                        config.deployment().clientProperties(config.connection()), List.copyOf(topics), exclusive,
                        config.connection().startupTimeoutMillis(), config.closeMillis(), ENVELOPE_BYTES);
                try { peers.put(id, new Peer(config, executions.get(id), credentials.get(id).subjects(), ownedTopics@EXCLUSIVE_PEER_ARG@)); }
                catch (RuntimeException | Error failure) {
                    try { ownedTopics.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
                    throw failure;
                }
            }
        } catch (RuntimeException | Error failure) {
            for (var peer : new ArrayList<>(peers.values()).reversed()) {
                try { peer.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            }
            throw failure;
        }
        closing = new CloseSequence(peers.values().stream().map(peer -> CloseSequence.once(peer)).toArray(CloseSequence.Action[]::new));
    }

    /** 在目标业务与执行域都已注册后绑定；外层负责所有服务同时publish。 */
    void bind(final ServiceCallRuntime calls) {
        for (var link : ServiceCallRuntime.links()) {
            var target = peers.get(link.target());
            if (!link.remote() || target == null) continue;
            String topic = link.stateDomainRef() == null@FIXED_TOPIC@ ? requestTopic(link.target()) : target.prepared.topic();
            String consumerGroup = link.stateDomainRef() == null@FIXED_TOPIC@ ? group(link.target()) : target.prepared.group();
            var route = new RpcRequestGate.Route(link.target(), link.id(), topic, consumerGroup,
                    serviceNamespace(link.source()) + ".reply.", permission(link.id()));
            target.bindings.add(target.adapter.registerScoped(route.service(), route.method(), route.topic(), route.group(),
                    target.gate.protect(route, (request, identity, remaining) -> {
                        @RECEIVE@
                        return handled.thenApply(value -> {
                            if (value == null || ServiceJson.encodedBytes(value) > ServiceJson.TEXT_BYTES) throw new IllegalArgumentException("RPC response JSON out of bounds");
                            return new RpcResponse(request.correlationId(), request.traceId(), SystemErrorCode.OK,
                                    value.toString().getBytes(StandardCharsets.UTF_8));
                        });
                    })));
        }
    }

    /** 唯一远程发起路径；可信主体和固定链路已由ServiceCallRuntime验证。 */
    CompletionStage<JsonObject> call(final ServiceCallRuntime.Link link, final String subject, final JsonObject body,
            final ServiceCallContext parent@TRACE_PARAMETER@) {
        var source = peers.get(link.source());
        if (source == null || stopped) throw new IllegalStateException("remote service not accepting");
        long started = System.nanoTime();
        long budget = Math.min(parent.remainingNanos(), TimeUnit.MILLISECONDS.toNanos(source.prepared.timeoutMillis()));
        if (budget <= 0) throw ZeroException.of(RpcErrorCode.REQUEST_TIMEOUT);
        var context = new ServiceCallContext(() -> Math.min(parent.remainingNanos(), budget - (System.nanoTime() - started)),
                null, parent.traceId())@TRACE_CONTEXT@;
        // 在排队前占用同一来源服务预算；取消观察不撤回实际查询/发送，不提前归还名额。
        var actual = source.work.submit(() -> {
            @RESOLVE_INSTANCE@
            @RETRY_SUBMIT@return send(source, link, subject, body, context@INSTANCE_ARG@@TRACE_ARG@);
        });
        @OBSERVE_DISCOVERY@return actual;
    }

@RETRY_SUPPORT@@DISCOVERY_SUPPORT@    private CompletionStage<JsonObject> send(final Peer source, final ServiceCallRuntime.Link link, final String subject,
            final JsonObject body, final ServiceCallContext parent@INSTANCE_PARAMETER@@TRACE_PARAMETER@) {
        parent.requireRemaining();
        String topic = @REQUEST_TOPIC@, consumerGroup = @REQUEST_GROUP@;
        byte[] payload = body.toString().getBytes(StandardCharsets.UTF_8);
        @STATE_SEND@
        long remaining = parent.remainingNanos();
        if (remaining <= 0) throw ZeroException.of(RpcErrorCode.REQUEST_TIMEOUT);
        String correlation = UUID.randomUUID().toString();
        var unsigned = new RpcRequest(correlation, source.prepared.kafka().replyTopic(), link.target(), link.id(), parent.traceId(),
                Instant.now().plusNanos(remaining).truncatedTo(java.time.temporal.ChronoUnit.MILLIS), RpcMode.REQUEST_RESPONSE,
                topic, consumerGroup, subject, null, payload@TRACE_SEND@);
        var signed = source.prepared.deployment().sign(unsigned, subject, permission(link.id()));
        parent.requireRemaining();
        @TRACE_DISPATCH@
        return dispatch(source, signed, parent);
    }

    private CompletionStage<JsonObject> dispatch(final Peer source, final RpcRequest signed, final ServiceCallContext parent) {
        var result = new CompletableFuture<JsonObject>();
        source.adapter.request(signed).whenComplete((response, failure) -> {
            if (failure != null) result.completeExceptionally(failure);
            else {
                try {
                    parent.requireRemaining();
                    if (!SystemErrorCode.OK.code().equals(response.errorCode().code())) {
                        throw ZeroException.of(response.errorCode(), "remote service rejected or outcome unknown", null);
                    }
                    result.complete(decode(response.payload()));
                } catch (RuntimeException invalid) { result.completeExceptionally(invalid); }
            }
        });
        return result.minimalCompletionStage();
    }

    /** 所有peer同一停止起点；RPC排空与外层服务排空取较早截止，不按每个peer续期。 */
    void stop() {
        synchronized (this) {
            if (stopped) return;
            long start = System.nanoTime();
            for (var peer : peers.values()) {
                peer.deadline = start + TimeUnit.MILLISECONDS.toNanos(peer.prepared.drainMillis());
            }
            stopped = true;
        }
        for (var peer : peers.values()) {
            peer.gate.stop(); peer.work.stop();@EXCLUSIVE_DRAIN_START@
        }
        @RETRY_PEER_STOP@
    }
    static JsonObject decode(final byte[] bytes) {
        if (bytes.length > ServiceJson.TEXT_BYTES) throw new IllegalArgumentException("RPC JSON out of bounds");
        try { return ServiceJson.parse(StandardCharsets.UTF_8.newDecoder().decode(java.nio.ByteBuffer.wrap(bytes)).toString()); }
        catch (java.nio.charset.CharacterCodingException invalid) { throw new IllegalArgumentException("RPC JSON requires valid UTF-8", invalid); }
    }
    void await(final String id, final long serviceDeadline) {
        var peer = peers.get(id); if (peer == null) return;
        try {
            CompletableFuture.allOf(peer.gate.drained().toCompletableFuture(), peer.work.stop().toCompletableFuture()@EXCLUSIVE_DRAIN_WAIT@)
                    .get(Math.max(0, Math.min(serviceDeadline, peer.deadline) - System.nanoTime()), TimeUnit.NANOSECONDS);
        }
        catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new IllegalStateException("RPC drain interrupted; result unknown", failure); }
        catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException failure) {
            throw new IllegalStateException("RPC drain failed; result unknown", failure);
        }
    }
    @Override public void close() { stop(); closing.close(); }
    static String serviceNamespace(final String id) { return NAMESPACE + "." + id; }
    static String requestTopic(final String id) { return serviceNamespace(id) + ".request"; }
    static String group(final String id) { return serviceNamespace(id) + ".group.business"; }
    private static String permission(final String link) { return "service-call:" + link; }

    /** 精确持有自身注册和adapter；验证器/执行域借用，不关闭别的服务。 */
    private static final class Peer implements AutoCloseable {
        private final Prepared prepared;
        private final RpcRequestGate gate;
        private final KafkaRpcAdapter adapter;
        private final RpcWorkScope work;
        @RETRY_PEER_FIELD@
        @DISCOVERY_TIMER_FIELD@
        @EXCLUSIVE_PEER_FIELD@
        private final KafkaRpcInstanceTopics topics;
        private final List<RpcHandlerRegistration> bindings = new ArrayList<>();
        private boolean closed;
        private Throwable closeFailure;
        private long deadline;
        Peer(final Prepared prepared, final ZeroRuntimeExecutors execution, final Set<String> subjects, final KafkaRpcInstanceTopics topics@EXCLUSIVE_PEER_PARAMETER@) {
            this.prepared = prepared; this.topics = topics;
            work = new RpcWorkScope(execution.remoteIoExecutor(), prepared.pending(), RpcErrorCode.CLOSED,
                    ServiceCallContext.AdmissionFailure.OUTBOUND_CAPACITY_EXCEEDED);
            gate = new RpcRequestGate(prepared.pending(), @PAYLOAD_BYTES@, subjects,
                    prepared.deployment().verifier(), execution.remoteIoExecutor());
            @RPC_TIMER_INIT@@DISCOVERY_TIMER_INIT@@RETRY_PEER_INIT@adapter = new KafkaRpcAdapter(prepared.kafka(), RpcTransportObserver.noop(),
                    KafkaRpcConsumerExecution.concurrent(execution.remoteIoExecutor()), @RPC_TIMER@);
            @EXCLUSIVE_PEER_INIT@adapter.securityMetadataVerifier(prepared.deployment().verifier());
        }
        @Override public synchronized void close() {
            if (closed) {
                if (closeFailure != null) throw new IllegalStateException("previous RPC close failed", closeFailure);
                return;
            }
            closed = true; gate.stop(); work.stop();@RETRY_STOP@
            Throwable failed = null;
            for (var binding : bindings.reversed()) {
                try { binding.close(); } catch (RuntimeException | Error failure) {
                    if (failed == null) failed = failure; else failed.addSuppressed(failure);
                }
            }
            try { adapter.close(); } catch (RuntimeException | Error failure) {
                if (failed == null) failed = failure; else failed.addSuppressed(failure);
            }
            try { topics.close(); } catch (RuntimeException | Error failure) {
                if (failed == null) failed = failure; else failed.addSuppressed(failure);
            }
            closeFailure = failed;
            if (failed instanceof Error error) throw error;
            if (failed instanceof RuntimeException exception) throw exception;
        }
    }
}
''';
