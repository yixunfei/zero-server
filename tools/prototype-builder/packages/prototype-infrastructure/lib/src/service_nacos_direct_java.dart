import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

import 'service_runtime_remote_java.dart' show serviceRemoteNamespace;
import 'service_container_addresses.dart';

String serviceNacosDirectDirectoryJava(
    ServiceAssemblyPlan plan, String projectId, {ServiceContainerSettings? containers}) {
  final calls =
      plan.directCalls.where((call) => call.nacosDirectoryRef != null);
  final roles = [
    for (final entry in plan.nacosDirectDirectories.entries)
      'Map.entry(${jsonEncode(entry.key)}, new Spec('
          '${jsonEncode(entry.value.id)}, '
          '${jsonEncode(entry.value.target.group ?? '${serviceRemoteNamespace(projectId)}.tcp-directory.${serviceRemoteNamespace(entry.value.id)}')}, '
          '${containerAddressExpression(entry.value.target.serverAddr, containers?.resources[entry.value.id]?.containerAddress(entry.value.id))}, ${jsonEncode(entry.value.target.namespace)}, '
          '${entry.value.target.tls}, ${calls.any((call) => call.target == entry.key)}))',
  ].join(',\n            ');
  final routes = [
    for (final call in calls)
      'Map.entry(${jsonEncode(call.id)}, ${jsonEncode(plan.processFor(call.target))})',
  ].join(',\n            ');
  final replicas = plan.nacosReplicas.isNotEmpty;
  return _runtime
      .replaceAll('@ROLES@', roles)
      .replaceAll('@ROUTES@', routes)
      .replaceAll('@MEMBER_FIELD@', replicas ? ', String member' : '')
      .replaceAll('@MEMBER_VALUE@',
          replicas ? ', ServiceNacosReplicaSelection.member(id, settings)' : '')
      .replaceAll('@SELECTION@', replicas
          ? '\n    private final ServiceNacosReplicaSelection replicas = new ServiceNacosReplicaSelection();'
          : '')
      .replaceAll('@REPLICA_SELECTION@', replicas ? _replicaSelection : '')
      .replaceAll('@METADATA@', replicas
          ? 'metadata(service, spec, startup, prepared.member())'
          : 'Map.of("role", service, "process", startup.processId(), "startup", startup.incarnationId(), "node", spec.node())')
      .replaceAll('@METADATA_HELPER@', replicas ? _metadataHelper : '');
}

const _replicaSelection = r'''
        if (ServiceNacosReplicaSelection.selects(route.target())) {
            return replicas.select(route, () -> candidates.stream().filter(instance -> eligible(route, spec, instance)).iterator());
        }''';

const _metadataHelper = r'''
    private static Map<String, String> metadata(final String service, final Spec spec,
            final ServiceProcesses.Startup startup, final String member) {
        var metadata = new LinkedHashMap<String, String>();
        metadata.put("role", service);
        metadata.put("process", startup.processId());
        metadata.put("startup", startup.incarnationId());
        metadata.put("node", spec.node());
        if (!member.isEmpty()) metadata.put("member", member);
        return Map.copyOf(metadata);
    }
''';

const _runtime = r'''package group.zn.zero.prototype;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.discovery.ServiceInstance;
import group.zn.zero.discovery.ServiceQuery;
import group.zn.zero.discovery.nacos.NacosDiscoveryAdapter;
import group.zn.zero.discovery.nacos.NacosDiscoveryMaterial;
import group.zn.zero.discovery.nacos.NacosDiscoverySettings;
import group.zn.zero.discovery.nacos.NacosDiscoveryTuning;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.runtime.bootstrap.CloseSequence;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** 只为明确选中的直连关系管理目录客户端和临时发布。 @author zn */
final class ServiceNacosDirectDirectory implements AutoCloseable {
    private record Spec(String node, String group, String address, String namespace, boolean tls, boolean publish) { }
    private static final Map<String, Spec> ROLES = Map.ofEntries(
            @ROLES@);
    private static final Map<String, String> ROUTES = Map.ofEntries(
            @ROUTES@);
    record Prepared(String service, ServiceProcesses.Startup startup, NacosDiscoverySettings material@MEMBER_FIELD@) { }
    private record Registration(NacosDiscoveryAdapter client, ServiceInstance instance) {
        void withdraw() { client.unregister(instance.serviceName(), instance.groupName(), instance.instanceId()); }
    }

    private final List<Prepared> selected;
    private final Map<String, NacosDiscoveryAdapter> clients = new LinkedHashMap<>();
    private final List<Registration> registrations = new ArrayList<>();@SELECTION@

    static boolean uses(final String link) { return ROUTES.containsKey(link); }

    static List<Prepared> prepare(final List<ServiceSpec> active, final ServiceSettings settings,
            final Map<String, ServiceProcesses.Startup> startups) {
        var selected = new ArrayList<Prepared>();
        for (var service : active) {
            String id = service.id();
            var spec = ROLES.get(id);
            if (spec == null) continue;
            var tuning = new NacosDiscoveryTuning(settings.number(id + ".runtime.discovery.requestTimeoutMillis"),
                    settings.number(id + ".runtime.discovery.notificationCapacity"));
            NacosDiscoverySettings material;
            try {
                material = NacosDiscoveryMaterial.load(Path.of(settings.text(id + ".nacosDirect.credentialsFile")),
                        spec.group(), tuning, true, spec.address(), spec.tls());
            } catch (IllegalArgumentException failure) {
                throw new IllegalArgumentException("invalid direct directory material for " + id);
            }
            if (!spec.namespace().equals(material.namespace())) {
                throw new IllegalArgumentException("direct directory material does not match the selected node for " + id);
            }
            selected.add(new Prepared(id, startups.get(id), material@MEMBER_VALUE@));
        }
        return List.copyOf(selected);
    }

    ServiceNacosDirectDirectory(final List<Prepared> selected) {
        this.selected = selected;
        try {
            for (var prepared : selected) {
                var client = new NacosDiscoveryAdapter(prepared.material());
                clients.put(prepared.service(), client);
                client.start();
                client.probeConnection();
            }
        } catch (RuntimeException | Error failure) {
            try { close(); } catch (RuntimeException | Error cleanup) { if (cleanup != failure) failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    void publish(final ServiceDirectRuntime runtime) {
        for (var prepared : selected) {
            String service = prepared.service();
            var spec = ROLES.get(service);
            if (!spec.publish()) continue;
            int port = runtime.port(service, "tcp");
            if (port < 1) throw new IllegalStateException("direct discovery endpoint is not listening");
            var startup = prepared.startup();
            var instance = new ServiceInstance(endpoint(service), startup.incarnationId(), ServiceDirectRuntime.HOST, port,
                    spec.group(), prepared.material().defaultClusterName(), true, true, true, 1, 1,
                    @METADATA@);
            var client = clients.get(service);
            client.register(instance);
            registrations.add(new Registration(client, instance));
        }
    }

    ServiceDirectRuntime.Route resolve(final ServiceDirectRuntime.Route route) {
        var spec = ROLES.get(route.source());
        var client = clients.get(route.source());
        List<ServiceInstance> candidates;
        try {
            candidates = client.lookup(new ServiceQuery(endpoint(route.target()), spec.group(), List.of(), true, false));
        } catch (ZeroException unavailable) {
            throw ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE);
        }@REPLICA_SELECTION@
        var matches = candidates.stream().filter(instance -> eligible(route, spec, instance)).limit(2).toList();
        if (matches.isEmpty()) throw ZeroException.of(RpcErrorCode.SERVICE_NOT_FOUND);
        if (matches.size() > 1) throw ZeroException.of(RpcErrorCode.CONTRACT_INVALID);
        var selectedEndpoint = matches.getFirst();
        return route.discovered(selectedEndpoint.port(), selectedEndpoint.metadata().get("startup"));
    }

@METADATA_HELPER@    private static boolean eligible(final ServiceDirectRuntime.Route route, final Spec spec, final ServiceInstance instance) {
        var metadata = instance.metadata();
        String startup = metadata.get("startup");
        return instance.healthy() && instance.enabled() && instance.ephemeral() && instance.port() > 0
                && ServiceDirectRuntime.HOST.equals(instance.host()) && route.target().equals(metadata.get("role"))
                && ROUTES.get(route.id()).equals(metadata.get("process")) && spec.node().equals(metadata.get("node"))
                && startup != null && startup.matches("[0-9a-f]{32}");
    }

    private static String endpoint(final String service) { return service + ".tcpRpc"; }

    void withdraw() {
        var actions = registrations.reversed().stream().map(item -> CloseSequence.once(item::withdraw))
                .toArray(CloseSequence.Action[]::new);
        registrations.clear();
        new CloseSequence(actions).close();
    }

    @Override public void close() {
        var actions = new ArrayList<CloseSequence.Action>();
        actions.add(CloseSequence.once(this::withdraw));
        for (var client : new ArrayList<>(clients.values()).reversed()) actions.add(CloseSequence.once(client::stop));
        new CloseSequence(actions.toArray(CloseSequence.Action[]::new)).close();
    }
}
''';
