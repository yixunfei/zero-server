import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'service_runtime_grpc_java.dart';
import 'service_runtime_direct_tls_java.dart';
import 'service_runtime_remote_java.dart' show serviceRemoteNamespace;
import 'service_runtime_tcp_direct_java.dart';
import 'service_runtime_websocket_direct_java.dart';
import 'service_static_directory_java.dart';
import 'service_nacos_direct_java.dart';
import 'service_nacos_replica_selection_java.dart';
import 'service_replica_weights_java.dart';
import 'service_lease_directory_java.dart';
import 'service_lease_protocol_java.dart';
import 'service_lease_registry_java.dart';
import 'service_lease_replica_slots_java.dart';
import 'service_lease_replica_selection_java.dart';
import 'service_lease_watches_java.dart';
import 'service_lease_access_java.dart';
import 'service_direct_call_policy_java.dart';
import 'service_tcp_read_retries_java.dart';

Map<String, String> serviceDirectJavaFiles(
    ServiceAssemblyPlan plan, String projectId, {ServiceContainerSettings? containers}) {
  final definitions = plan.directCalls.map((call) {
    final route = call.direct!;
    return 'new Route(${jsonEncode(call.id)}, ${jsonEncode(call.source)}, '
        '${jsonEncode(call.target)}, ${jsonEncode(call.transport.name)}, ${jsonEncode(route.method)}, '
        '${jsonEncode(route.path)}, 0, ${route.timeoutMillis}, '
        '${jsonEncode(route.operation)}, '
        '${jsonEncode(route.materialField(call.id, outbound: true))}, '
        '${jsonEncode(route.materialField(call.id, outbound: false))})';
  }).join(',\n            ');
  final transports = plan.directCalls.map((call) => call.transport).toSet();
  final encrypted = transports.any((transport) => transport.encrypted);
  final tcp = transports.contains(ServiceCallTransport.tcp);
  final websocket = transports.contains(ServiceCallTransport.websocket);
  final frames = transports.where((transport) => transport.frameFamily);
  final distinctListenerKinds = transports
      .where((transport) => plan.directListenerKind(transport) != transport.name);
  final https = plan.httpCalls.any((call) => call.transport.encrypted);
  final grpcTls = plan.grpcCalls.any((call) => call.transport.encrypted);
  final tracing = plan.tracedServices.isNotEmpty;
  final staticCalls =
      plan.directCalls.where((call) => call.staticDirectoryKey != null);
  final staticDirectory = staticCalls.isNotEmpty;
  final replicas = plan.staticReplicas.toList();
  final replicated = replicas.isNotEmpty;
  final weightedStatic = replicas.any((replica) => replica.group.memberWeights.isNotEmpty);
  final weightedGroups = plan.statelessReplicas.where((replica) => replica.group.memberWeights.isNotEmpty);
  final nacos = plan.nacosDirectDirectories.isNotEmpty;
  final nacosReplicas = plan.nacosReplicas.isNotEmpty;
  final leased = plan.leaseDirectories.isNotEmpty;
  final leaseReplicas = plan.leaseReplicas.isNotEmpty;
  final governed = plan.directCalls.where((call) => call.governance != null);
  final hasGovernance = governed.isNotEmpty;
  final retried = plan.directCalls.where((call) => call.directReadRetry != null);
  final hasReadRetry = retried.isNotEmpty;
  final dynamicDirectory = nacos || leased;
  final endpointIdentity = replicated || dynamicDirectory;
  final dynamicReceiver = [
    if (nacos) 'ServiceNacosDirectDirectory.uses(route.id())',
    if (leased) 'ServiceLeaseDirectory.uses(route.id())',
  ].join(' || ');
  final otherReceiverIdentity = nacosReplicas
      ? 'ServiceNacosReplicaSelection.receiverIdentity(id, startup, settings)'
      : 'startup.incarnationId()';
  final receiverIdentity = leaseReplicas
      ? (nacosReplicas
          ? 'ServiceLeaseDirectory.uses(route.id()) ? '
              'ServiceLeaseProtocol.Spec.receiverIdentity(id, startup, settings) : $otherReceiverIdentity'
          : 'ServiceLeaseProtocol.Spec.receiverIdentity(id, startup, settings)')
      : otherReceiverIdentity;
  return {
    'ServiceDirectRuntime.java': _runtime
        .replaceAll('@ROUTES@', definitions)
        .replaceAll(
            '@TRANSPORTS@',
            transports
                .map((transport) => jsonEncode(transport.name))
                .join(', '))
        .replaceAll(
            '@FACTORIES@',
            [
              for (final transport in transports)
                'case "${transport.name}" -> new Service${switch (transport) {
                  ServiceCallTransport.tcp => 'Tcp',
                  ServiceCallTransport.websocket => 'WebSocket',
                  _ when transport.httpFamily => 'Http',
                  _ => 'Grpc',
                }}Endpoint(config, execution);',
            ].join('\n                '))
        .replaceAll('@TLS_FIELD@', encrypted ? ', ServiceDirectTls tls' : '')
        .replaceAll('@WEBSOCKET_FIELDS@',
            websocket ? ', int handshakeMillis, int partialReadMillis' : '')
        .replaceAll(
            '@WEBSOCKET_PREPARE@',
            websocket
                ? ',\n                    settings.number(prefix + "initializationTimeoutMillis"), settings.number(prefix + "partialReadTimeoutMillis")'
                : '')
        .replaceAll(
            '@LISTENER_KIND@',
            distinctListenerKinds.isEmpty
                ? 'transport'
                : '(${distinctListenerKinds.map((value) => 'transport.equals("${value.name}") ? "${plan.directListenerKind(value)}" : ').join()}transport)')
        .replaceAll(
            '@FRAME_DEADLINE@',
            frames
                .map((value) => ' || route.transport().equals("${value.name}")')
                .join())
        .replaceAll(
            '@TLS_PREPARE@',
            encrypted
                ? ',\n                    ServiceDirectTls.load(id, transport, outbound, inbound, settings)'
                : '')
        .replaceAll('@DIRECTORY_PREPARE@', replicated
            ? _replicaPrepare
            : staticDirectory
                ? '\n            var directory = transport.equals("tcp") ? ServiceStaticDirectory.load(id, settings) : Map.<String, Integer>of();'
                : '')
        .replaceAll('@DIRECTORY_PORT_PARAMETER@',
            replicated ? ', final Integer discoveredPort, final String member'
                : staticDirectory ? ', final Integer discoveredPort' : '')
        .replaceAll('@DIRECTORY_PORT_ARGUMENT@',
            replicated ? ', selected == null ? null : selected.port(), selected == null ? member : selected.member()'
                : staticDirectory ? ', directory.get(specRoute.id())' : '')
        .replaceAll('@SETTINGS_PORT@', staticDirectory
            ? 'discoveredPort == null ? settings.number(prefix + "port") : discoveredPort'
            : 'settings.number(prefix + "port")')
        .replaceAll('@ROUTE_MEMBER@', endpointIdentity ? ', String member' : '')
        .replaceAll('@ROUTE_MEMBER_VALUE@', replicated ? ', member' : dynamicDirectory ? ', ""' : '')
        .replaceAll('@ROUTE_FIXED_CONSTRUCTOR@', endpointIdentity ? _routeFixedConstructor : '')
        .replaceAll('@REPLICA_BINDING@', replicated ? _replicaBinding
            .replaceAll('@WEIGHT_FIELD@', weightedStatic ? _replicaWeightField : '')
            .replaceAll('@WEIGHT_INIT@', weightedStatic ? _replicaWeightInit : '')
            .replaceAll('@WEIGHT_SELECT@', weightedStatic ? _replicaWeightSelect : '') : ') { }')
        .replaceAll('@REPLICA_ROUTE_PREPARE@', replicated ? _replicaRoutePrepare
            .replaceAll('@WEIGHT_FILTER@', weightedStatic ? _replicaWeightFilter : '')
            .replaceAll('@PRIMARY@', weightedStatic ? _weightedPrimary : 'advertised.isEmpty() ? null : advertised.getFirst()') : '')
        .replaceAll('@REPLICA_BIND@', replicated ? _replicaBind : '')
        .replaceAll('@DIRECT_READ_RETRY@', hasReadRetry ? _readRetryCall : '')
        .replaceAll('@OUTBOUND_ROUTE@', replicated ? 'binding.select()' : 'route')
        .replaceAll('@NACOS_ROUTE@', dynamicDirectory ? '$_nacosRoute\n' : '')
        .replaceAll('@NACOS_FIELD@',
            '${nacos ? '\n    private final ServiceNacosDirectDirectory directory;' : ''}'
            '${leased ? '\n    private final ServiceLeaseDirectory leaseDirectory;' : ''}')
        .replaceAll('@NACOS_PREPARE@', dynamicDirectory ? _nacosPrepare : '')
        .replaceAll('@NACOS_PREPARE_PASS@', dynamicDirectory ? ', startups' : '')
        .replaceAll('@NACOS_PREPARE_PARAM@', dynamicDirectory ? ', final Map<String, ServiceProcesses.Startup> startups' : '')
        .replaceAll('@NACOS_RECEIVER@', dynamicDirectory
            ? _nacosReceiver.replaceAll(
                '@DIRECTORY_RECEIVER@', leased ? '($dynamicReceiver)' : dynamicReceiver)
                .replaceAll('@DIRECTORY_RECEIVER_IDENTITY@', receiverIdentity)
            : '')
        .replaceAll('@NACOS_CONSTRUCTOR@', dynamicDirectory
            ? _nacosConstructor.replaceAll('@EXTRA_NULL@', nacos && leased ? ', null' : '')
              .replaceAll('@DIRECTORY_CONSTRUCTOR_PARAMETERS@',
                  '${nacos ? ', final ServiceNacosDirectDirectory directory' : ''}'
                  '${leased ? ', final ServiceLeaseDirectory leaseDirectory' : ''}')
              .replaceAll('@DIRECTORY_CONSTRUCTOR_FIELDS@',
                  '${nacos ? '\n        this.directory = directory;' : ''}'
                  '${leased ? '\n        this.leaseDirectory = leaseDirectory;' : ''}')
            : ') {')
        .replaceAll('@NACOS_CALL@', '${nacos ? _nacosCall : ''}${leased ? _leaseCall : ''}')
        .replaceAll('@NACOS_OBSERVATION@', dynamicDirectory ? _nacosObservation : '')
        .replaceAll('@DIRECT_SUBMIT@',
            hasGovernance ? 'source.submit(route.id(), ' : 'source.outboundWork.submit(')
        .replaceAll('@GOVERNANCE_FIELD@',
            hasGovernance ? '\n        private final Map<String, ServiceDirectCallPolicy> governance;' : '')
        .replaceAll('@GOVERNANCE_INIT@',
            hasGovernance ? '\n            governance = ServiceDirectCallPolicy.forLinks(config.outbound().keySet());' : '')
        .replaceAll('@GOVERNANCE_SUBMIT@', hasGovernance ? _governedSubmit : '')
        .replaceAll('@READ_RETRY_FIELD@',
            hasReadRetry ? '\n        private final ServiceTcpReadRetries readRetries;' : '')
        .replaceAll('@READ_RETRY_INIT@', hasReadRetry
            ? '\n            readRetries = new ServiceTcpReadRetries(config.outbound().keySet(), config.maxWork(), execution);'
            : '')
        .replaceAll('@READ_RETRY_STOP@',
            hasReadRetry ? '\n            readRetries.close();' : '')
        .replaceAll(
            '@TRACE_RECEIVE@', tracing ? ', message.traceParent()' : ''),
    if (staticDirectory)
      'ServiceStaticDirectory.java': serviceStaticDirectoryJava(staticCalls, replicas),
    if (hasGovernance)
      'ServiceDirectCallPolicy.java': serviceDirectCallPolicyJava(governed),
    if (hasReadRetry)
      'ServiceTcpReadRetries.java': serviceTcpReadRetriesJava(retried),
    if (nacos)
      'ServiceNacosDirectDirectory.java': serviceNacosDirectDirectoryJava(plan, projectId, containers: containers),
    if (nacosReplicas)
      'ServiceNacosReplicaSelection.java': serviceNacosReplicaSelectionJava(plan.nacosReplicas),
    if (weightedGroups.isNotEmpty)
      'ServiceReplicaWeights.java': serviceReplicaWeightsJava(weightedGroups),
    if (leased) ...{
      'ServiceLeaseDirectory.java': serviceLeaseDirectoryJava(replicated: leaseReplicas),
      'ServiceLeaseProtocol.java': serviceLeaseProtocolJava(plan.leaseDirectories),
      'ServiceLeaseRegistry.java': serviceLeaseRegistryJava(replicated: leaseReplicas),
      if (leaseReplicas) 'ServiceLeaseReplicaSlots.java': serviceLeaseReplicaSlotsJava,
      if (leaseReplicas)
        'ServiceLeaseReplicaSelection.java': serviceLeaseReplicaSelectionJava(
          plan.leaseReplicas.any((replica) => replica.group.memberWeights.isNotEmpty),
        ),
      'ServiceLeaseWatches.java': serviceLeaseWatchesJava,
      'ServiceLeaseAccess.java': serviceLeaseAccessJava(replicated: leaseReplicas),
    },
    'ServiceDirectProof.java': _proof
        .replaceAll('@NAMESPACE@', serviceRemoteNamespace(projectId))
        .replaceAll('@KEY_SEPARATION@', leased ? _keySeparation : '')
        .replaceAll('@MEMBER_PROOF@', endpointIdentity
            ? '\n                        + (route.member().isEmpty() ? "" : ":" + route.member())'
            : ''),
    'ServiceDirectEndpoint.java': _endpoint,
    if (encrypted) 'ServiceDirectTls.java': serviceDirectTlsJava,
    if (plan.httpCalls.isNotEmpty)
      'ServiceHttpEndpoint.java': _http
          .replaceAll(
              '@HTTP_CLIENT_TLS@',
              https
                  ? '''if (route.encrypted()) {
            builder.sslContext(config.tls().httpClient(route.target())).sslParameters(ServiceDirectTls.httpParameters());
        }'''
                  : '')
          .replaceAll(
              '@HTTP_SERVER_TLS@',
              https
                  ? ', config.tls() == null ? null : config.tls().httpServer(),\n                config.tls() == null ? 0 : config.tls().handshakeMillis()'
                  : ''),
    if (plan.grpcCalls.isNotEmpty)
      'ServiceGrpcEndpoint.java': serviceGrpcEndpointJava(grpcTls),
    if (tcp)
      'ServiceTcpEndpoint.java':
          serviceTcpEndpointJava(sharedFrames: websocket, readRetry: hasReadRetry),
    if (websocket) ...{
      'ServiceDirectFrames.java': serviceDirectFramesJava,
      'ServiceWebSocketEndpoint.java': serviceWebSocketEndpointJava,
    },
  };
}

const _replicaPrepare = r'''
            var directory = transport.equals("tcp") ? ServiceStaticDirectory.load(id, settings)
                    : Map.<String, List<ServiceStaticDirectory.Endpoint>>of();
            String member = transport.equals("tcp") ? ServiceStaticDirectory.member(id, settings) : "";''';

const _routeFixedConstructor = r'''
        Route(final String id, final String source, final String target, final String transport, final String method,
                final String path, final int port, final int timeoutMillis, final String operation,
                final String outboundField, final String inboundField, final String listenAddress, final String destination) {
            this(id, source, target, transport, method, path, port, timeoutMillis, operation, outboundField, inboundField,
                    listenAddress, destination, "");
        }''';

const _replicaRoutePrepare = r'''
                var advertised = directory.getOrDefault(specRoute.id(), List.of());@WEIGHT_FILTER@
                var selected = @PRIMARY@;''';

const _replicaBind = r''', advertised.size() < 2 ? null : new ReplicaRoutes(advertised.stream()
                            .map(endpoint -> specRoute.atEndpoint(settings, endpoint.port(), endpoint.member())).toList())''';

const _replicaBinding = r''', ReplicaRoutes replicas) {
        Binding(final Route route, final ServiceDirectProof proof) { this(route, proof, null); }
        Route select() { return replicas == null ? route : replicas.next(); }
    }
    private static final class ReplicaRoutes {
        private final List<Route> routes;
        private final java.util.concurrent.atomic.AtomicInteger cursor = new java.util.concurrent.atomic.AtomicInteger();@WEIGHT_FIELD@
        ReplicaRoutes(final List<Route> routes) { this.routes = routes;@WEIGHT_INIT@ }
        Route next() {@WEIGHT_SELECT@
            return routes.get(cursor.getAndUpdate(index -> index + 1 == routes.size() ? 0 : index + 1));
        }
    }''';

const _replicaWeightField = '\n        private final ServiceReplicaWeights weights;';

const _replicaWeightInit = r'''
            final String target = routes.getFirst().target();
            weights = ServiceReplicaWeights.configured(target)
                    ? new ServiceReplicaWeights(target, routes.stream().map(Route::member).toList()) : null;
       ''';

const _replicaWeightSelect = r'''
            if (weights != null) return routes.get(weights.next((1 << routes.size()) - 1));''';

const _weightedPrimary = r'''advertised.stream().max(java.util.Comparator.comparingInt(endpoint ->
                        ServiceReplicaWeights.weight(specRoute.target(), endpoint.member()))).orElse(null)''';

const _replicaWeightFilter = r'''
                if (ServiceReplicaWeights.configured(specRoute.target())) {
                    advertised = advertised.stream().filter(endpoint ->
                            ServiceReplicaWeights.weight(specRoute.target(), endpoint.member()) > 0).toList();
                }''';

const _nacosRoute = r'''
        Route discovered(final int port, final String incarnation) {
            return new Route(id, source, target, transport, method, path, port, timeoutMillis, operation,
                    outboundField, inboundField, listenAddress, destination, incarnation);
        }''';

const _nacosPrepare = r''') throws IOException {
        return prepare(active, settings, credentials, Map.of());
    }

    static Map<PeerKey, Prepared> prepare(final List<ServiceSpec> active, final ServiceSettings settings,
            final Map<String, ServiceCredentials> credentials, final Map<String, ServiceProcesses.Startup> startups''';

const _nacosReceiver = r'''
                    var startup = startups.get(id);
                    if (startup != null && @DIRECTORY_RECEIVER@) {
                        route = route.discovered(route.port(), @DIRECTORY_RECEIVER_IDENTITY@);
                    }''';

const _nacosConstructor = r''') {
        this(prepared, executions, calls, null@EXTRA_NULL@);
    }

    ServiceDirectRuntime(final Map<PeerKey, Prepared> prepared, final Map<String, ZeroRuntimeExecutors> executions,
            final ServiceCallRuntime calls@DIRECTORY_CONSTRUCTOR_PARAMETERS@) {@DIRECTORY_CONSTRUCTOR_FIELDS@''';

const _nacosCall = r'''
        if (directory != null && ServiceNacosDirectDirectory.uses(route.id())) {
            java.util.function.LongSupplier remaining = () ->
                    Math.min(parent.remainingNanos(), cap - (System.nanoTime() - started));
            var actual = @DIRECT_SUBMIT@() -> {
                if (remaining.getAsLong() <= 0) throw ZeroException.of(RpcErrorCode.REQUEST_TIMEOUT);
                Route endpoint = directory.resolve(route);
                return source.endpoint.send(endpoint, binding.proof(), subject, body, remaining, parent.traceId(), traceParent);
            });
            return observeLookup(source, actual, remaining);
        }''';

const _leaseCall = r'''
        if (leaseDirectory != null && ServiceLeaseDirectory.uses(route.id())) {
            java.util.function.LongSupplier remaining = () ->
                    Math.min(parent.remainingNanos(), cap - (System.nanoTime() - started));
            var actual = @DIRECT_SUBMIT@() -> {
                if (remaining.getAsLong() <= 0) throw ZeroException.of(RpcErrorCode.REQUEST_TIMEOUT);
                return leaseDirectory.resolve(route, remaining).thenCompose(endpoint ->
                        source.endpoint.send(endpoint, binding.proof(), subject, body, remaining, parent.traceId(), traceParent));
            });
            return observeLookup(source, actual, remaining);
        }''';

const _nacosObservation = r'''
    private static CompletionStage<JsonObject> observeLookup(final Peer source, final CompletionStage<JsonObject> actual,
            final java.util.function.LongSupplier remaining) {
        long budget = remaining.getAsLong();
        if (budget <= 0) return CompletableFuture.failedStage(ZeroException.of(RpcErrorCode.REQUEST_TIMEOUT));
        var observed = new CompletableFuture<JsonObject>();
        final java.util.concurrent.ScheduledFuture<?> timeout;
        try {
            timeout = source.execution.scheduledExecutor("direct-directory-deadline").schedule(
                    () -> observed.completeExceptionally(ZeroException.of(RpcErrorCode.REQUEST_TIMEOUT)), budget, TimeUnit.NANOSECONDS);
        } catch (java.util.concurrent.RejectedExecutionException | IllegalStateException closed) {
            return CompletableFuture.failedStage(ZeroException.of(RpcErrorCode.CLOSED));
        }
        actual.whenComplete((value, failure) -> {
            timeout.cancel(false);
            if (failure == null) observed.complete(value);
            else observed.completeExceptionally(failure);
        });
        return observed.minimalCompletionStage();
    }
''';

const _keySeparation = r'''
    boolean sameKey(final ServiceDirectProof other) {
        var now = Instant.now();
        String correlation = UUID.randomUUID().toString();
        var context = new SecurityContext("directory-key-check", now, now.plusSeconds(1), "lease-directory",
                ServiceDirectRuntime.HOST, ServiceDirectRuntime.HOST, correlation, correlation, Set.of(), Map.of());
        return other.signer.verify(SecurityMetadataAssertion.signed(context, "lease-key-check", signer));
    }''';

const _governedSubmit = r'''
        CompletionStage<JsonObject> submit(final String link,
                final java.util.function.Supplier<CompletionStage<JsonObject>> action) {
            var policy = governance.get(link);
            return policy == null ? outboundWork.submit(action) : policy.submit(() -> outboundWork.submit(action));
        }
''';

const _readRetryCall = r'''
        var retry = source.readRetries.owner(route.id());
        if (retry != null) {
            java.util.function.LongSupplier remaining = () ->
                    Math.min(parent.remainingNanos(), cap - (System.nanoTime() - started));
            return @DIRECT_SUBMIT@() -> ServiceTcpReadRetries.execute(retry, route, parent, remaining, attempt -> {
                if (source.stopped) return CompletableFuture.failedStage(ZeroException.of(RpcErrorCode.CLOSED));
                return source.endpoint.send(@OUTBOUND_ROUTE@, binding.proof(), subject, body, attempt,
                        parent.traceId(), traceParent);
            }));
        }''';

const _runtime = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.http.HttpRequest;
import group.zn.zero.net.http.HttpResponse;
import group.zn.zero.rpc.RpcWorkScope;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.runtime.bootstrap.CloseSequence;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import group.zn.zero.security.SecurityContextBridge;
import java.io.IOException;
import java.time.Instant;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.PriorityQueue;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.TimeUnit;

/** 有向调用。HTTP 与 gRPC 共用身份、期限、配置和实际执行边界。 @author zn */
final class ServiceDirectRuntime implements AutoCloseable {
    static final String HOST = "127.0.0.1";
    record Route(String id, String source, String target, String transport, String method, String path,
            int port, int timeoutMillis, String operation, String outboundField, String inboundField,
            String listenAddress, String destination@ROUTE_MEMBER@) {
        Route(final String id, final String source, final String target, final String transport, final String method,
                final String path, final int port, final int timeoutMillis, final String operation,
                final String outboundField, final String inboundField) {
            this(id, source, target, transport, method, path, port, timeoutMillis, operation, outboundField, inboundField, HOST, HOST);
        }@ROUTE_FIXED_CONSTRUCTOR@
        String key() { return method + " " + path; }
        String endpointPrefix() { return target + "." + @LISTENER_KIND@; }
        Route atEndpoint(final ServiceSettings settings@DIRECTORY_PORT_PARAMETER@) {
            String prefix = endpointPrefix() + ".";
            return new Route(id, source, target, transport, method, path, @SETTINGS_PORT@, timeoutMillis,
                    operation, outboundField, inboundField, encrypted() ? settings.text(prefix + "listenAddress") : HOST,
                    encrypted() ? settings.text(prefix + "destination").toLowerCase(java.util.Locale.ROOT) : HOST@ROUTE_MEMBER_VALUE@);
        }
        boolean encrypted() { return transport.equals("https") || transport.equals("grpcTls"); }
        boolean grpcFamily() { return transport.equals("grpc") || transport.equals("grpcTls"); }
        boolean bodyless() { return !grpcFamily() && method.equals("GET"); }
@NACOS_ROUTE@    }
    private static final List<Route> ROUTES = List.of(
            @ROUTES@);

    /** 目标与协议相同的多条入站路由共用一个监听，出站配置不占本进程端口。 */
    static void reserveListeners(final List<ServiceSpec> services, final ServiceEndpoints.ListenerBindings listeners) {
        var targets = new java.util.HashSet<String>();
        for (var service : services) if (service.remote()) targets.add(service.id());
        var bound = new java.util.HashSet<String>();
        for (var route : ROUTES) {
            String prefix = route.endpointPrefix();
            if (!targets.contains(route.target()) || !bound.add(prefix)) continue;
            if (route.encrypted()) listeners.configured(prefix, ".listenAddress");
            else listeners.fixed(prefix, HOST);
        }
    }
    record Binding(Route route, ServiceDirectProof proof@REPLICA_BINDING@
    record PeerKey(String service, String transport) { }
    record Prepared(Map<String, Binding> outbound, Map<String, Binding> inbound, Set<String> subjects,
            int maxWork, int maxConnections, int requestMillis, int closeMillis@TLS_FIELD@@WEBSOCKET_FIELDS@) { }

    private final Map<PeerKey, Peer> peers;
    private final CloseSequence closing;@NACOS_FIELD@

    static Map<PeerKey, Prepared> prepare(final List<ServiceSpec> active, final ServiceSettings settings,
            final Map<String, ServiceCredentials> credentials@NACOS_PREPARE@) throws IOException {
        var result = new LinkedHashMap<PeerKey, Prepared>();
        for (var spec : active) {
            for (String transport : List.of(@TRANSPORTS@)) prepare(result, spec.id(), transport, settings, credentials@NACOS_PREPARE_PASS@);
        }
        return result;
    }

    private static void prepare(final Map<PeerKey, Prepared> result, final String id, final String transport,
            final ServiceSettings settings, final Map<String, ServiceCredentials> credentials@NACOS_PREPARE_PARAM@) throws IOException {
            var outbound = new LinkedHashMap<String, Binding>();
            var inbound = new LinkedHashMap<String, Binding>();@DIRECTORY_PREPARE@
            for (var specRoute : ROUTES) {
                if (!transport.equals(specRoute.transport()) ||
                        (!id.equals(specRoute.source()) && !id.equals(specRoute.target()))) continue;@REPLICA_ROUTE_PREPARE@
                var route = specRoute.atEndpoint(settings@DIRECTORY_PORT_ARGUMENT@);
                if (id.equals(route.source())) {
                    outbound.put(route.id(), new Binding(route, ServiceDirectProof.load(settings, id + "." + route.outboundField())@REPLICA_BIND@));
                }
                if (id.equals(route.target())) {@NACOS_RECEIVER@
                    inbound.put(route.key(), new Binding(route, ServiceDirectProof.load(settings, id + "." + route.inboundField())));
                }
            }
            if (outbound.isEmpty() && inbound.isEmpty()) return;
            String prefix = id + ".runtime.network.";
            result.put(new PeerKey(id, transport), new Prepared(Map.copyOf(outbound), Map.copyOf(inbound), credentials.get(id).subjects(),
                    settings.number(prefix + "maxInflight"), settings.number(prefix + "maxConnections"),
                    settings.number(prefix + "totalRequestTimeoutMillis"), settings.number(prefix + "closeMillis")@TLS_PREPARE@@WEBSOCKET_PREPARE@));
    }

    ServiceDirectRuntime(final Map<PeerKey, Prepared> prepared, final Map<String, ZeroRuntimeExecutors> executions,
            final ServiceCallRuntime calls@NACOS_CONSTRUCTOR@
        var created = new LinkedHashMap<PeerKey, Peer>();
        prepared.forEach((key, config) -> created.put(key, new Peer(key.transport(), config, executions.get(key.service()), calls)));
        peers = created;
        closing = new CloseSequence(new ArrayList<>(peers.values()).reversed().stream()
                .map(peer -> CloseSequence.once(peer::close)).toArray(CloseSequence.Action[]::new));
    }

    void start() { peers.values().forEach(Peer::start); }
    void stop() { peers.values().forEach(Peer::stop); }
    int port(final String service, final String transport) {
        var peer = peers.get(new PeerKey(service, transport));
        return peer == null || peer.endpoint == null || peer.stopped ? -1 : peer.endpoint.port();
    }
    void await(final String service, final long deadline) {
        for (var entry : peers.entrySet()) if (entry.getKey().service().equals(service)) entry.getValue().await(deadline);
    }
    @Override public void close() { stop(); closing.close(); }

    CompletionStage<JsonObject> call(final ServiceCallRuntime.Link link, final String subject,
            final JsonObject body, final ServiceCallContext parent, final String traceParent) {
        var source = peers.get(new PeerKey(link.source(), link.directTransport()));
        var binding = source == null ? null : source.config.outbound().get(link.id());
        if (binding == null || source.stopped) return CompletableFuture.failedStage(ZeroException.of(RpcErrorCode.CLOSED));
        var route = binding.route();
        if (route.bodyless() && body.size() != 1) {
            return CompletableFuture.failedStage(ZeroException.of(RpcErrorCode.INVALID_REQUEST));
        }
        long started = System.nanoTime();
        long cap = TimeUnit.MILLISECONDS.toNanos(route.timeoutMillis());@NACOS_CALL@@DIRECT_READ_RETRY@
        return @DIRECT_SUBMIT@() -> source.endpoint.send(@OUTBOUND_ROUTE@, binding.proof(), subject, body,
                () -> Math.min(parent.remainingNanos(), cap - (System.nanoTime() - started)),
                parent.traceId(), traceParent));
    }

@NACOS_OBSERVATION@    private static final class Peer implements AutoCloseable {
        private final Prepared config;
        private final String transport;
        private final ZeroRuntimeExecutors execution;
        private final ServiceCallRuntime calls;
        private final RpcWorkScope inboundWork;
        private final RpcWorkScope outboundWork;@GOVERNANCE_FIELD@@READ_RETRY_FIELD@
        private final ReplayWindow replay;
        private volatile ServiceDirectEndpoint endpoint;
        private volatile boolean stopped;
        private CompletionStage<Void> transportDrain = CompletableFuture.completedStage(null);

        Peer(final String transport, final Prepared config, final ZeroRuntimeExecutors execution, final ServiceCallRuntime calls) {
            this.transport = transport;
            this.config = config;
            this.execution = execution;
            this.calls = calls;
            var executor = execution.remoteIoExecutor();
            inboundWork = new RpcWorkScope(executor, config.maxWork());
            outboundWork = new RpcWorkScope(executor, config.maxWork());@GOVERNANCE_INIT@@READ_RETRY_INIT@
            replay = new ReplayWindow(Math.min(65536, Math.max(256, config.maxWork() * 32)));
        }
@GOVERNANCE_SUBMIT@        void start() {
            endpoint = switch (transport) {
                @FACTORIES@
                default -> throw new IllegalStateException("direct transport not assembled");
            };
            endpoint.start(this::handle);
        }
        CompletionStage<HttpResponse> handle(final HttpRequest request) {
            if (stopped) return reject(503);
            var binding = config.inbound().get(request.method() + " " + request.uri());
            if (binding == null) return reject(404);
            long received = System.nanoTime();
            return inboundWork.submit(() -> accept(binding, request, received))
                    .exceptionally(failure -> failure(503));
        }

        private CompletionStage<HttpResponse> accept(final Binding binding, final HttpRequest request, final long received) {
            var route = binding.route();
            var proof = binding.proof();
            var assertion = ServiceDirectProof.header(request.headers(), ServiceDirectProof.HEADER);
            byte[] payload = request.body();
            if (assertion == null) return reject(401);
            if (route.bodyless() ? payload.length != 0
                    : !"application/json".equals(ServiceDirectProof.header(request.headers(), "content-type"))) return reject(400);
            final ServiceDirectProof.Message message;
            final group.zn.zero.security.SecurityMetadataSnapshot snapshot;
            try {
                snapshot = ServiceDirectProof.snapshot(assertion);
                message = ServiceDirectProof.message(snapshot, ServiceDirectProof.header(request.headers(), "traceparent"), payload);
            } catch (IllegalArgumentException invalid) { return reject(401); }
            long wallMillis = message.deadline().toEpochMilli() - System.currentTimeMillis();
            if (wallMillis <= 0) return reject(408);
            if (wallMillis > route.timeoutMillis()) return reject(401);
            long serviceDeadline = Math.min(received + TimeUnit.MILLISECONDS.toNanos(config.requestMillis()),
                    System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(wallMillis));
            String nativeDeadline = route.grpcFamily()@FRAME_DEADLINE@
                    ? ServiceDirectProof.header(request.headers(), "x-zero-local-deadline") : null;
            long deadline = nativeDeadline == null ? serviceDeadline : Math.min(serviceDeadline, Long.parseLong(nativeDeadline));
            return proof.verify(route, false, message, snapshot).thenCompose(identity -> {
                if (identity == null || !config.subjects().contains(identity.subject())) return reject(403);
                if (deadline - System.nanoTime() <= 0) return reject(408);
                var body = route.bodyless() ? new JsonObject() : ServiceDirectProof.decode(payload);
                if (route.bodyless()) body.addProperty("operation", route.operation());
                if (!route.operation().equals(ServiceJson.string(body, "operation"))) return reject(400);
                int refusal = replay.claim(route.id(), message);
                if (refusal != 0) return reject(refusal);
                return SecurityContextBridge.with(identity, () -> calls.receive(route.id(), identity.subject(), body,
                        () -> deadline - System.nanoTime(), message.traceId()@TRACE_RECEIVE@))
                        .handle((value, failure) -> {
                            if (deadline - System.nanoTime() <= 0 || !message.deadline().isAfter(Instant.now())) return failure(408);
                            if (failure != null) return failure(500);
                            return proof.response(route, identity.subject(), message, value);
                        });
            }).exceptionally(failure -> failure(400));
        }
        synchronized void stop() {
            if (stopped) return;
            stopped = true;
            inboundWork.stop();
            outboundWork.stop();@READ_RETRY_STOP@
            if (endpoint != null) transportDrain = endpoint.stop();
        }
        void await(final long deadline) {
            try {
                CompletableFuture.allOf(inboundWork.stop().toCompletableFuture(),
                        outboundWork.stop().toCompletableFuture(), transportDrain.toCompletableFuture())
                        .get(Math.max(0, deadline - System.nanoTime()), TimeUnit.NANOSECONDS);
            } catch (InterruptedException failure) {
                Thread.currentThread().interrupt();
                throw new IllegalStateException("direct call drain interrupted", failure);
            } catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException failure) {
                throw new IllegalStateException("direct call drain failed", failure);
            }
        }
        @Override public void close() { if (endpoint != null) endpoint.close(); }
    }

    private static CompletionStage<HttpResponse> reject(final int status) {
        return CompletableFuture.completedStage(failure(status));
    }
    private static HttpResponse failure(final int status) { return HttpResponse.text(status, "direct call rejected"); }

    /** 仅占用已验签请求的有界窗口；满时拒绝新请求，不驱逐有效的旧断言。 */
    private static final class ReplayWindow {
        private record Claim(String key, long expiry) { }
        private final Set<String> claimed = new HashSet<>();
        private final PriorityQueue<Claim> expiries =
                new PriorityQueue<>(java.util.Comparator.comparingLong(Claim::expiry));
        private final int maximum;
        ReplayWindow(final int maximum) { this.maximum = maximum; }
        synchronized int claim(final String route, final ServiceDirectProof.Message message) {
            long now = System.currentTimeMillis();
            while (!expiries.isEmpty() && expiries.peek().expiry() <= now) claimed.remove(expiries.remove().key());
            long expires = message.deadline().toEpochMilli();
            if (expires <= now) return 408;
            String key = route + ":" + message.correlation();
            if (claimed.contains(key)) return 409;
            if (claimed.size() == maximum) return 503;
            claimed.add(key);
            expiries.add(new Claim(key, expires));
            return 0;
        }
    }
}
''';

const _proof = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.http.HttpResponse;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.rpc.security.RpcRequestAssertion;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityMetadataAssertion;
import group.zn.zero.security.SecurityMetadataHttpCodec;
import group.zn.zero.security.SecurityMetadataSnapshot;
import group.zn.zero.security.SecurityMetadataVerifier;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CompletionStage;
import java.util.function.LongSupplier;

/** 同一签名器分别绑定直连请求及成功响应，校验完整路由、身份、关联、期限和载荷。 @author zn */
final class ServiceDirectProof {
    static final String HEADER = "X-Zero-Direct-Assertion";
    private static final String NAMESPACE = "@NAMESPACE@";
    record Message(String correlation, String traceId, String traceParent, Instant deadline, byte[] body) {
        Message withBody(final byte[] value) { return new Message(correlation, traceId, traceParent, deadline, value); }
    }
    private final SecurityMetadataAssertion signer;
    private final SecurityMetadataVerifier verifier;

    private ServiceDirectProof(final byte[] key) {
        signer = SecurityMetadataAssertion.digest(key);
        verifier = SecurityMetadataAssertion.verifier(signer);
    }@KEY_SEPARATION@
    static ServiceDirectProof load(final ServiceSettings settings, final String key) throws IOException {
        byte[] material = null;
        try {
            var path = Path.of(settings.text(key));
            if (!path.isAbsolute() || !Files.isRegularFile(path)) throw new IOException();
            try (var input = Files.newInputStream(path)) {
                material = ServiceSettings.readExternalInput(input, 32, "invalid HTTP key size");
            }
            if (material.length != 32) throw new IOException();
            return new ServiceDirectProof(material);
        } catch (IOException | IllegalArgumentException failure) {
            throw new IOException("direct link requires a protected 32-byte key file for " + key);
        } finally {
            if (material != null) java.util.Arrays.fill(material, (byte) 0);
        }
    }
    String sign(final ServiceDirectRuntime.Route route, final boolean response, final String subject, final Message message) {
        String host = route.encrypted()
                ? "service:" + (response ? route.target() : route.source()) : ServiceDirectRuntime.HOST;
        var context = new SecurityContext(subject, Instant.now(), message.deadline(), route.transport(), host, host,
                message.traceId(), message.correlation(), Set.of(permission(route)), Map.of());
        var signed = RpcRequestAssertion.sign(envelope(route, response, message, null), context, signer);
        return SecurityMetadataHttpCodec.encode(signed.securityMetadata());
    }
    CompletionStage<SecurityContext> verify(final ServiceDirectRuntime.Route route, final boolean response,
            final Message message, final SecurityMetadataSnapshot snapshot) {
        return RpcRequestAssertion.verify(envelope(route, response, message, snapshot), verifier)
                .thenApply(identity -> identity != null && identity.allows(permission(route)) && route.transport().equals(identity.transport())
                        ? identity : null);
    }
    private static String permission(final ServiceDirectRuntime.Route route) { return route.transport() + "-call:" + route.id(); }

    private static RpcRequest envelope(final ServiceDirectRuntime.Route route, final boolean response,
            final Message message, final SecurityMetadataSnapshot proof) {
        return new RpcRequest(message.correlation(), NAMESPACE + "." + route.transport() + (response ? ".response" : ".request"),
                route.target(), route.id(), message.traceId(), message.deadline(), RpcMode.REQUEST_RESPONSE,
                route.key(), route.source(), route.operation() + ":" + route.port()
                        + (route.encrypted() ? ":" + route.destination() : "")@MEMBER_PROOF@, proof, message.body(), message.traceParent());
    }

    HttpResponse response(final ServiceDirectRuntime.Route route, final String subject, final Message request, final JsonObject body) {
        var message = request.withBody(encode(body));
        return new HttpResponse(200, Map.of("content-type", "application/json",
                HEADER, sign(route, true, subject, message), "cache-control", "no-store"), message.body());
    }
    static Message request(final ServiceDirectRuntime.Route route, final JsonObject body,
            final LongSupplier remaining, final String traceId, final String traceParent) {
        long budget = remaining.getAsLong();
        if (budget <= 0) throw ZeroException.of(RpcErrorCode.REQUEST_TIMEOUT);
        var deadline = Instant.now().plusNanos(budget).truncatedTo(ChronoUnit.MILLIS);
        requireRemaining(remaining, deadline);
        byte[] payload = route.bodyless() ? new byte[0] : encode(body);
        String correlation = UUID.randomUUID().toString();
        return new Message(correlation, traceId.isEmpty() ? correlation : traceId, traceParent, deadline, payload);
    }
    CompletionStage<JsonObject> verifiedResult(final ServiceDirectRuntime.Route route, final String subject,
            final Message request, final byte[] body, final String assertion, final LongSupplier remaining) {
        final SecurityMetadataSnapshot snapshot;
        try { snapshot = snapshot(assertion); }
        catch (IllegalArgumentException invalid) { throw ZeroException.of(RpcErrorCode.INVALID_REQUEST); }
        if (!request.deadline().equals(snapshot.expiresAt())) throw ZeroException.of(RpcErrorCode.INVALID_REQUEST);
        return verify(route, true, request.withBody(body), snapshot).thenApply(identity -> {
            if (identity == null || !subject.equals(identity.subject())) throw ZeroException.of(RpcErrorCode.INVALID_REQUEST);
            var result = decode(body);
            requireRemaining(remaining, request.deadline());
            return result;
        });
    }
    static void requireRemaining(final LongSupplier remaining, final Instant deadline) {
        if (remaining.getAsLong() <= 0 || !deadline.isAfter(Instant.now())) throw ZeroException.of(RpcErrorCode.REQUEST_TIMEOUT);
    }
    static Message message(final SecurityMetadataSnapshot snapshot, final String traceParent, final byte[] bytes) {
        if (!snapshot.correlationId().matches("[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}")) {
            throw new IllegalArgumentException("invalid HTTP correlation");
        }
        return new Message(snapshot.correlationId(), snapshot.traceId(), traceParent == null ? "" : traceParent,
                snapshot.expiresAt(), bytes);
    }
    static SecurityMetadataSnapshot snapshot(final String value) { return SecurityMetadataHttpCodec.decode(value); }
    static String header(final Map<String, String> headers, final String name) {
        for (var header : headers.entrySet()) if (header.getKey().equalsIgnoreCase(name)) return header.getValue();
        return null;
    }
    static byte[] encode(final JsonObject value) {
        if (value == null || ServiceJson.encodedBytes(value) > ServiceJson.TEXT_BYTES) {
            throw new IllegalArgumentException("HTTP JSON out of bounds");
        }
        return value.toString().getBytes(StandardCharsets.UTF_8);
    }
    static JsonObject decode(final byte[] value) {
        if (value.length > ServiceJson.TEXT_BYTES) throw new IllegalArgumentException("HTTP JSON out of bounds");
        try { return ServiceJson.parse(StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(value)).toString()); }
        catch (java.nio.charset.CharacterCodingException invalid) { throw new IllegalArgumentException("HTTP JSON requires valid UTF-8", invalid); }
    }
}
''';

const _endpoint = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.net.http.HttpRequestHandler;
import java.util.concurrent.CompletionStage;
import java.util.function.LongSupplier;

/** 借用服务执行器的有向传输入口。方法、载荷、权限及实际业务由共享直连层审查。 @author zn */
interface ServiceDirectEndpoint extends AutoCloseable {
    void start(HttpRequestHandler handler);
    int port();
    CompletionStage<Void> stop();
    CompletionStage<JsonObject> send(ServiceDirectRuntime.Route route, ServiceDirectProof proof, String subject,
            JsonObject body, LongSupplier remaining, String traceId, String traceParent);
    @Override void close();
}
''';

const _http = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.ServerOptions;
import group.zn.zero.net.http.HttpRequestHandler;
import group.zn.zero.net.netty.NettyHttpServer;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.runtime.bootstrap.CloseSequence;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import group.zn.zero.security.SecurityMetadataVerifier;
import java.io.ByteArrayOutputStream;
import java.net.ProxySelector;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.ByteBuffer;
import java.time.Duration;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Flow;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import java.util.function.LongSupplier;

/** 一个服务的 HTTP 或 HTTPS 客户端及监听，限制整个响应体。 @author zn */
final class ServiceHttpEndpoint implements ServiceDirectEndpoint {
    private final ServiceDirectRuntime.Prepared config;
    private final ZeroRuntimeExecutors execution;
    private final Map<String, HttpClient> clients = new LinkedHashMap<>();
    private ScheduledExecutorService timer;
    private NettyHttpServer server;
    private final Duration closeBudget;
    private final CloseSequence closing = new CloseSequence(
            CloseSequence.once(() -> { if (server != null) server.stop(); }),
            CloseSequence.once(this::closeClients));

    ServiceHttpEndpoint(final ServiceDirectRuntime.Prepared config, final ZeroRuntimeExecutors execution) {
        this.config = config;
        this.execution = execution;
        closeBudget = Duration.ofMillis(config.closeMillis());
    }

    @Override public void start(final HttpRequestHandler handler) {
        if (!config.outbound().isEmpty()) {
            timer = execution.scheduledExecutor("http-direct");
            for (var binding : config.outbound().values()) {
                var route = binding.route();
                clients.computeIfAbsent(clientKey(route), ignored -> client(route));
            }
        }
        if (config.inbound().isEmpty()) return;
        var listener = config.inbound().values().iterator().next().route();
        var options = ServerOptions.http(listener.listenAddress(), listener.port()).withIoThreads(1, 2)
                .withMaxFrameLength(ServiceJson.TEXT_BYTES).withHttpRequestTimeout(Duration.ofMillis(config.requestMillis()));
        server = new NettyHttpServer(options, handler, execution.remoteIoExecutor(),
                SecurityMetadataVerifier.failClosed(), null, Duration.ofSeconds(1), config.maxConnections(), config.closeMillis()@HTTP_SERVER_TLS@);
        ServiceEndpoints.startNettyListener(server, options, listener.endpointPrefix(),
                listener.encrypted() ? ".listenAddress" : null);
    }
    private static String clientKey(final ServiceDirectRuntime.Route route) {
        return route.encrypted() ? route.target() : "";
    }
    private HttpClient client(final ServiceDirectRuntime.Route route) {
        var builder = HttpClient.newBuilder().executor(execution.remoteIoExecutor())
                .proxy(ProxySelector.of(null)).followRedirects(HttpClient.Redirect.NEVER)
                .version(HttpClient.Version.HTTP_1_1);
        @HTTP_CLIENT_TLS@
        return builder.build();
    }
    @Override public int port() { return server == null ? -1 : server.boundPort(); }
    @Override public CompletionStage<Void> stop() {
        return server == null ? CompletableFuture.completedStage(null) : server.drainRequests();
    }

    @Override public CompletionStage<JsonObject> send(final ServiceDirectRuntime.Route route, final ServiceDirectProof proof,
            final String subject, final JsonObject body, final LongSupplier remaining, final String traceId,
            final String traceParent) {
        var message = ServiceDirectProof.request(route, body, remaining, traceId, traceParent);
        boolean get = route.bodyless();
        String host = route.destination().contains(":") ? "[" + route.destination() + "]" : route.destination();
        var uri = URI.create(route.transport() + "://" + host + ":" + route.port() + route.path());
        var request = HttpRequest.newBuilder(uri)
                .header(ServiceDirectProof.HEADER, proof.sign(route, false, subject, message))
                .method(route.method(), get ? HttpRequest.BodyPublishers.noBody() : HttpRequest.BodyPublishers.ofByteArray(message.body()));
        if (!get) request.header("content-type", "application/json");
        if (!traceParent.isEmpty()) request.header("traceparent", traceParent);
        long left = remaining.getAsLong();
        if (left <= 0) return CompletableFuture.failedStage(ZeroException.of(RpcErrorCode.REQUEST_TIMEOUT));
        var exchange = clients.get(clientKey(route)).sendAsync(request.timeout(Duration.ofNanos(left)).build(), ignored -> new BoundedBody());
        final java.util.concurrent.ScheduledFuture<?> timeout;
        try {
            timeout = timer.schedule(() -> exchange.cancel(true), Math.max(0, remaining.getAsLong()), TimeUnit.NANOSECONDS);
        } catch (RuntimeException | Error failure) {
            exchange.cancel(true);
            throw failure;
        }
        return exchange.handle((response, failure) -> {
            timeout.cancel(false);
            ServiceDirectProof.requireRemaining(remaining, message.deadline());
            if (failure != null) throw ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE);
            return response;
        }).thenCompose(response -> verify(route, proof, subject, message, response, remaining));
    }
    private static CompletionStage<JsonObject> verify(final ServiceDirectRuntime.Route route, final ServiceDirectProof proof,
            final String subject, final ServiceDirectProof.Message request, final HttpResponse<byte[]> response,
            final LongSupplier remaining) {
        var error = switch (response.statusCode()) {
            case 200 -> null;
            case 400, 401, 403, 409 -> RpcErrorCode.INVALID_REQUEST;
            case 404 -> RpcErrorCode.SERVICE_NOT_FOUND;
            case 408, 504 -> RpcErrorCode.REQUEST_TIMEOUT;
            case 503 -> RpcErrorCode.OVERLOADED;
            default -> RpcErrorCode.HANDLER_FAILED;
        };
        if (error != null) return CompletableFuture.failedStage(ZeroException.of(error));
        var assertions = response.headers().allValues(ServiceDirectProof.HEADER);
        if (assertions.size() != 1 || !response.headers().allValues("content-type").equals(List.of("application/json"))) {
            return CompletableFuture.failedStage(ZeroException.of(RpcErrorCode.INVALID_REQUEST));
        }
        return proof.verifiedResult(route, subject, request, response.body(), assertions.getFirst(), remaining);
    }
    @Override public void close() { closing.close(); }
    private void closeClients() {
        clients.values().forEach(HttpClient::shutdownNow);
        long end = System.nanoTime() + closeBudget.toNanos();
        try {
            for (var client : clients.values()) {
                if (!client.awaitTermination(Duration.ofNanos(Math.max(0, end - System.nanoTime())))) {
                    throw new IllegalStateException("HTTP direct client did not terminate");
                }
            }
        } catch (InterruptedException failure) {
            Thread.currentThread().interrupt();
            throw new IllegalStateException("HTTP direct client close interrupted", failure);
        }
    }

    private static final class BoundedBody implements HttpResponse.BodySubscriber<byte[]> {
        private final ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        private final CompletableFuture<byte[]> body = new CompletableFuture<>();
        private Flow.Subscription subscription;
        @Override public CompletionStage<byte[]> getBody() { return body; }
        @Override public void onSubscribe(final Flow.Subscription source) {
            subscription = source;
            source.request(1);
        }
        @Override public void onNext(final List<ByteBuffer> buffers) {
            for (var buffer : buffers) {
                if (buffer.remaining() > ServiceJson.TEXT_BYTES - bytes.size()) {
                    subscription.cancel();
                    body.completeExceptionally(ZeroException.of(RpcErrorCode.INVALID_REQUEST));
                    return;
                }
                byte[] part = new byte[buffer.remaining()];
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
