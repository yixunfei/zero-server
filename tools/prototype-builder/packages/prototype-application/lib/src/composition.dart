import 'rpc_runtime_configuration.dart';
import 'discovery_runtime_configuration.dart';
import 'rpc_runtime_targets.dart';
import 'network_rpc_monitor_generation.dart';
import 'network_rpc_query_generation.dart';
import 'network_rpc_config_generation.dart';
import 'network_rpc_config_monitor_generation.dart';
import 'network_postgresql_config_monitor_generation.dart';
import 'network_postgresql_config_generation.dart';
import 'network_postgresql_monitor_generation.dart';
import 'network_postgresql_data_generation.dart';
import 'network_mongo_data_generation.dart';
import 'network_monitor_generation.dart';
import 'network_config_generation.dart';
import 'network_memory_data_generation.dart';
import 'monitor_generation.dart';
import 'config_csv_generation.dart';
import 'network_probe_generation.dart';
import 'rpc_query_generation.dart';
import 'owner_state_generation.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'binding_validation.dart';
import 'provider_binding_gap.dart';
import 'configuration_scope_resolution.dart';
import 'data_domain_generation.dart';
import 'generation_default_scheme.dart';
import 'planning_files.dart';
import 'resolution.dart';
import 'service_assembly_plan.dart';
import 'service_container_deployment.dart';

class CompositionInput {
  final BlueprintDocument blueprint;
  final CatalogSnapshot catalog;

  const CompositionInput({required this.blueprint, required this.catalog});
}

/// 同一蓝图的组合结果与服务装配，供当前审阅和准入复用。
final class CompositionEvaluation {
  final BlueprintDocument blueprint;
  final CompositionPlan plan;
  final ServiceAssemblyPlan? serviceAssembly;

  const CompositionEvaluation._(this.blueprint, this.plan, this.serviceAssembly);
}

/// The only application entry point that turns a user blueprint into an auditable plan.
class PrototypeComposer {
  final BlueprintValidator validator;
  final SelectionResolver selectionResolver;
  final ConfigurationResolver configurationResolver;
  final ConfigurationScopeResolver configurationScopeResolver;

  const PrototypeComposer({
    this.validator = const BlueprintValidator(),
    this.selectionResolver = const SelectionResolver(),
    this.configurationResolver = const ConfigurationResolver(),
    this.configurationScopeResolver = const ConfigurationScopeResolver(),
  });

  CompositionPlan compose(CompositionInput input) => evaluate(input).plan;

  /// 解析一次服务装配，保持审阅、准入及展示使用同一快照。
  CompositionEvaluation evaluate(CompositionInput input) {
    final diagnostics = <Diagnostic>[
      ...validator.validate(input.blueprint),
      ...CatalogValidator().validate(input.catalog),
      // 生成器在构建期产生的结构诊断（如 PLACEMENT-01 缺失部署目标），
      // 与校验器诊断走同一条出口，保证 UI 与门禁看到一致的阻断原因。
      ...input.blueprint.architecture.diagnostics,
    ];
    final serviceAssembly = ServiceAssemblyPlan.applies(input.blueprint)
        ? ServiceAssemblyPlan.resolve(input.blueprint)
        : null;
    if (serviceAssembly != null) {
      diagnostics.addAll(serviceAssembly.diagnostics);
    } else {
      try {
        GenerationDefaultScheme.read(input.blueprint);
      } on FormatException catch (failure) {
        diagnostics.add(GenerationDefaultScheme.diagnostic(failure));
      }
    }
    if (ServiceContainerSettings.validate(input.blueprint, serviceAssembly) case final issue?) {
      diagnostics.add(issue);
    }
    final selections = selectionResolver.resolve(
      blueprint: input.blueprint,
      catalog: input.catalog,
    );
    final configuration = configurationResolver.resolve(input.blueprint);
    final configurationScopes =
        configurationScopeResolver.resolve(input.blueprint);
    final dataDomains =
        const DataDomainGenerationResolver().resolve(input.blueprint);
    diagnostics
      ..addAll(selections.diagnostics)
      ..addAll(configuration.diagnostics)
      ..addAll(configurationScopes.diagnostics)
      ..addAll(dataDomains.httpConfiguration?.diagnostics ?? const [])
      ..addAll(dataDomains.blockers.map((message) => Diagnostic(
            code: 'DATA-IMPL-01',
            severity: DiagnosticSeverity.error,
            path: 'architecture.dataDomains',
            explanation: message,
            suggestions: const [
              '补全 provider、componentRef 和已注册实现，或将 generationMode 设为 plan。'
            ],
            blocking: true,
          )))
      ..addAll(dataDomains.gaps.map((message) => Diagnostic(
            code: 'DATA-IMPL-02',
            severity: DiagnosticSeverity.gap,
            path: 'architecture.dataDomains',
            explanation: message,
            suggestions: const ['绑定已审查实现，或保留为计划缺口。'],
            blocking: false,
          )));
    final contracts =
        _planContracts(input.blueprint, serviceAssembly, diagnostics);
    final assembly = _planAssembly(input.blueprint, contracts, diagnostics);
    final validBindings = const BindingValidator().validate(
      input.blueprint,
      contracts,
      diagnostics,
    );
    final gaps = _planGaps(contracts, validBindings);
    final dependencies = _planDependencies(
      input.blueprint,
      contracts,
      validBindings,
      input.blueprint.artifacts,
      serviceAssembly,
      dataDomains,
      diagnostics,
    );
    final resources = _planResources(input.blueprint, diagnostics);
    final lifecycle = _planLifecycle(
      input.blueprint,
      dependencies,
      diagnostics,
    );
    final generation = _planGeneration(
      input.blueprint,
      contracts,
      gaps,
      diagnostics,
    );
    diagnostics.sort(
      (a, b) => '${a.path}:${a.code}'.compareTo('${b.path}:${b.code}'),
    );
    final plan = CompositionPlan(
      diagnostics: List<Diagnostic>.unmodifiable(diagnostics),
      resolvedSelections: selections.selections,
      resolvedConfiguration: [
        for (final value in configuration.values)
          if (dataDomains.httpConfiguration?.valid != true ||
              !value.path.startsWith('runtime.documentHttp.'))
            value,
        if (dataDomains.httpConfiguration?.valid == true)
          ...dataDomains.httpConfiguration!
              .toConfigValues(input.blueprint.project.id),
      ],
      configurationScopes: configurationScopes.chains,
      contracts: contracts,
      bindings: validBindings,
      assembly: assembly,
      dependencies: dependencies,
      resources: resources,
      lifecycle: lifecycle,
      gaps: gaps,
      generation: generation,
    );
    return CompositionEvaluation._(input.blueprint, plan, serviceAssembly);
  }

  List<CapabilityContract> _planContracts(
    BlueprintDocument blueprint,
    ServiceAssemblyPlan? serviceAssembly,
    List<Diagnostic> diagnostics,
  ) {
    if (serviceAssembly != null) return serviceAssembly.contracts;
    final contracts = <CapabilityContract>[];
    for (final requirement in blueprint.requirements.nodes) {
      final owner = requirement.ownerRef ?? 'unassigned';
      final raw = requirement.attributes['contract'];
      final specification = raw is Map
          ? Map<String, dynamic>.from(raw)
          : const <String, dynamic>{};
      final hasSpecification = specification.isNotEmpty;
      final inputs = hasSpecification
          ? _stringList(specification['inputs'])
          : const ['requestContext'];
      final outputs = hasSpecification
          ? _stringList(specification['outputs'])
          : const ['result'];
      var failurePolicy = hasSpecification
          ? _stringMap(specification['failurePolicy'])
          : const {
              'normal': 'success',
              'timeout': 'unknownResult',
              'duplicate': 'idempotencyRequired',
              'failure': 'stableError',
              'overload': 'boundedReject',
              'restart': 'recoveryRequired',
              'drain': 'stopAdmission',
              'close': 'boundedDrain',
              'recovery': 'queryAndResume',
              'unknownResult': 'queryRequired',
            };
      var resourceBudget = hasSpecification
          ? _numericMap(specification['resourceBudget'])
          : const <String, num>{};
      if (rpcRuntimeServiceIds(blueprint).contains(owner)) {
        final configured = RpcRuntimeConfiguration.resolve(blueprint, owner);
        diagnostics.addAll(configured.diagnostics);
        resourceBudget = configured.applyToContractBudget(resourceBudget);
        failurePolicy = configured.applyToFailurePolicy(failurePolicy);
      }
      if (discoveryRuntimeServiceIds(blueprint).contains(owner)) {
        final configured =
            DiscoveryRuntimeConfiguration.resolve(blueprint, owner);
        diagnostics.addAll(configured.diagnostics);
        resourceBudget = configured.applyToContractBudget(resourceBudget);
        failurePolicy = {
          ...failurePolicy,
          'discoveryRequest': 'single-attempt-no-automatic-retry',
          'discoveryNotification': 'bounded-latest-snapshot-coalescing',
          'discoveryRecovery':
              'sdk-registration-subscription-recovery-not-owner-failover',
        };
      }
      const requiredFailureModes = {
        'normal',
        'timeout',
        'duplicate',
        'failure',
        'overload',
        'restart',
        'drain',
        'close',
        'recovery',
        'unknownResult',
      };
      final missingModes =
          requiredFailureModes.difference(failurePolicy.keys.toSet());
      if (hasSpecification &&
          (inputs.isEmpty || outputs.isEmpty || missingModes.isNotEmpty)) {
        diagnostics.add(
          Diagnostic(
            code: 'RULE-18',
            severity: DiagnosticSeverity.question,
            path: 'requirements.nodes.${requirement.id}.contract',
            relatedIds: [requirement.id],
            explanation:
                '业务契约尚不完整：缺少输入、输出或以下失败处理约定：${missingModes.join(', ')}。',
            suggestions: const ['补充契约输入、输出和每种适用/不适用的失败行为。'],
            blocking: true,
          ),
        );
      }
      contracts.add(
        CapabilityContract(
          id: 'contract.${requirement.id}',
          requirementRef: requirement.id,
          portRef: 'port.${requirement.id}',
          inputs: inputs,
          outputs: outputs,
          stateOwnerRef: owner,
          executionDomainRef:
              _stringValue(specification['executionDomainRef']) ?? 'unassigned',
          failurePolicy: failurePolicy,
          resourceBudget: resourceBudget,
          acceptanceRefs: requirement.acceptanceRefs,
          status: const ObjectStatus(
            tool: ToolCapabilityState.plannable,
            implementation: ImplementationState.contractExists,
          ),
        ),
      );
    }
    contracts.sort((a, b) => a.id.compareTo(b.id));
    return List<CapabilityContract>.unmodifiable(contracts);
  }

  AssemblyGraph _planAssembly(
    BlueprintDocument blueprint,
    List<CapabilityContract> contracts,
    List<Diagnostic> diagnostics,
  ) {
    final ports = [
      for (final contract in contracts)
        AssemblyPort(
          id: contract.portRef,
          contractRef: contract.id,
          ownerRef: contract.stateOwnerRef,
          inputs: contract.inputs,
          outputs: contract.outputs,
          failurePolicy: contract.failurePolicy,
          resourceBudget: contract.resourceBudget,
        ),
    ];
    final portIds = ports.map((port) => port.id).toSet();
    final messagesByLink = _messagesByArchitectureLink(blueprint);
    final links = <AssemblyLink>[];
    for (final link in blueprint.architecture.links) {
      // 设计端口尚无运行绑定，不能解释为已装配端口。
      if (ArchitecturePortLink.isDeclared(link)) continue;
      final sourcePort = _stringValue(link.attributes['sourcePortRef']);
      final targetPort = _stringValue(link.attributes['targetPortRef']);
      if (sourcePort == null && targetPort == null) continue;
      if (sourcePort == null || targetPort == null) {
        // 半条边不是边：只配了一侧的端口无法定位对端，也不会产生装配边。
        diagnostics.add(
          Diagnostic(
            code: 'RULE-01',
            severity: DiagnosticSeverity.error,
            path: 'architecture.links.${link.id}',
            relatedIds: [
              link.id,
              if (sourcePort != null) sourcePort,
              if (targetPort != null) targetPort,
            ],
            explanation: '通信链路只配置了一侧装配端口，无法定位对端。',
            suggestions: const ['补齐 sourcePortRef/targetPortRef，或两侧都留空并保留为缺口。'],
            blocking: true,
          ),
        );
        continue;
      }
      if (!portIds.contains(sourcePort) || !portIds.contains(targetPort)) {
        diagnostics.add(
          Diagnostic(
            code: 'RULE-01',
            severity: DiagnosticSeverity.error,
            path: 'architecture.links.${link.id}',
            relatedIds: [link.id, sourcePort, targetPort],
            explanation: '通信链路引用了不存在的装配端口。',
            suggestions: const ['创建端口或修正 sourcePortRef/targetPortRef。'],
            blocking: true,
          ),
        );
        continue;
      }
      final owner = _stringValue(link.attributes['ownerRef']);
      if (owner == null) {
        diagnostics.add(
          Diagnostic(
            code: 'RULE-03',
            severity: DiagnosticSeverity.question,
            path: 'architecture.links.${link.id}.ownerRef',
            relatedIds: [link.id],
            explanation: '装配链路尚未指定唯一 owner。',
            suggestions: const ['指定负责该链路状态和失败处理的逻辑职责。'],
            blocking: true,
          ),
        );
      }
      links.add(
        AssemblyLink(
          id: 'assembly.${link.id}',
          sourcePortRef: sourcePort,
          targetPortRef: targetPort,
          architectureLinkRef: link.id,
          protocolRef: _stringValue(link.attributes['protocolRef']),
          ownerRef: owner ?? 'unassigned',
          messageRefs: List<String>.unmodifiable(
            messagesByLink[link.id] ?? const <String>[],
          ),
          failurePolicy: _stringMap(link.attributes['failurePolicy']),
          resourceBudget: _numericMap(link.attributes['resourceBudget']),
        ),
      );
    }
    _reportUnassembledMessages(
      blueprint,
      links.map((link) => link.architectureLinkRef).toSet(),
      ports.map((port) => port.ownerRef).toSet(),
      diagnostics,
    );
    ports.sort((a, b) => a.id.compareTo(b.id));
    links.sort((a, b) => a.id.compareTo(b.id));
    return AssemblyGraph(ports: ports, links: links);
  }

  /// 链路 → 承载的消息族；由消息契约的 `linkRefs` 反向建立索引。
  Map<String, List<String>> _messagesByArchitectureLink(
    BlueprintDocument blueprint,
  ) {
    final index = <String, List<String>>{};
    for (final contract in blueprint.architecture.messageContracts) {
      final raw = contract.attributes['linkRefs'];
      if (raw is! List) continue;
      for (final ref in raw.whereType<String>()) {
        index.putIfAbsent(ref, () => <String>[]).add(contract.id);
      }
    }
    for (final entry in index.entries) {
      entry.value.sort();
    }
    return index;
  }

  /// 消息绑定到链路、但该链路没有成对的装配端口时报告缺口。
  ///
  /// 装配图只表达“有端口的链路”；链路缺少 `sourcePortRef`/`targetPortRef`
  /// 时不会产生装配边，消息的交付路径因此无法在 `plans/assembly-graph.json`
  /// 中复现。这里不补造端口，也不阻断设计，只把不可装配的事实保留为缺口，
  /// 并指出是哪个端点还没有能力契约端口。
  void _reportUnassembledMessages(
    BlueprintDocument blueprint,
    Set<String> assembledLinkRefs,
    Set<String> portOwners,
    List<Diagnostic> diagnostics,
  ) {
    final linksById = {
      for (final link in blueprint.architecture.links) link.id: link,
    };
    for (final contract in blueprint.architecture.messageContracts) {
      final raw = contract.attributes['linkRefs'];
      if (raw is! List) continue;
      final linkRefs = raw.whereType<String>().toList(growable: false);
      // 没有绑定链路属于 MESSAGE-02 的问题，这里不重复报告。
      if (linkRefs.isEmpty) continue;
      final unassembled = [
        for (final ref in linkRefs)
          if (!assembledLinkRefs.contains(ref)) ref,
      ];
      if (unassembled.isEmpty) continue;
      final missingEndpoints = <String>[];
      final ingressLinks = <String>[];
      final ingressEndpoints = <String>[];
      for (final ref in unassembled) {
        final link = linksById[ref];
        if (link == null) continue;
        // 入口接入边界：客户端接入是外部端点，不是内部能力之间的契约端口。
        // 它与“忘记建模端口”的缺口要分开说，否则用户会去找一个不存在的对象。
        if (link.attributes['externalIngress'] == true) {
          ingressLinks.add(ref);
          final endpoint = _stringValue(link.attributes['externalIngressRef']);
          if (endpoint != null && !ingressEndpoints.contains(endpoint)) {
            ingressEndpoints.add(endpoint);
          }
          continue;
        }
        for (final endpoint in [
          _stringValue(link.attributes['sourceRef']),
          _stringValue(link.attributes['targetRef']),
        ]) {
          if (endpoint == null ||
              portOwners.contains(endpoint) ||
              missingEndpoints.contains(endpoint)) {
            continue;
          }
          missingEndpoints.add(endpoint);
        }
      }
      final unportableLinks = [
        for (final ref in unassembled)
          if (!ingressLinks.contains(ref)) ref,
      ];
      final explanation = StringBuffer();
      if (unportableLinks.isNotEmpty) {
        explanation.write('消息绑定的链路没有成对的装配端口：'
            '${unportableLinks.join('，')}；');
        if (missingEndpoints.isNotEmpty) {
          explanation.write('端点 ${missingEndpoints.join('、')} 尚未声明业务契约端口；');
        }
      }
      if (ingressLinks.isNotEmpty) {
        explanation.write('入口端点 ${ingressEndpoints.join('、')} 是对外接入边界，'
            '不属于内部业务契约（链路 ${ingressLinks.join('，')}）；');
      }
      explanation.write('plans/assembly-graph.json 无法表达这条交付路径。');
      diagnostics.add(
        Diagnostic(
          code: 'MESSAGE-07',
          severity: DiagnosticSeverity.gap,
          path: 'architecture.messageContracts.${contract.id}',
          relatedIds: [contract.id, ...unassembled],
          explanation: explanation.toString(),
          suggestions: [
            if (unportableLinks.isNotEmpty) '为缺少端口的角色选择对应业务功能，并声明契约端口。',
            if (ingressLinks.isNotEmpty) '若入口边需要进入装配图，先为入口角色建模接入契约，再生成端口。',
            '或保留为缺口：消息契约有效，但不能声称装配与运行已闭合。',
          ],
          blocking: false,
        ),
      );
    }
  }

  ResourceBudgetPlan _planResources(
    BlueprintDocument blueprint,
    List<Diagnostic> diagnostics,
  ) {
    final contributions = <String, Map<String, num>>{};
    final totals = <String, num>{};
    final limits = <String, num>{};
    for (final deployment in blueprint.architecture.deployments) {
      final budget = _numericMap(deployment.attributes['resourceBudget']);
      if (budget.isEmpty) continue;
      contributions[deployment.id] = budget;
      for (final entry in budget.entries) {
        totals[entry.key] = (totals[entry.key] ?? 0) + entry.value;
      }
    }
    for (final environment in blueprint.architecture.environments) {
      final budget =
          _numericMap(environment.attributes['resourceBudgetLimits']);
      for (final entry in budget.entries) {
        limits[entry.key] = entry.value;
      }
    }
    for (final entry in totals.entries) {
      final limit = limits[entry.key];
      if (limit != null && entry.value > limit) {
        diagnostics.add(
          Diagnostic(
            code: 'RULE-18',
            severity: DiagnosticSeverity.error,
            path: 'resources.${entry.key}',
            explanation: '资源预算 ${entry.value} 超过环境上限 $limit。',
            suggestions: const ['降低部署预算或调整经过审阅的环境上限。'],
            blocking: true,
          ),
        );
      }
    }
    return ResourceBudgetPlan(
      contributions: contributions,
      totals: totals,
      limits: limits,
    );
  }

  String? _stringValue(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;

  List<String> _stringList(Object? value) => value is List
      ? value.whereType<String>().toList(growable: false)
      : const [];

  Map<String, String> _stringMap(Object? value) => value is Map
      ? {
          for (final entry in value.entries)
            if (entry.key is String && entry.value is String)
              entry.key as String: entry.value as String,
        }
      : const {};

  Map<String, num> _numericMap(Object? value) => value is Map
      ? {
          for (final entry in value.entries)
            if (entry.key is String && entry.value is num)
              entry.key as String: entry.value as num,
        }
      : const {};

  List<GapTask> _planGaps(
    List<CapabilityContract> contracts,
    List<ProviderBinding> bindings,
  ) {
    final bound = bindings.map((binding) => binding.contractRef).toSet();
    final gaps = <GapTask>[];
    for (final contract in contracts.where(
      (contract) => !bound.contains(contract.id),
    )) {
      gaps.add(unboundProviderGapFor(contract));
    }
    gaps.sort((a, b) => a.id.compareTo(b.id));
    return List<GapTask>.unmodifiable(gaps);
  }

  DependencyPlan _planDependencies(
    BlueprintDocument blueprint,
    List<CapabilityContract> contracts,
    List<ProviderBinding> bindings,
    List<ArtifactSource> artifacts,
    ServiceAssemblyPlan? serviceAssembly,
    DataDomainGenerationPlan dataDomains,
    List<Diagnostic> diagnostics,
  ) {
    final nodes = <DependencyNode>[];
    final edges = <DependencyEdge>[];
    nodes.addAll(
      contracts.map(
          (contract) => DependencyNode(id: contract.id, kind: 'capability')),
    );
    _addBindingDependencies(
      contracts,
      artifacts,
      bindings,
      nodes,
      edges,
      diagnostics,
    );
    _addArtifactDependencies(artifacts, nodes, edges);
    if (serviceAssembly != null) {
      for (final module in serviceAssembly.requiredModules) {
        nodes.add(DependencyNode(id: 'module.$module', kind: 'module'));
        for (final contract in contracts) {
          edges.add(DependencyEdge(
              from: 'module.$module',
              to: contract.id,
              kind: DependencyKind.compile));
        }
      }
    }
    if (usesMonitor(blueprint)) {
      for (final module in [
        'zero-core',
        'zero-monitor',
        'zero-runtime',
        'zero-runtime-bootstrap'
      ]) {
        nodes.add(DependencyNode(id: 'module.$module', kind: 'module'));
        for (final contract in contracts) {
          edges.add(DependencyEdge(
              from: 'module.$module',
              to: contract.id,
              kind: DependencyKind.compile));
        }
      }
    }
    if (usesConfigCsv(blueprint)) {
      for (final module in [
        'zero-hot-update',
        'zero-core',
        'zero-log',
        'zero-monitor',
        'zero-runtime',
        'zero-runtime-bootstrap'
      ]) {
        nodes.add(DependencyNode(id: 'module.$module', kind: 'module'));
        for (final contract in contracts) {
          edges.add(DependencyEdge(
              from: 'module.$module',
              to: contract.id,
              kind: DependencyKind.compile));
        }
      }
    }
    if (usesOwnerState(blueprint)) {
      nodes.add(const DependencyNode(
          id: 'module.zero-ownership-prototype', kind: 'module'));
      for (final contract in contracts) {
        edges.add(DependencyEdge(
            from: 'module.zero-ownership-prototype',
            to: contract.id,
            kind: DependencyKind.compile));
      }
    }
    if (usesRpcQuery(blueprint)) {
      nodes.add(
          const DependencyNode(id: 'module.zero-rpc-query', kind: 'module'));
      for (final contract in contracts) {
        edges.add(DependencyEdge(
            from: 'module.zero-rpc-query',
            to: contract.id,
            kind: DependencyKind.compile));
      }
    }
    if (usesNetworkPostgresqlMonitor(blueprint)) {
      for (final module in [
        'zero-net',
        'zero-data-json',
        'zero-data-postgresql',
        'zero-monitor',
        'zero-runtime-bootstrap'
      ]) {
        nodes.add(DependencyNode(id: 'module.$module', kind: 'module'));
        for (final contract in contracts) {
          edges.add(DependencyEdge(
              from: 'module.$module',
              to: contract.id,
              kind: DependencyKind.compile));
        }
      }
    }
    if (usesNetworkMongoData(blueprint)) {
      for (final module in [
        'zero-net',
        'zero-data-json',
        'zero-data-mongo',
        'zero-runtime-bootstrap'
      ]) {
        nodes.add(DependencyNode(id: 'module.$module', kind: 'module'));
        for (final contract in contracts) {
          edges.add(DependencyEdge(
              from: 'module.$module',
              to: contract.id,
              kind: DependencyKind.compile));
        }
      }
    }
    if (usesNetworkPostgresqlData(blueprint)) {
      for (final module in [
        'zero-net',
        'zero-data-json',
        'zero-data-postgresql',
        'zero-runtime-bootstrap'
      ]) {
        nodes.add(DependencyNode(id: 'module.$module', kind: 'module'));
        for (final contract in contracts) {
          edges.add(DependencyEdge(
              from: 'module.$module',
              to: contract.id,
              kind: DependencyKind.compile));
        }
      }
    }
    if (usesNetworkRpcConfigMonitor(blueprint)) {
      for (final module in [
        'zero-net',
        'zero-hot-update',
        'zero-monitor',
        'zero-rpc-query',
        'zero-runtime-bootstrap'
      ]) {
        nodes.add(DependencyNode(id: 'module.$module', kind: 'module'));
        for (final contract in contracts) {
          edges.add(DependencyEdge(
              from: 'module.$module',
              to: contract.id,
              kind: DependencyKind.compile));
        }
      }
    }
    if (usesNetworkRpcConfig(blueprint)) {
      for (final module in [
        'zero-net',
        'zero-hot-update',
        'zero-rpc-query',
        'zero-runtime-bootstrap'
      ]) {
        nodes.add(DependencyNode(id: 'module.$module', kind: 'module'));
        for (final contract in contracts) {
          edges.add(DependencyEdge(
              from: 'module.$module',
              to: contract.id,
              kind: DependencyKind.compile));
        }
      }
    }
    if (usesNetworkRpcMonitor(blueprint)) {
      for (final module in [
        'zero-net',
        'zero-monitor',
        'zero-rpc-query',
        'zero-runtime-bootstrap'
      ]) {
        nodes.add(DependencyNode(id: 'module.$module', kind: 'module'));
        for (final contract in contracts) {
          edges.add(DependencyEdge(
              from: 'module.$module',
              to: contract.id,
              kind: DependencyKind.compile));
        }
      }
    }
    if (usesNetworkRpcQuery(blueprint)) {
      for (final module in [
        'zero-net',
        'zero-rpc-query',
        'zero-runtime-bootstrap'
      ]) {
        nodes.add(DependencyNode(id: 'module.$module', kind: 'module'));
        for (final contract in contracts) {
          edges.add(DependencyEdge(
              from: 'module.$module',
              to: contract.id,
              kind: DependencyKind.compile));
        }
      }
    }
    if (usesNetworkMemoryData(blueprint)) {
      for (final module in [
        'zero-net',
        'zero-data-json',
        'zero-runtime-bootstrap'
      ]) {
        nodes.add(DependencyNode(id: 'module.$module', kind: 'module'));
        for (final contract in contracts) {
          edges.add(DependencyEdge(
              from: 'module.$module',
              to: contract.id,
              kind: DependencyKind.compile));
        }
      }
    }
    if (usesNetworkPostgresqlConfigMonitor(blueprint)) {
      for (final module in [
        'zero-net',
        'zero-hot-update',
        'zero-monitor',
        'zero-data-json',
        'zero-data-postgresql',
        'zero-runtime-bootstrap'
      ]) {
        nodes.add(DependencyNode(id: 'module.$module', kind: 'module'));
        for (final contract in contracts) {
          edges.add(DependencyEdge(
              from: 'module.$module',
              to: contract.id,
              kind: DependencyKind.compile));
        }
      }
    }
    if (usesNetworkPostgresqlConfig(blueprint)) {
      for (final module in [
        'zero-net',
        'zero-hot-update',
        'zero-data-json',
        'zero-data-postgresql',
        'zero-runtime-bootstrap'
      ]) {
        nodes.add(DependencyNode(id: 'module.$module', kind: 'module'));
        for (final contract in contracts) {
          edges.add(DependencyEdge(
              from: 'module.$module',
              to: contract.id,
              kind: DependencyKind.compile));
        }
      }
    }
    if (usesNetworkConfig(blueprint)) {
      for (final module in [
        'zero-net',
        'zero-hot-update',
        'zero-runtime-bootstrap'
      ]) {
        nodes.add(DependencyNode(id: 'module.$module', kind: 'module'));
        for (final contract in contracts) {
          edges.add(DependencyEdge(
              from: 'module.$module',
              to: contract.id,
              kind: DependencyKind.compile));
        }
      }
    }
    if (usesNetworkMonitor(blueprint)) {
      for (final module in [
        'zero-net',
        'zero-monitor',
        'zero-runtime-bootstrap'
      ]) {
        nodes.add(DependencyNode(id: 'module.$module', kind: 'module'));
        for (final contract in contracts) {
          edges.add(DependencyEdge(
              from: 'module.$module',
              to: contract.id,
              kind: DependencyKind.compile));
        }
      }
    }
    if (usesNetworkProbe(blueprint)) {
      for (final module in [
        'zero-net-probe',
        'zero-net',
        'zero-protocol-json',
        'zero-runtime-bootstrap'
      ]) {
        nodes.add(DependencyNode(id: 'module.$module', kind: 'module'));
        for (final contract in contracts) {
          edges.add(DependencyEdge(
              from: 'module.$module',
              to: contract.id,
              kind: DependencyKind.compile));
        }
      }
    }
    _addRepositoryNodes(blueprint, nodes);
    _addDeploymentDependencies(
        blueprint, serviceAssembly, nodes, edges, diagnostics);
    for (final binding in dataDomains.bindings) {
      final domainId = 'data.${binding.dataDomainRef}';
      final moduleId = 'module.${binding.moduleId}';
      nodes.add(DependencyNode(
          id: domainId,
          kind: 'data-domain',
          sourceRef: binding.implementationRef));
      nodes.add(DependencyNode(id: moduleId, kind: 'module'));
      edges.add(DependencyEdge(
          from: moduleId, to: domainId, kind: DependencyKind.compile));
      if (dataDomains.httpEnabled) {
        nodes.add(const DependencyNode(
            id: 'module.zero-data-json-http', kind: 'module'));
        edges.add(DependencyEdge(
            from: 'module.zero-data-json-http',
            to: domainId,
            kind: DependencyKind.compile));
      }
      if (binding.componentRef != null) {
        final componentId = 'component.${binding.componentRef}';
        nodes.add(DependencyNode(id: componentId, kind: 'component'));
        edges.add(DependencyEdge(
            from: componentId, to: domainId, kind: DependencyKind.runtime));
        final component = blueprint.architecture.components
            .where((item) => item.id == binding.componentRef)
            .firstOrNull;
        final dependencies = component?.attributes['dependencies'];
        if (dependencies is List) {
          for (final dependency in dependencies.whereType<String>()) {
            final dependencyId = 'component.$dependency';
            nodes.add(DependencyNode(id: dependencyId, kind: 'component'));
            edges.add(DependencyEdge(
              from: dependencyId,
              to: componentId,
              kind: DependencyKind.runtime,
            ));
          }
        }
      }
    }
    return _finishDependencyPlan(nodes, edges, diagnostics);
  }

  void _addBindingDependencies(
    List<CapabilityContract> contracts,
    List<ArtifactSource> artifacts,
    List<ProviderBinding> bindings,
    List<DependencyNode> nodes,
    List<DependencyEdge> edges,
    List<Diagnostic> diagnostics,
  ) {
    for (final binding in bindings) {
      if (!contracts.any((contract) => contract.id == binding.contractRef)) {
        continue;
      }
      final providerId = 'provider.${binding.providerId}';
      nodes.add(
        DependencyNode(
          id: providerId,
          kind: 'provider',
          sourceRef: binding.artifactRef,
        ),
      );
      final moduleId =
          binding.moduleId == null ? null : 'module.${binding.moduleId}';
      if (moduleId != null) {
        nodes.add(DependencyNode(id: moduleId, kind: 'module'));
        edges.add(
          DependencyEdge(
            from: moduleId,
            to: providerId,
            kind: DependencyKind.compile,
          ),
        );
      }
      edges.add(DependencyEdge(
        from: providerId,
        to: binding.contractRef,
        kind: DependencyKind.compile,
      ));
      if (binding.artifactRef != null &&
          !artifacts.any((artifact) => artifact.id == binding.artifactRef)) {
        diagnostics.add(
          Diagnostic(
            code: 'RULE-13',
            severity: DiagnosticSeverity.error,
            path: 'bindings.${binding.contractRef}.artifactRef',
            relatedIds: [binding.contractRef, binding.artifactRef!],
            explanation: 'provider 绑定引用了未声明的 artifact。',
            suggestions: const ['声明来源 artifact 或修正 artifactRef。'],
            blocking: true,
          ),
        );
      } else if (binding.artifactRef != null) {
        edges.add(
          DependencyEdge(
            from: 'artifact.${binding.artifactRef}',
            to: moduleId ?? providerId,
            kind: DependencyKind.compile,
          ),
        );
      }
    }
  }

  void _addArtifactDependencies(
    List<ArtifactSource> artifacts,
    List<DependencyNode> nodes,
    List<DependencyEdge> edges,
  ) {
    for (final artifact in artifacts) {
      nodes.add(
        DependencyNode(
          id: 'artifact.${artifact.id}',
          kind: 'artifact',
          sourceRef: artifact.id,
        ),
      );
      if (artifact.kind == SourceKind.maven && artifact.repositoryId != null) {
        nodes.add(
          DependencyNode(
            id: 'repository.${artifact.repositoryId}',
            kind: 'repository',
            sourceRef: artifact.repositoryId,
          ),
        );
        edges.add(
          DependencyEdge(
            from: 'repository.${artifact.repositoryId}',
            to: 'artifact.${artifact.id}',
            kind: DependencyKind.runtime,
          ),
        );
      }
    }
  }

  void _addRepositoryNodes(
    BlueprintDocument blueprint,
    List<DependencyNode> nodes,
  ) {
    for (final repository in blueprint.repositories) {
      nodes.add(
        DependencyNode(
          id: 'repository.${repository.id}',
          kind: 'repository',
          sourceRef: repository.id,
        ),
      );
    }
  }

  void _addDeploymentDependencies(
    BlueprintDocument blueprint,
    ServiceAssemblyPlan? serviceAssembly,
    List<DependencyNode> nodes,
    List<DependencyEdge> edges,
    List<Diagnostic> diagnostics,
  ) {
    final deploymentIds = {
      for (final deployment in blueprint.architecture.deployments)
        deployment.id,
    };
    for (final deployment in blueprint.architecture.deployments) {
      nodes.add(DependencyNode(id: deployment.id, kind: 'deployment'));
      _addLifecycleReferences(
        blueprint: blueprint,
        deployment: deployment,
        rawValue: deployment.attributes['startAfterRefs'],
        field: 'startAfterRefs',
        kind: DependencyKind.startBefore,
        edges: edges,
        diagnostics: diagnostics,
      );
      _addLifecycleReferences(
        blueprint: blueprint,
        deployment: deployment,
        rawValue: deployment.attributes['readyAfterRefs'],
        field: 'readyAfterRefs',
        kind: DependencyKind.readyBefore,
        edges: edges,
        diagnostics: diagnostics,
      );
    }

    final explicitPairs = <String>{
      for (final edge in edges)
        if (edge.kind == DependencyKind.startBefore &&
            deploymentIds.contains(edge.from) &&
            deploymentIds.contains(edge.to))
          '${edge.from}|${edge.to}',
    };
    var hasDeploymentStartEdge = explicitPairs.isNotEmpty;
    for (final derived
        in derivedDeploymentStartDependencies(blueprint.architecture)) {
      if (derived.ambiguous) {
        diagnostics.add(
          Diagnostic(
            code: 'LIFECYCLE-02',
            severity: DiagnosticSeverity.gap,
            path: 'lifecycle.startOrder',
            relatedIds: derived.linkRefs,
            explanation: '部署 ${derived.beforeRef} 与 ${derived.afterRef} 之间存在'
                '双向服务器链路，无法从方向推断启动先后；当前排序不能当作'
                '生命周期事实。',
            suggestions: const [
              '显式声明 startAfterRefs，或把双向调用拆成明确的单向启动依赖。',
            ],
            blocking: false,
          ),
        );
        continue;
      }
      final forward = '${derived.beforeRef}|${derived.afterRef}';
      final reverse = '${derived.afterRef}|${derived.beforeRef}';
      if (explicitPairs.contains(forward) || explicitPairs.contains(reverse)) {
        continue;
      }
      diagnostics.add(
        Diagnostic(
          code: 'LIFECYCLE-03',
          severity: DiagnosticSeverity.gap,
          path: 'lifecycle.startOrder',
          relatedIds: derived.linkRefs,
          explanation: '部署 ${derived.afterRef} 调用 ${derived.beforeRef}，'
              '这只描述业务通信方向，不能自动推断进程启动先后。',
          suggestions: const [
            '需要先后关系时，在依赖方声明 startAfterRefs；需要业务可用条件时声明 readyAfterRefs。',
          ],
          blocking: false,
        ),
      );
    }
    if (!hasDeploymentStartEdge && deploymentIds.length > 1) {
      final independentServices =
          serviceAssembly?.valid == true && blueprint.architecture.links.isEmpty;
      diagnostics.add(
        Diagnostic(
          code: 'LIFECYCLE-01',
          severity: independentServices
              ? DiagnosticSeverity.info
              : DiagnosticSeverity.gap,
          path: 'lifecycle.startOrder',
          relatedIds: deploymentIds.toList()..sort(),
          explanation: independentServices
              ? '${deploymentIds.length} 个服务进程独立启动和关闭，当前没有跨进程调用或启动依赖；清单排序仅用于展示。'
              : '${deploymentIds.length} 个部署单元之间尚未明确启动依赖；当前清单排序不能当作启停顺序。',
          suggestions: independentServices
              ? const ['按生成说明分别启动所需进程；不需要为独立服务添加虚构的先后关系。']
              : const ['确有启动先后要求时，在详细配置声明 startAfterRefs；业务调用链路不会自动变成启动依赖。'],
          blocking: false,
        ),
      );
    }
  }

  void _addLifecycleReferences({
    required BlueprintDocument blueprint,
    required BlueprintObject deployment,
    required Object? rawValue,
    required String field,
    required DependencyKind kind,
    required List<DependencyEdge> edges,
    required List<Diagnostic> diagnostics,
  }) {
    final references =
        rawValue is List ? rawValue.whereType<String>() : const <String>[];
    final deploymentIds = {
      for (final item in blueprint.architecture.deployments) item.id,
    };
    for (final dependencyRef in references) {
      if (!deploymentIds.contains(dependencyRef)) {
        diagnostics.add(
          Diagnostic(
            code: 'RULE-01',
            severity: DiagnosticSeverity.error,
            path: 'architecture.deployments.${deployment.id}.$field',
            relatedIds: [deployment.id, dependencyRef],
            explanation: '$field 引用了不存在的部署单元。',
            suggestions: const ['修正依赖 ID 或创建部署单元。'],
            blocking: true,
          ),
        );
        continue;
      }
      edges.add(
        DependencyEdge(
          from: dependencyRef,
          to: deployment.id,
          kind: kind,
        ),
      );
    }
  }

  DependencyPlan _finishDependencyPlan(
    List<DependencyNode> nodes,
    List<DependencyEdge> edges,
    List<Diagnostic> diagnostics,
  ) {
    final uniqueNodes = <String, DependencyNode>{};
    for (final node in nodes) {
      final existing = uniqueNodes[node.id];
      if (existing == null) {
        uniqueNodes[node.id] = node;
      } else if (existing.kind != node.kind ||
          existing.sourceRef != node.sourceRef) {
        diagnostics.add(
          Diagnostic(
            code: 'RULE-01',
            severity: DiagnosticSeverity.error,
            path: 'dependencies.nodes.${node.id}',
            relatedIds: [node.id],
            explanation: '依赖节点 ID 冲突：不同类型或来源不能共用同一 ID。',
            suggestions: const ['调整对象 ID，确保来源前缀后的全局唯一性。'],
            blocking: true,
          ),
        );
      }
    }
    final uniqueEdges = <String, DependencyEdge>{
      for (final edge in edges)
        '${edge.from}:${edge.to}:${edge.kind.name}': edge,
    }.values.toList()
      ..sort(
        (a, b) => '${a.from}:${a.to}:${a.kind.name}'.compareTo(
          '${b.from}:${b.to}:${b.kind.name}',
        ),
      );
    final order = _topologicalOrder(
      uniqueNodes.keys.toList()..sort(),
      // 就绪发生在进程启动之后，不能与启动边压缩为同一个节点顺序。
      // 就绪阶段单独在生命周期计划中排序并检查循环。
      uniqueEdges
          .where((edge) => edge.kind != DependencyKind.readyBefore)
          .toList(),
    );
    if (order.length != uniqueNodes.length) {
      diagnostics.add(
        const Diagnostic(
          code: 'RULE-16',
          severity: DiagnosticSeverity.error,
          path: 'dependencies',
          explanation: '依赖 DAG 存在循环，无法生成确定的启动顺序。',
          suggestions: ['拆分启动依赖和运行时事件依赖。'],
          blocking: true,
        ),
      );
    }
    return DependencyPlan(
      nodes: uniqueNodes.values.toList()..sort((a, b) => a.id.compareTo(b.id)),
      edges: uniqueEdges,
      order: order,
    );
  }

  List<String> _topologicalOrder(List<String> ids, List<DependencyEdge> edges) {
    final indegree = {for (final id in ids) id: 0};
    final next = {for (final id in ids) id: <String>[]};
    for (final edge in edges) {
      if (!indegree.containsKey(edge.from) || !indegree.containsKey(edge.to))
        continue;
      next[edge.from]!.add(edge.to);
      indegree[edge.to] = indegree[edge.to]! + 1;
    }
    final queue = ids.where((id) => indegree[id] == 0).toList()..sort();
    final order = <String>[];
    while (queue.isNotEmpty) {
      final current = queue.removeAt(0);
      order.add(current);
      for (final target in next[current]!..sort()) {
        indegree[target] = indegree[target]! - 1;
        if (indegree[target] == 0) {
          queue.add(target);
          queue.sort();
        }
      }
    }
    return order;
  }

  LifecyclePlan _planLifecycle(
    BlueprintDocument blueprint,
    DependencyPlan dependencies,
    List<Diagnostic> diagnostics,
  ) {
    final deployments = blueprint.architecture.deployments
        .map((deployment) => deployment.id)
        .toSet();
    final startOrder = _lifecycleOrder(
      dependencies,
      deployments,
      DependencyKind.startBefore,
    );
    final readyOrder = _readinessOrder(dependencies, deployments);
    final stopOrder = startOrder.reversed.toList();
    final rollback = {
      for (final id in startOrder) id: ['diagnostic.$id', 'release.$id'],
    };
    if (startOrder.length != deployments.length)
      diagnostics.add(
        const Diagnostic(
          code: 'RULE-16',
          severity: DiagnosticSeverity.error,
          path: 'lifecycle.startOrder',
          explanation: '部署节点无法形成完整启动顺序，存在依赖环或悬空边。',
          suggestions: ['检查部署和角色依赖。'],
          blocking: true,
        ),
      );
    if (readyOrder.length != deployments.length &&
        startOrder.length == deployments.length) {
      diagnostics.add(
        const Diagnostic(
          code: 'RULE-16',
          severity: DiagnosticSeverity.error,
          path: 'lifecycle.readyOrder',
          explanation: '部署之间的就绪依赖存在循环，无法形成完整就绪顺序。',
          suggestions: ['检查 readyAfterRefs，避免服务互相等待对方就绪。'],
          blocking: true,
        ),
      );
    }
    return LifecyclePlan(
      startOrder: startOrder,
      readyOrder: readyOrder,
      stopOrder: stopOrder,
      rollback: rollback,
      diagnostics: [
        for (final diagnostic in diagnostics)
          if (diagnostic.code.startsWith('LIFECYCLE-')) diagnostic.explanation,
      ],
    );
  }

  List<String> _lifecycleOrder(
    DependencyPlan dependencies,
    Set<String> deployments,
    DependencyKind kind,
  ) {
    final ids = deployments.toList()..sort();
    final edges = dependencies.edges.where(
      (edge) =>
          deployments.contains(edge.from) &&
          deployments.contains(edge.to) &&
          edge.kind == kind,
    );
    return _topologicalOrder(ids, edges.toList(growable: false));
  }

  /// 每台部署有启动和就绪两个阶段。启动先后不代表就绪先后：
  /// B 先启动、A 后启动，但 B 等待 A 就绪，是合法的执行顺序。
  List<String> _readinessOrder(
    DependencyPlan dependencies,
    Set<String> deployments,
  ) {
    final ids = [
      for (final id in deployments) ...['start:$id', 'ready:$id'],
    ]..sort();
    final edges = [
      for (final id in deployments)
        DependencyEdge(
          from: 'start:$id',
          to: 'ready:$id',
          kind: DependencyKind.readyBefore,
        ),
      for (final edge in dependencies.edges)
        if (deployments.contains(edge.from) &&
            deployments.contains(edge.to) &&
            (edge.kind == DependencyKind.startBefore ||
                edge.kind == DependencyKind.readyBefore))
          DependencyEdge(
            from:
                '${edge.kind == DependencyKind.startBefore ? 'start' : 'ready'}:${edge.from}',
            to: '${edge.kind == DependencyKind.startBefore ? 'start' : 'ready'}:${edge.to}',
            kind: edge.kind,
          ),
    ];
    return [
      for (final id in _topologicalOrder(ids, edges))
        if (id.startsWith('ready:')) id.substring('ready:'.length),
    ];
  }

  GenerationPlan _planGeneration(
    BlueprintDocument blueprint,
    List<CapabilityContract> contracts,
    List<GapTask> gaps,
    List<Diagnostic> diagnostics,
  ) {
    final files = const PlanningFilePlanner().files(contracts);
    return GenerationPlan(
      files: files,
      taskOrder: [
        'plan.requirement-graph',
        'plan.architecture-blueprint',
        'plan.assembly-graph',
        ...contracts.map((contract) => 'plan.${contract.id}'),
        'plan.sources-and-dependencies',
        'plan.resources-and-lifecycle',
        'plan.gaps',
        'plan.protocol-client',
      ],
      verificationCommands: const [],
      gapRefs: gaps.map((gap) => gap.id).toList(),
      generationAllowed: false,
    );
  }
}
