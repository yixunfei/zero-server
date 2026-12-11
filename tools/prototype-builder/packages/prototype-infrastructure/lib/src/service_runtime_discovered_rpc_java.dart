import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

import 'service_runtime_discovery_java.dart' show serviceDiscoveryGroup;

String serviceDiscoveredRpcRoutesJava(
    ServiceAssemblyPlan plan, String project) {
  final targets = plan.discoveredCallTargets.map((id) =>
      'Map.entry(${jsonEncode(id)}, ${jsonEncode(plan.processFor(id)!)})');
  return _routes
      .replaceAll('@GROUP@', jsonEncode(serviceDiscoveryGroup(project)))
      .replaceAll('@TARGETS@', targets.join(', '));
}

const _routes = r'''package group.zn.zero.prototype;

import group.zn.zero.net.ServerType;
import group.zn.zero.rpc.discovery.RoundRobinRpcSelector;
import group.zn.zero.rpc.discovery.RpcServiceInstance;
import group.zn.zero.rpc.discovery.RpcServiceQuery;
import group.zn.zero.rpc.discovery.RpcServiceSnapshot;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Objects;
import java.util.regex.Pattern;

/** Borrows current discovery. Topics are derived from the approved role and startup, never read from registry metadata. @author zn */
final class ServiceDiscoveredRpcRoutes {
    static final String MARKER_KEY = "rpcDelivery";
    static final String MARKER_VALUE = "instance-topic-v1";
    private static final String GROUP = @GROUP@;
    private static final Pattern STARTUP = Pattern.compile("[a-f0-9]{32}");
    private static final Map<String, String> TARGETS = Map.ofEntries(@TARGETS@);
    private final Map<String, Caller> callers;

    record Endpoint(String topic, String group) { }
    private record Caller(ServiceDiscoveryDirectory directory, RoundRobinRpcSelector selector) { }

    ServiceDiscoveredRpcRoutes(final ServiceDiscoveryRuntime discovery) {
        var assembled = new LinkedHashMap<String, Caller>();
        for (var link : ServiceCallRuntime.links()) {
            if (!link.discoverTarget() || assembled.containsKey(link.source())) continue;
            var directory = discovery.forService(link.source());
            if (directory != null) assembled.put(link.source(), new Caller(directory, new RoundRobinRpcSelector()));
        }
        callers = Map.copyOf(assembled);
    }

    static boolean isTarget(final String service) { return TARGETS.containsKey(service); }

    static Endpoint endpoint(final String service, final String startup) {
        if (!isTarget(service) || !STARTUP.matcher(startup).matches()) {
            throw new IllegalArgumentException("invalid discovered RPC startup");
        }
        String prefix = ServiceRemoteRuntime.serviceNamespace(service);
        return new Endpoint(prefix + ".instance." + startup + ".request", prefix + ".group.instance." + startup);
    }

    Endpoint select(final ServiceCallRuntime.Link link) {
        var caller = Objects.requireNonNull(callers.get(link.source()), "caller discovery not assembled");
        String target = link.target();
        String process = TARGETS.get(target);
        var query = RpcServiceQuery.of(target, 1).withTransport("kafka").withGroupName(GROUP);
        var candidates = new LinkedHashMap<String, RpcServiceInstance>();
        for (var instance : caller.directory().lookup(target, ServerType.TCP)) {
            var metadata = instance.metadata();
            String startup = metadata.get("startup");
            if (startup == null || !STARTUP.matcher(startup).matches() || !process.equals(metadata.get("process"))
                    || !MARKER_VALUE.equals(metadata.get(MARKER_KEY)) || !GROUP.equals(instance.groupName())) continue;
            var route = endpoint(target, startup);
            candidates.putIfAbsent(startup, new RpcServiceInstance(target, 1, startup, "kafka", route.topic(), route.group(),
                    instance.host(), instance.port(), instance.groupName(), instance.clusterName(), "default",
                    instance.healthy(), instance.enabled(), instance.weight(), Map.of()));
        }
        var selected = caller.selector().select(RpcServiceSnapshot.now(query, java.util.List.copyOf(candidates.values()))).instance();
        return new Endpoint(selected.requestTopic(), selected.consumerGroup());
    }
}
''';
