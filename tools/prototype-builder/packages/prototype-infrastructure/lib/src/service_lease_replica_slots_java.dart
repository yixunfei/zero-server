const serviceLeaseReplicaSlotsJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.TimeUnit;

/** One bounded lease per declared member. All accesses use the directory lock. @author zn */
final class ServiceLeaseReplicaSlots {
    private record Slot(String incarnation, int port, String token, long expires, long sequence) { }
    private record Retired(String incarnation, long until) { }

    private final ServiceLeaseProtocol.Spec spec;
    private final String epoch;
    private final Runnable changed;
    private final Map<String, Slot> slots = new HashMap<>();
    private final Map<String, Retired> retired = new HashMap<>();

    ServiceLeaseReplicaSlots(final ServiceLeaseProtocol.Spec spec, final String epoch, final Runnable changed) {
        this.spec = spec;
        this.epoch = epoch;
        this.changed = changed;
    }

    JsonObject snapshot() {
        var body = ServiceLeaseProtocol.result(slots.isEmpty() ? "absent" : "ready");
        if (slots.isEmpty()) return body;
        var members = new JsonArray();
        for (var member : spec.members()) {
            var slot = slots.get(member);
            if (slot == null) continue;
            var endpoint = new JsonObject();
            endpoint.addProperty("member", member);
            endpoint.addProperty("incarnation", slot.incarnation());
            endpoint.addProperty("port", Integer.toString(slot.port()));
            members.add(endpoint);
        }
        body.add("members", members);
        return body;
    }

    JsonObject register(final JsonObject body, final long now) {
        ServiceLeaseProtocol.fields(body, "role", "action", "process", "member", "incarnation", "port");
        if (!spec.process().equals(ServiceJson.string(body, "process"))) throw new IllegalArgumentException("invalid process");
        String member = member(body);
        String incarnation = ServiceLeaseProtocol.token(body, "incarnation");
        int port = (int) ServiceJson.longValue(body, "port", 1, 65535);
        if (port == spec.port()) throw new IllegalArgumentException("directory port is not a receiver");
        var active = slots.get(member);
        if (active != null) {
            return active.incarnation().equals(incarnation) && active.port() == port
                    ? lease(active) : ServiceLeaseProtocol.result("occupied");
        }
        if (slots.values().stream().anyMatch(slot -> slot.port() == port || slot.incarnation().equals(incarnation))) {
            return ServiceLeaseProtocol.result("occupied");
        }
        var previous = retired.get(member);
        if (previous != null && previous.incarnation().equals(incarnation) && previous.until() - now > 0) {
            return ServiceLeaseProtocol.result("stale");
        }
        var acquired = new Slot(incarnation, port, ServiceLeaseProtocol.identity(), deadline(now), 0);
        slots.put(member, acquired);
        changed.run();
        return lease(acquired);
    }

    JsonObject renew(final JsonObject body, final long now) {
        ServiceLeaseProtocol.fields(body, "role", "action", "member", "epoch", "incarnation", "lease", "sequence");
        String member = member(body);
        var slot = slots.get(member);
        if (!matches(body, slot)) return ServiceLeaseProtocol.result("stale");
        long sequence = ServiceJson.longValue(body, "sequence", 1, Long.MAX_VALUE);
        if (sequence == slot.sequence()) return lease(slot);
        if (sequence - 1 != slot.sequence()) return ServiceLeaseProtocol.result("stale");
        var renewed = new Slot(slot.incarnation(), slot.port(), slot.token(), deadline(now), sequence);
        slots.put(member, renewed);
        return lease(renewed);
    }

    JsonObject withdraw(final JsonObject body, final long now) {
        ServiceLeaseProtocol.fields(body, "role", "action", "member", "epoch", "incarnation", "lease");
        String member = member(body);
        var slot = slots.get(member);
        if (!matches(body, slot)) return ServiceLeaseProtocol.result("stale");
        retire(member, slot, now);
        slots.remove(member);
        changed.run();
        return ServiceLeaseProtocol.result("withdrawn");
    }

    void expire(final long now) {
        boolean expired = slots.entrySet().removeIf(entry -> {
            var slot = entry.getValue();
            if (slot.expires() - now > 0) return false;
            retire(entry.getKey(), slot, now);
            return true;
        });
        if (expired) changed.run();
    }

    private String member(final JsonObject body) { return spec.validateMember(ServiceJson.string(body, "member")); }

    private boolean matches(final JsonObject body, final Slot slot) {
        String currentEpoch = ServiceLeaseProtocol.token(body, "epoch");
        String incarnation = ServiceLeaseProtocol.token(body, "incarnation");
        String token = ServiceLeaseProtocol.token(body, "lease");
        return slot != null && epoch.equals(currentEpoch) && slot.incarnation().equals(incarnation) && slot.token().equals(token);
    }

    private JsonObject lease(final Slot slot) {
        var body = ServiceLeaseProtocol.result("leased");
        body.addProperty("epoch", epoch);
        body.addProperty("lease", slot.token());
        body.addProperty("sequence", Long.toString(slot.sequence()));
        return body;
    }

    private void retire(final String member, final Slot slot, final long now) {
        retired.put(member, new Retired(slot.incarnation(), now + TimeUnit.MILLISECONDS.toNanos(spec.timeoutMillis())));
    }

    private long deadline(final long now) { return now + TimeUnit.MILLISECONDS.toNanos(spec.leaseMillis()); }
}
''';
