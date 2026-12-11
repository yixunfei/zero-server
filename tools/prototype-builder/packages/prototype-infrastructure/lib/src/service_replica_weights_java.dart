import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

String serviceReplicaWeightsJava(Iterable<StatelessReplicaAssembly> groups) {
  final declared = groups
      .map((replica) {
        final members = replica.group.members
            .map(
              (member) =>
                  'Map.entry(${jsonEncode(member)}, ${replica.group.memberWeights[member]})',
            )
            .join(', ');
        return 'Map.entry(${jsonEncode(replica.service)}, Map.ofEntries($members))';
      })
      .join(',\n            ');
  return _weights.replaceAll('@GROUPS@', declared);
}

const _weights = r'''package group.zn.zero.prototype;

import java.util.Arrays;
import java.util.List;
import java.util.Map;

/** 加权轮询位置按关系保留。选择只读取本次候选集合。 @author zn */
final class ServiceReplicaWeights {
    private static final Map<String, Map<String, Integer>> GROUPS = Map.ofEntries(
            @GROUPS@);

    static boolean configured(final String service) { return GROUPS.containsKey(service); }

    static int weight(final String service, final String member) {
        var weights = GROUPS.get(service);
        return weights == null ? 1 : weights.getOrDefault(member, 0);
    }

    private final int[] weights;
    private final int[] credits;
    private final int configured;
    private int previous;

    ServiceReplicaWeights(final String service, final List<String> members) {
        weights = members.stream().mapToInt(member -> weight(service, member)).toArray();
        credits = new int[weights.length];
        int mask = 0;
        for (int index = 0; index < weights.length; index++) {
            if (weights[index] > 0) mask |= 1 << index;
        }
        configured = mask;
    }

    synchronized int next(final int available) {
        int current = available & configured;
        if (current != previous) {
            Arrays.fill(credits, 0);
            previous = current;
        }
        int selected = -1;
        int total = 0;
        for (int remaining = current; remaining != 0; remaining &= remaining - 1) {
            int index = Integer.numberOfTrailingZeros(remaining);
            credits[index] += weights[index];
            total += weights[index];
            if (selected < 0 || credits[index] > credits[selected]) selected = index;
        }
        if (selected >= 0) credits[selected] -= total;
        return selected;
    }
}
''';
