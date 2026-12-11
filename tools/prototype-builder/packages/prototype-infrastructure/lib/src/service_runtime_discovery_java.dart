import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

import 'service_runtime_remote_java.dart' show serviceRemoteNamespace;
import 'service_container_addresses.dart';

String serviceDiscoveryGroup(String projectId) =>
    '${serviceRemoteNamespace(projectId)}.discovery';

String serviceDiscoveryGroupFor(ServiceAssemblyPlan plan, String projectId, String serviceId) =>
    plan.nacosPublications[serviceId]?.target.group ?? serviceDiscoveryGroup(projectId);

String serviceDiscoveryRuntimeJava(ServiceAssemblyPlan plan, String projectId, {ServiceContainerSettings? containers}) {
  final endpoints = [
    for (final service in plan.discoveryServices)
      for (final endpoint in plan.endpoints[service]!)
        if (const {'tcp', 'websocket'}.contains(endpoint.attributes['transport']))
          jsonEncode('$service.${endpoint.attributes['transport']}'),
  ];
  final publications = plan.nacosPublications;
  final targets = publications.entries.map((entry) {
    final target = entry.value.target;
    final local = containers?.resources[entry.value.nodeRef];
    final addresses = containerAddressExpression(target.serverAddr, local?.containerAddress(entry.value.nodeRef));
    return 'Map.entry(${jsonEncode(entry.key)}, new Target('
        '$addresses, ${jsonEncode(target.namespace)}, ${jsonEncode(target.group)}, ${target.tls}))';
  }).join(',\n            ');
  return _runtime
      .replaceAll('@GROUP@', jsonEncode(serviceDiscoveryGroup(projectId)))
      .replaceAll(
          '@SERVICES@', plan.discoveryServices.map(jsonEncode).join(', '))
      .replaceAll('@ENDPOINTS@', endpoints.join(', '))
      .replaceAll('@TARGETS@', publications.isEmpty ? '' : '''
    private static final Map<String, Target> TARGETS = Map.ofEntries(
            $targets);
    private record Target(String serverAddr, String namespace, String group, boolean tls) { }

''')
      .replaceAll('@CHECK_TARGET@', publications.isEmpty ? '' : '\n$_checkTarget')
      .replaceAll('@PREPARE_TARGET@', publications.isEmpty ? '' : 'var target = TARGETS.get(id);\n            ')
      .replaceAll('@LOAD_TARGET@', publications.isEmpty ? '' : ', target == null ? null : target.serverAddr(), target != null && target.tls()')
      .replaceAll('@GROUP_FOR@', publications.isEmpty ? 'GROUP' : 'groupFor(id)')
      .replaceAll('@GROUP_HELPER@', publications.isEmpty ? '' : _groupHelper)
      .replaceAll('@STREAM_ONLY@', plan.ingress.any((route) => route.transport == 'kcp')
          ? '.filter(prefix -> !prefix.endsWith(".kcp"))' : '')
      .replaceAll('@WEB_FILTER@', plan.ingress.any((route) => route.transport == 'http')
          ? '.filter(prefix -> !prefix.endsWith(".http"))' : '')
      .replaceAll('@RPC_METADATA@',
          plan.discoveredCallTargets.isEmpty ? '' : _rpcMetadata);
}

const _groupHelper = r'''
    private static String groupFor(final String id) {
        var target = TARGETS.get(id);
        return target == null || target.group() == null ? GROUP : target.group();
    }
''';

const _checkTarget = r'''
            if (target != null && !target.namespace().equals(material.namespace())) {
                throw new IllegalArgumentException("Nacos discovery material target does not match selected node for " + id);
            }''';

const _rpcMetadata = r'''
                if (endpoint.transport() == ServerType.TCP && ServiceDiscoveredRpcRoutes.isTarget(service.serviceId())) {
                    metadata = new LinkedHashMap<>(metadata);
                    metadata.put(ServiceDiscoveredRpcRoutes.MARKER_KEY, ServiceDiscoveredRpcRoutes.MARKER_VALUE);
                }
''';

const serviceDiscoveryDirectoryJava = r'''package group.zn.zero.prototype;

import group.zn.zero.discovery.ServiceInstance;
import group.zn.zero.net.ServerType;
import java.util.List;

/** 借用本工程已选接入目录。组合根负责发布与关闭。 @author zn */
@FunctionalInterface
public interface ServiceDiscoveryDirectory {
    /**
     * 查询已声明目标的健康且启用的地址，使用真实发现请求。
     * @param serviceId 设计中的目标服务 ID。
     * @param transport 目标服务选择的入口。
     * @return 当前快照，可能为空。地址不是调用权限或状态归属凭证。
     */
    List<ServiceInstance> lookup(String serviceId, ServerType transport);
}
''';

const _runtime = r'''package group.zn.zero.prototype;

import group.zn.zero.discovery.ServiceInstance;
import group.zn.zero.discovery.ServiceQuery;
import group.zn.zero.discovery.nacos.NacosDiscoveryAdapter;
import group.zn.zero.discovery.nacos.NacosDiscoveryMaterial;
import group.zn.zero.discovery.nacos.NacosDiscoverySettings;
import group.zn.zero.discovery.nacos.NacosDiscoveryTuning;
import group.zn.zero.net.ServerType;
import group.zn.zero.runtime.bootstrap.CloseSequence;
import java.net.InetAddress;
import java.net.UnknownHostException;
import java.nio.file.InvalidPathException;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/** 组合根独占发现客户端与已确认注册。仅使用固定工程分组及声明的入口。 */
final class ServiceDiscoveryRuntime implements AutoCloseable {
    private static final String GROUP = @GROUP@;
    private static final Set<String> SELECTED = Set.of(@SERVICES@);
    private static final Set<String> ENDPOINTS = Set.of(@ENDPOINTS@);
@TARGETS@    private final Map<String, NacosDiscoveryAdapter> clients = new LinkedHashMap<>();
    private final List<Registration> registrations = new ArrayList<>();
    private final List<Prepared> prepared;

    record Endpoint(String name, String host, ServerType transport, boolean tls) { }
    record Prepared(String serviceId, ServiceProcesses.Startup startup, NacosDiscoverySettings settings, List<Endpoint> endpoints) { }
    record Registration(NacosDiscoveryAdapter client, ServiceInstance instance) {
        void withdraw() { client.unregister(instance.serviceName(), instance.groupName(), instance.instanceId()); }
    }
@GROUP_HELPER@

    static List<Prepared> prepare(final List<ServiceSpec> active, final ServiceSettings settings,
            final Map<String, ServiceProcesses.Startup> startups) {
        var result = new ArrayList<Prepared>();
        for (var service : active) {
            String id = service.id();
            if (!SELECTED.contains(id)) continue;
            var endpoints = ServiceEndpoints.forService(id).stream()@STREAM_ONLY@@WEB_FILTER@.map(prefix -> new Endpoint(prefix,
                    discoveryHost(settings.text(prefix + ".host")), prefix.endsWith(".tcp") ? ServerType.TCP : ServerType.WEBSOCKET,
                    ServiceEndpoints.tls(prefix))).toList();
            var tuning = new NacosDiscoveryTuning(settings.number(id + ".runtime.discovery.requestTimeoutMillis"),
                    settings.number(id + ".runtime.discovery.notificationCapacity"));
            @PREPARE_TARGET@NacosDiscoverySettings material;
            try {
                material = NacosDiscoveryMaterial.load(Path.of(settings.text(id + ".discovery.credentialsFile")), @GROUP_FOR@, tuning, true@LOAD_TARGET@);
            } catch (InvalidPathException invalid) {
                throw new IllegalArgumentException("invalid external Nacos discovery material");
            }@CHECK_TARGET@
            result.add(new Prepared(id, startups.get(id), material, endpoints));
        }
        return List.copyOf(result);
    }

    ServiceDiscoveryRuntime(final List<Prepared> prepared) {
        this.prepared = prepared;
        try {
            for (var service : prepared) {
                var client = new NacosDiscoveryAdapter(service.settings());
                clients.put(service.serviceId(), client);
                client.start();
                client.probeConnection();
                client.lookup(new ServiceQuery(service.endpoints().getFirst().name(), service.settings().defaultGroupName(), List.of(), false, false));
            }
        } catch (RuntimeException | Error failure) {
            try { close(); } catch (RuntimeException | Error cleanup) { if (cleanup != failure) failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    ServiceDiscoveryDirectory forService(final String id) {
        var client = clients.get(id);
        if (client == null) return null;
        return (target, transport) -> {
            if (target == null || (transport != ServerType.TCP && transport != ServerType.WEBSOCKET)) {
                throw new IllegalArgumentException("endpoint is not selected for discovery");
            }
            String name = target + (transport == ServerType.TCP ? ".tcp" : ".websocket");
            if (!ENDPOINTS.contains(name)) throw new IllegalArgumentException("endpoint is not selected for discovery");
            return client.lookup(new ServiceQuery(name, @GROUP_FOR@, List.of(), true, false)).stream()
                    .filter(instance -> instance.enabled() && instance.port() > 0
                            && target.equals(instance.metadata().get("role"))
                            && transport.name().equals(instance.metadata().get("transport"))).toList();
        };
    }

    void publish(final Map<String, ServiceNetwork> networks) {
        for (var service : prepared) {
            var client = clients.get(service.serviceId());
            var network = networks.get(service.serviceId());
            for (var endpoint : service.endpoints()) {
                int port = network.port(endpoint.transport());
                if (port < 1) throw new IllegalStateException("discovery endpoint is not listening");
                var startup = service.startup();
                var metadata = Map.of("role", service.serviceId(), "process", startup.processId(), "startup", startup.incarnationId(),
                        "transport", endpoint.transport().name(), "tls", Boolean.toString(endpoint.tls()));@RPC_METADATA@
                var instance = new ServiceInstance(endpoint.name(), startup.incarnationId(), endpoint.host(), port,
                        service.settings().defaultGroupName(), service.settings().defaultClusterName(), true, true, true, 1, 1,
                        metadata);
                client.register(instance);
                registrations.add(new Registration(client, instance));
            }
        }
    }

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

    private static String discoveryHost(final String host) {
        byte[] address = ServiceEndpoints.numericAddressBytes(host);
        if (address != null) {
            try {
                var numeric = InetAddress.getByAddress(address);
                if (!numeric.isAnyLocalAddress()) return numeric.getHostAddress();
            } catch (UnknownHostException invalid) {
                throw new IllegalArgumentException("invalid discoverable endpoint address", invalid);
            }
        }
        throw new IllegalArgumentException("discovery requires a concrete numeric endpoint address");
    }
}
''';
