String serviceLeaseReplicaSelectionJava(bool weighted) => _selection
    .replaceAll('@WEIGHTS@', weighted ? _weights : '')
    .replaceAll('@WEIGHTED_PICK@', weighted ? _weightedPick : '');

const _weights = r'''
    private final java.util.concurrent.ConcurrentHashMap<String, ServiceReplicaWeights> weights =
            new java.util.concurrent.ConcurrentHashMap<>();''';

const _weightedPick = r'''
        if (ServiceReplicaWeights.configured(route.target())) {
            int mask = 0;
            for (int index = 0; index < spec.members().size(); index++) {
                if (endpoints.containsKey(spec.members().get(index))) mask |= 1 << index;
            }
            var strategy = weights.computeIfAbsent(route.id(), ignored -> new ServiceReplicaWeights(route.target(), spec.members()));
            int selected = strategy.next(mask);
            if (selected < 0) throw ZeroException.of(RpcErrorCode.SERVICE_NOT_FOUND);
            return spec.members().get(selected);
        }''';

const _selection = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.error.RpcErrorCode;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.concurrent.atomic.AtomicLong;

/** Selects a declared live lease member and binds its incarnation to the outgoing route. @author zn */
final class ServiceLeaseReplicaSelection {
    record Endpoint(String incarnation, int port) { }

    private final java.util.concurrent.ConcurrentHashMap<String, AtomicLong> sequences =
            new java.util.concurrent.ConcurrentHashMap<>();@WEIGHTS@

    ServiceDirectRuntime.Route select(final ServiceDirectRuntime.Route route, final ServiceLeaseProtocol.Spec spec,
            final JsonObject reply) {
        var endpoints = read(spec, reply);
        String member = choose(route, spec, endpoints);
        var endpoint = endpoints.get(member);
        return route.discovered(endpoint.port(), member + ":" + endpoint.incarnation());
    }

    static Map<String, Endpoint> read(final ServiceLeaseProtocol.Spec spec, final JsonObject reply) {
        ServiceLeaseProtocol.fields(reply, "status", "epoch", "version", "members");
        ServiceLeaseProtocol.token(reply, "epoch");
        ServiceJson.longValue(reply, "version", 1, Long.MAX_VALUE);
        var members = reply.get("members");
        if (!members.isJsonArray() || members.getAsJsonArray().isEmpty()
                || members.getAsJsonArray().size() > spec.members().size()) {
            throw ZeroException.of(RpcErrorCode.CONTRACT_INVALID);
        }
        var result = new HashMap<String, Endpoint>();
        var ports = new HashSet<Integer>();
        var incarnations = new HashSet<String>();
        for (var value : members.getAsJsonArray()) {
            if (!value.isJsonObject()) throw ZeroException.of(RpcErrorCode.CONTRACT_INVALID);
            var endpoint = value.getAsJsonObject();
            ServiceLeaseProtocol.fields(endpoint, "member", "incarnation", "port");
            String member = spec.validateMember(ServiceJson.string(endpoint, "member"));
            String incarnation = ServiceLeaseProtocol.token(endpoint, "incarnation");
            int port = (int) ServiceJson.longValue(endpoint, "port", 1, 65535);
            if (port == spec.port() || !ports.add(port) || !incarnations.add(incarnation)
                    || result.putIfAbsent(member, new Endpoint(incarnation, port)) != null) {
                throw ZeroException.of(RpcErrorCode.CONTRACT_INVALID);
            }
        }
        return Map.copyOf(result);
    }

    private String choose(final ServiceDirectRuntime.Route route, final ServiceLeaseProtocol.Spec spec,
            final Map<String, Endpoint> endpoints) {@WEIGHTED_PICK@
        var available = spec.members().stream().filter(endpoints::containsKey).toList();
        long next = sequences.computeIfAbsent(route.id(), ignored -> new AtomicLong()).getAndIncrement();
        return available.get(Math.floorMod(next, available.size()));
    }
}
''';
