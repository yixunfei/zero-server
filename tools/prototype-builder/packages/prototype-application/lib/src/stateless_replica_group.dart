import 'package:prototype_domain/prototype_domain.dart';

import 'service_call_plan.dart';
import 'service_configuration.dart';
import 'service_message_plan.dart';
import 'service_process_network_budget.dart';

enum StatelessReplicaRouting {
  staticDirectory('static-round-robin', '静态目录轮询', '静态副本组', '静态轮询'),
  nacosDirectory('nacos-round-robin', 'Nacos 目录轮询', 'Nacos 副本组', 'Nacos 轮询'),
  leaseDirectory('lease-round-robin', '租约目录轮询', '租约副本组', '租约轮询');

  const StatelessReplicaRouting(this.wireName, this.label, this.groupLabel,
      this.shortLabel);
  final String wireName;
  final String label;
  final String groupLabel;
  final String shortLabel;

  static StatelessReplicaRouting fromWire(Object? value) => values.singleWhere(
    (routing) => routing.wireName == value,
    orElse: () => throw const FormatException('未知的无状态副本组策略。'),
  );
}

/// Runtime opt-in stored as an instance group on its owning deployment.
class StatelessReplicaGroup {
  static const diagnosticCode = 'SERVICE-REPLICA-01';
  static const memberNetworkBudgetField = 'memberNetworkBudgets';
  static final _idPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,95}$');

  final String id;
  final String name;
  final String deploymentRef;
  final List<String> members;
  final Map<String, int> memberWeights;
  final Map<String, Map<String, int>> memberNetworkBudgets;
  final StatelessReplicaRouting routing;

  String get effectiveRouting => memberWeights.isEmpty
      ? routing.wireName
      : routing.wireName.replaceFirst('-round-robin', '-weighted-round-robin');

  StatelessReplicaGroup(
    this.id,
    this.name,
    this.deploymentRef,
    Iterable<String> members, {
    this.routing = StatelessReplicaRouting.staticDirectory,
    Map<String, int> memberWeights = const {},
    Map<String, Map<String, int>> memberNetworkBudgets = const {},
  }) : members = List.unmodifiable(members),
       memberWeights = Map.unmodifiable(memberWeights),
       memberNetworkBudgets = Map.unmodifiable({
         for (final entry in memberNetworkBudgets.entries)
           entry.key: Map<String, int>.unmodifiable(entry.value),
       }) {
    if (!_validId(id) ||
        !_validId(deploymentRef) ||
        name.trim().isEmpty ||
        name.length > 128) {
      throw const FormatException('副本组需要有效的组 ID、名称和部署进程。');
    }
    if (this.members.length < 2 ||
        this.members.length > 16 ||
        this.members.toSet().length != this.members.length ||
        !this.members.every(_validId)) {
      throw const FormatException('副本组需要 2 至 16 个互不重复的稳定成员 ID。');
    }
    if (this.memberWeights.isNotEmpty &&
        (this.memberWeights.length != this.members.length ||
            !this.members.every(this.memberWeights.containsKey) ||
            this.memberWeights.values.any(
              (weight) => weight < 0 || weight > 100,
            ) ||
            !this.memberWeights.values.any((weight) => weight > 0))) {
      throw const FormatException('权重需要覆盖每个成员，取 0 至 100，且至少一个成员权重为正。');
    }
    for (final entry in this.memberNetworkBudgets.entries) {
      if (!this.members.contains(entry.key) || entry.value.isEmpty) {
        throw const FormatException('成员网络预算需要已声明的成员和至少一项参数。');
      }
      validateMemberNetworkBudget(entry.value);
    }
  }

  static Map<String, int> readMemberNetworkBudget(Object? raw) {
    if (raw is! Map ||
        raw.entries.any((entry) => entry.key is! String || entry.value is! int)) {
      throw const FormatException('成员网络预算需要以参数路径为键的整数值对象。');
    }
    final values = Map<String, int>.from(raw);
    validateMemberNetworkBudget(values);
    return values;
  }

  static void validateMemberNetworkBudget(Map<String, int> values) {
    for (final entry in values.entries) {
      final parameter = ServiceProcessNetworkBudget.parameters[entry.key];
      if (parameter == null) throw const FormatException('未知成员网络预算参数。');
      if (!parameter.accepts(entry.value)) {
        throw FormatException('${parameter.label}需要${parameter.valueDescription}。');
      }
    }
  }

  static Map<String, Map<String, int>> _readMemberNetworkBudgets(Object? raw) {
    if (raw is! Map || raw.isEmpty || raw.length > 16 ||
        raw.keys.any((key) => key is! String)) {
      throw const FormatException('需要明确的成员网络预算表。');
    }
    return {
      for (final entry in raw.entries)
        entry.key as String: readMemberNetworkBudget(entry.value),
    };
  }

  /// 显式权重表必须有条目。省略该字段继续使用原轮询策略。
  static Map<String, int> readWeights(Object? raw) {
    if (raw is! Map ||
        raw.isEmpty ||
        raw.length > 16 ||
        raw.entries.any(
          (entry) => entry.key is! String || entry.value is! int,
        )) {
      throw const FormatException('成员权重需要明确的成员 ID 和整数权重。');
    }
    return Map<String, int>.from(raw);
  }

  static bool _validId(String id) => _idPattern.stringMatch(id) == id;

  static bool isDeclared(BlueprintObject object) => StatelessReplicaRouting
      .values
      .any((routing) => object.attributes['policy'] == routing.wireName);

  factory StatelessReplicaGroup.read(BlueprintObject object) {
    final fields = object.attributes;
    if (!isDeclared(object) ||
        object.kind != 'instanceGroup' ||
        object.scope != ScopeKind.instanceGroup ||
        !fields.keys.every(const {
          'policy', 'deploymentRef', 'memberIds', 'count', 'memberWeights',
          memberNetworkBudgetField,
        }.contains) ||
        fields['deploymentRef'] is! String ||
        fields['memberIds'] is! List ||
        fields['count'] is! int) {
      throw const FormatException('副本组声明包含未知字段或引用。');
    }
    final deployment = fields['deploymentRef'] as String;
    final members = fields['memberIds'] as List;
    if (object.scopeRef != deployment ||
        object.refs.length != 1 ||
        object.refs.single != deployment ||
        fields['count'] != members.length ||
        !members.every((id) => id is String)) {
      throw const FormatException('副本组的部署引用、数量和成员必须一致。');
    }
    return StatelessReplicaGroup(
      object.id,
      object.name,
      deployment,
      members.cast<String>(),
      routing: StatelessReplicaRouting.fromWire(fields['policy']),
      memberWeights: fields.containsKey('memberWeights')
          ? readWeights(fields['memberWeights'])
          : const {},
      memberNetworkBudgets: fields.containsKey(memberNetworkBudgetField)
          ? _readMemberNetworkBudgets(fields[memberNetworkBudgetField])
          : const {},
    );
  }

  BlueprintObject toObject() => BlueprintObject(
    id: id,
    kind: 'instanceGroup',
    name: name,
    scope: ScopeKind.instanceGroup,
    scopeRef: deploymentRef,
    refs: [deploymentRef],
    attributes: {
      'policy': routing.wireName,
      'deploymentRef': deploymentRef,
      'count': members.length,
      'memberIds': members,
      if (memberWeights.isNotEmpty) 'memberWeights': memberWeights,
      if (memberNetworkBudgets.isNotEmpty) memberNetworkBudgetField: memberNetworkBudgets,
    },
  );
}

class StatelessReplicaAssembly {
  final StatelessReplicaGroup group;
  final String service;
  final Map<String, EffectiveServiceParameter> networkBudget;

  const StatelessReplicaAssembly(this.group, this.service,
      {this.networkBudget = const {}});

  String get memberKey => '${group.deploymentRef}.replica.memberId';

  Map<String, EffectiveServiceParameter> effectiveMemberBudget(
    String member,
    Map<String, int> override,
  ) {
    if (!group.members.contains(member)) {
      throw const FormatException('请选择已声明的副本成员。');
    }
    StatelessReplicaGroup.validateMemberNetworkBudget(override);
    final values = {...networkBudget};
    final source = 'replica:${group.id}:$member';
    for (final entry in override.entries) {
      final inherited = networkBudget[entry.key];
      if (inherited == null) {
        throw const FormatException('成员预算缺少已装配的网络职责。');
      }
      if (!inherited.allowsOverride) {
        throw FormatException('${inherited.parameter.label}的上层值禁止成员覆盖。');
      }
      values[entry.key] = EffectiveServiceParameter(
        inherited.parameter, entry.value, source,
        List.unmodifiable([...inherited.sourceChain, source]),
        allowsOverride: false,
      );
    }
    return values;
  }

  Map<String, Object> toJson() => {
    'id': group.id,
    'policy': group.routing.wireName,
    'processId': group.deploymentRef,
    'serviceId': service,
    'members': group.members,
    if (group.memberWeights.isNotEmpty) 'memberWeights': group.memberWeights,
    'memberConfiguration': memberKey,
    if (group.memberNetworkBudgets.isNotEmpty)
      'memberNetworkBudgets': {
        for (final member in group.members)
          member: {
            for (final entry in effectiveMemberBudget(
              member, group.memberNetworkBudgets[member] ?? const {},
            ).entries) entry.key: entry.value.toJson(),
          },
      },
  };

  static List<StatelessReplicaAssembly> resolve(
    BlueprintDocument blueprint,
    Map<String, BlueprintObject> processes,
    Map<String, String?> processByService,
    List<ServiceDesign> services,
    Map<String, List<BlueprintObject>> endpoints,
    List<ServiceCallLink> calls,
    List<ServiceMessagePlan> messages,
    Map<String, ServiceConfiguration> configurations,
    List<Diagnostic> diagnostics,
  ) {
    final architecture = blueprint.architecture;
    final declarations = architecture.instanceGroups.where(
      StatelessReplicaGroup.isDeclared,
    );
    final result = <StatelessReplicaAssembly>[];
    for (final object in declarations) {
      try {
        final group = StatelessReplicaGroup.read(object);
        final hosted = services.where(
          (service) => processByService[service.id] == group.deploymentRef,
        );
        if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion ||
            !processes.containsKey(group.deploymentRef) ||
            hosted.length != 1 ||
            architecture.allObjects
                    .where((item) => item.id == group.id)
                    .length !=
                1 ||
            declarations
                    .where(
                      (item) =>
                          item.attributes['deploymentRef'] ==
                          group.deploymentRef,
                    )
                    .length !=
                1) {
          throw const FormatException('副本组需要唯一 v2 声明和独占一个远端职责的部署进程。');
        }
        final service = hosted.single;
        final id = service.id;
        final inbound = calls.where((call) => call.target == id);
        if (!service.remote ||
            service.features.isNotEmpty ||
            service.localCache ||
            service.nacosDiscovery ||
            service.otlpTrace ||
            service.role.attributes.containsKey('stateOwnerFor') ||
            architecture.dataDomains.any(
              (item) =>
                  item.scopeRef == id || item.attributes['ownerRef'] == id,
            ) ||
            ServiceCallPlan.hasModulesOutsideInboundRequests(
              architecture.moduleInstances,
              id,
              inbound,
            ) ||
            endpoints[id]?.isNotEmpty == true ||
            messages.any(
              (route) => route.source.id == id || route.target.id == id,
            ) ||
            calls.any((call) => call.source == id) ||
            inbound.isEmpty ||
            inbound.any(
              (call) => switch (group.routing) {
                StatelessReplicaRouting.staticDirectory =>
                  call.staticDirectoryKey == null,
                StatelessReplicaRouting.nacosDirectory =>
                  call.nacosDirectoryRef == null,
                StatelessReplicaRouting.leaseDirectory =>
                  call.leaseDirectoryRef == null,
              },
            )) {
          throw FormatException(
            '副本组只接收与 ${group.routing.label} 匹配的 TCP 只读关系，职责需要独立且无状态。',
          );
        }
        final budget = configurations[id]?.values;
        final assembly = StatelessReplicaAssembly(group, id, networkBudget: {
          for (final path in ServiceProcessNetworkBudget.paths)
            if (budget?[path] case final value?) path: value,
        });
        for (final entry in group.memberNetworkBudgets.entries) {
          assembly.effectiveMemberBudget(entry.key, entry.value);
        }
        result.add(assembly);
      } on FormatException catch (failure) {
        diagnostics.add(
          Diagnostic(
            code: StatelessReplicaGroup.diagnosticCode,
            path: 'architecture.instanceGroups.${object.id}',
            relatedIds: [object.id],
            severity: DiagnosticSeverity.error,
            explanation: failure.message,
            blocking: true,
          ),
        );
      }
    }
    return List.unmodifiable(result);
  }
}
