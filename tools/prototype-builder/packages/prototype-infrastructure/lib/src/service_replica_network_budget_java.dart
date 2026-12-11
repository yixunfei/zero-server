import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

String serviceReplicaNetworkBudgetsJava(
  Iterable<StatelessReplicaAssembly> replicas,
) {
  final groups = [
    for (final replica in replicas)
      'Map.entry(${jsonEncode(replica.service)}, new Group('
          '${jsonEncode(replica.memberKey)}, Map.ofEntries('
          '${replica.group.members.map((member) {
            final budget = replica.group.memberNetworkBudgets[member] ?? const {};
            final values = budget.entries.map((entry) => 'Map.entry(${jsonEncode(entry.key)}, ${entry.value})').join(', ');
            return 'Map.entry(${jsonEncode(member)}, Map.ofEntries($values))';
          }).join(', ')})))',
  ].join(',\n            ');
  return _java.replaceAll('@GROUPS@', groups);
}

const _java = r'''package group.zn.zero.prototype;

import java.io.IOException;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** 成员身份与受管预算共用已选进程的启动材料。 @author zn */
final class ServiceReplicaNetworkBudgets {
    private record Group(String memberKey, Map<String, Map<String, Integer>> members) { }
    private static final Map<String, Group> GROUPS = Map.ofEntries(
            @GROUPS@);

    private ServiceReplicaNetworkBudgets() { }

    static ServiceSettings select(final ServiceSettings input, final List<ServiceSpec> services) throws IOException {
        Map<String, String> values = null;
        for (var service : services) {
            var group = GROUPS.get(service.id());
            if (group == null) continue;
            if (!input.has(group.memberKey())) throw new IOException("missing replica member for " + service.id());
            var budget = group.members().get(input.text(group.memberKey()));
            if (budget == null) throw new IOException("invalid replica member for " + service.id());
            if (budget.isEmpty()) continue;
            if (values == null) values = new LinkedHashMap<>(input.snapshot());
            for (var entry : budget.entrySet()) {
                values.put(service.id() + "." + entry.getKey(), Integer.toString(entry.getValue()));
            }
        }
        return values == null ? input : ServiceSettings.checked(values);
    }
}
''';
