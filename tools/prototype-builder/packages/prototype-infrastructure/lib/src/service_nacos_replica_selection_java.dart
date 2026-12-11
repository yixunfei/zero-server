import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

String serviceNacosReplicaSelectionJava(Iterable<StatelessReplicaAssembly> groups) {
  final specs = [
    for (final replica in groups)
      'Map.entry(${jsonEncode(replica.service)}, '
          'new Group(${jsonEncode(replica.memberKey)}, '
          'List.of(${replica.group.members.map(jsonEncode).join(', ')})))',
  ].join(',\n            ');
  final weighted = groups.any((replica) => replica.group.memberWeights.isNotEmpty);
  return _selection.replaceAll('@GROUPS@', specs)
      .replaceAll('@WEIGHT_FIELD@', weighted ? _weightedField : '')
      .replaceAll('@SELECT@', weighted ? _weightedSelect : _roundRobinSelect);
}

String serviceNacosReplicaSelectionTestJava(ServiceAssemblyPlan plan) {
  final replica = plan.nacosReplicas.first;
  final call = plan.directCalls.firstWhere(
      (call) => call.target == replica.service && call.nacosDirectoryRef != null);
  var source = _test;
  if (replica.group.memberWeights.isNotEmpty) {
    final start = source.indexOf('    @Test void snapshotUsesDeclarationOrderAndLiveSubset()');
    final end = source.indexOf('    @Test void duplicateMemberPortAndIncarnationFailClosed()', start);
    source = source.replaceRange(start, end, _weightedSnapshotTest
        .replaceAll('@ALL_MEMBERS@', replica.group.members.map(jsonEncode).join(', '))
        .replaceAll('@ALL_WEIGHTS@', replica.group.members
            .map((member) => replica.group.memberWeights[member]).join(', ')));
  }
  return source
      .replaceAll('@LINK@', jsonEncode(call.id))
      .replaceAll('@SOURCE@', jsonEncode(call.source))
      .replaceAll('@TARGET@', jsonEncode(replica.service))
      .replaceAll('@MEMBER_A@', jsonEncode(replica.group.members.first))
      .replaceAll('@MEMBER_B@', jsonEncode(replica.group.members[1]))
      .replaceAll('@MEMBER_KEY@', jsonEncode(replica.memberKey));
}

const _test = r'''package group.zn.zero.prototype;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.discovery.ServiceInstance;
import group.zn.zero.rpc.error.RpcErrorCode;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

/** Snapshot ordering, ambiguity and local incarnation binding. @author zn */
class ServiceNacosReplicaSelectionTest {
    private static final String A = @MEMBER_A@, B = @MEMBER_B@;
    private static final String FIRST = "11111111111111111111111111111111";
    private static final String SECOND = "22222222222222222222222222222222";
    private static final ServiceDirectRuntime.Route ROUTE = new ServiceDirectRuntime.Route(
            @LINK@, @SOURCE@, @TARGET@, "tcp", "POST", "/probe", 0, 1000, "probe", "", "");

    @Test void snapshotUsesDeclarationOrderAndLiveSubset() {
        var routing = new ServiceNacosReplicaSelection();
        var first = instance(A, FIRST, 20001);
        var second = instance(B, SECOND, 20002);
        assertEquals(A + ":" + FIRST, routing.select(ROUTE, List.of(second, first)).member());
        assertEquals(20002, routing.select(ROUTE, List.of(second, first)).port());
        assertEquals(B + ":" + SECOND, routing.select(ROUTE, List.of(second)).member());
        assertEquals(RpcErrorCode.SERVICE_NOT_FOUND, assertThrows(ZeroException.class,
                () -> routing.select(ROUTE, List.of())).errorCode());
    }

    @Test void duplicateMemberPortAndIncarnationFailClosed() {
        var routing = new ServiceNacosReplicaSelection();
        var first = instance(A, FIRST, 20001);
        for (var conflict : List.of(instance(A, SECOND, 20002), instance(B, SECOND, 20001), instance(B, FIRST, 20002))) {
            assertEquals(RpcErrorCode.CONTRACT_INVALID, assertThrows(ZeroException.class,
                    () -> routing.select(ROUTE, List.of(first, conflict))).errorCode());
        }
        var valid = ServiceSettings.checked(Map.of(@MEMBER_KEY@, B));
        assertEquals(B + ":" + SECOND, ServiceNacosReplicaSelection.receiverIdentity(ROUTE.target(),
                new ServiceProcesses.Startup("test.process", SECOND), valid));
        var invalid = ServiceSettings.checked(Map.of(@MEMBER_KEY@, "invalid member"));
        assertThrows(IllegalArgumentException.class, () -> ServiceNacosReplicaSelection.member(ROUTE.target(), invalid));
    }

    private static ServiceInstance instance(final String member, final String startup, final int port) {
        return new ServiceInstance(ROUTE.target(), startup, "127.0.0.1", port, true,
                Map.of("member", member, "startup", startup));
    }
}
''';

const _weightedSnapshotTest = r'''
    @Test void snapshotUsesConfiguredWeightsAndOnlyLiveMembers() {
        var routing = new ServiceNacosReplicaSelection();
        var members = List.of(@ALL_MEMBERS@);
        var configured = List.of(@ALL_WEIGHTS@);
        var candidates = new java.util.ArrayList<ServiceInstance>();
        int[] observed = new int[members.size()];
        int cycle = 0;
        for (int index = 0; index < members.size(); index++) {
            candidates.add(instance(members.get(index), String.format("%032x", index + 1), 20001 + index));
            cycle += configured.get(index);
        }
        for (int attempt = 0; attempt < cycle; attempt++) {
            observed[routing.select(ROUTE, candidates).port() - 20001]++;
        }
        for (int index = 0; index < members.size(); index++) {
            int position = index;
            assertEquals(configured.get(index).intValue(), observed[index]);
            if (configured.get(index) == 0) {
                assertEquals(RpcErrorCode.SERVICE_NOT_FOUND, assertThrows(ZeroException.class,
                        () -> routing.select(ROUTE, List.of(candidates.get(position)))).errorCode());
            } else {
                assertEquals(20001 + index, routing.select(ROUTE, List.of(candidates.get(index))).port());
            }
        }
        assertEquals(RpcErrorCode.SERVICE_NOT_FOUND, assertThrows(ZeroException.class,
                () -> routing.select(ROUTE, List.of())).errorCode());
        int primary = configured.indexOf(java.util.Collections.max(configured));
        assertEquals(20001 + primary, routing.select(ROUTE, candidates).port());
    }

''';

const _roundRobinSelect = r'''        var available = group.members().stream().filter(byMember::containsKey).toList();
        if (available.isEmpty()) throw ZeroException.of(RpcErrorCode.SERVICE_NOT_FOUND);
        long next = sequences.computeIfAbsent(route.id(), ignored -> new AtomicLong()).getAndIncrement();
        String member = available.get(Math.floorMod(next, available.size()));''';

const _weightedField = r'''
    private final Map<String, ServiceReplicaWeights> weights = new ConcurrentHashMap<>();''';

const _weightedSelect = r'''        final String member;
        if (ServiceReplicaWeights.configured(route.target())) {
            int live = 0;
            for (int index = 0; index < group.members().size(); index++) {
                if (byMember.containsKey(group.members().get(index))) live |= 1 << index;
            }
            var selector = weights.computeIfAbsent(route.id(),
                    ignored -> new ServiceReplicaWeights(route.target(), group.members()));
            int selected = selector.next(live);
            if (selected < 0) throw ZeroException.of(RpcErrorCode.SERVICE_NOT_FOUND);
            member = group.members().get(selected);
        } else {
            var available = group.members().stream().filter(byMember::containsKey).toList();
            if (available.isEmpty()) throw ZeroException.of(RpcErrorCode.SERVICE_NOT_FOUND);
            long next = sequences.computeIfAbsent(route.id(), ignored -> new AtomicLong()).getAndIncrement();
            member = available.get(Math.floorMod(next, available.size()));
        }''';

const _selection = r'''package group.zn.zero.prototype;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.discovery.ServiceInstance;
import group.zn.zero.rpc.error.RpcErrorCode;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;

/** One bounded selection per live Nacos snapshot. No fallback or second attempt. @author zn */
final class ServiceNacosReplicaSelection {
    private record Group(String memberKey, List<String> members) { }
    private static final Map<String, Group> GROUPS = Map.ofEntries(
            @GROUPS@);

    private final Map<String, AtomicLong> sequences = new ConcurrentHashMap<>();@WEIGHT_FIELD@

    static boolean selects(final String service) { return GROUPS.containsKey(service); }

    static String member(final String service, final ServiceSettings settings) {
        var group = GROUPS.get(service);
        if (group == null) return "";
        String member = settings.text(group.memberKey());
        if (!group.members().contains(member)) throw new IllegalArgumentException("unknown Nacos replica member for " + service);
        return member;
    }

    static String receiverIdentity(final String service, final ServiceProcesses.Startup startup,
            final ServiceSettings settings) {
        String member = member(service, settings);
        return member.isEmpty() ? startup.incarnationId() : identity(member, startup.incarnationId());
    }

    ServiceDirectRuntime.Route select(final ServiceDirectRuntime.Route route, final Iterable<ServiceInstance> candidates) {
        var group = GROUPS.get(route.target());
        var byMember = new HashMap<String, ServiceInstance>();
        var ports = new HashSet<Integer>();
        var incarnations = new HashSet<String>();
        for (var candidate : candidates) {
            String member = candidate.metadata().get("member");
            if (member == null || !group.members().contains(member)) continue;
            String incarnation = candidate.metadata().get("startup");
            if (byMember.putIfAbsent(member, candidate) != null || !ports.add(candidate.port()) || !incarnations.add(incarnation)) {
                throw ZeroException.of(RpcErrorCode.CONTRACT_INVALID);
            }
        }
@SELECT@
        var instance = byMember.get(member);
        return route.discovered(instance.port(), identity(member, instance.metadata().get("startup")));
    }

    private static String identity(final String member, final String incarnation) {
        return member + ":" + incarnation;
    }
}
''';
