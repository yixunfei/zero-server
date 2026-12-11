import 'package:prototype_domain/prototype_domain.dart';
import 'config_csv_schema.dart' show configCsvSame;

/// Unique declaration shared by assembly, requirement association and UI tracing.
class ServiceCapabilityContract {
  final ServiceDesign service;
  final OnlineCapability feature;
  final CapabilityContract contract;

  const ServiceCapabilityContract(this.service, this.feature, this.contract);
}

/// Association with the actual selected contract; does not certify free text or execute cases.
class ServiceRequirementEntry {
  final RequirementNode requirement;
  final ServiceRequirementIntent? intent;
  final ServiceCapabilityContract? declaration;

  /// Cases whose requirementRef names this node; valid entries have exact bidirectional references.
  final List<AcceptanceCase> acceptanceCases;
  final List<Diagnostic> diagnostics;

  ServiceRequirementEntry._(this.requirement, this.intent, this.declaration,
      Iterable<AcceptanceCase> cases, Iterable<Diagnostic> issues)
      : acceptanceCases = List.unmodifiable(cases),
        diagnostics = List.unmodifiable(issues);

  bool get valid => diagnostics.every((issue) => !issue.blocking);
  String get associationStatus => valid ? 'associated' : 'blocked';
  String get textImplementationClaim => 'notEvaluated';
  String get acceptanceExecution => 'notRun';
  bool get requirementSatisfied => false;
  Set<String> get acceptanceKinds =>
      Set.unmodifiable(acceptanceCases.map((item) => item.kind));
  Set<String> get missingAcceptanceKinds => Set.unmodifiable(
      ServiceRequirementResolution.acceptanceKinds.difference(acceptanceKinds));

  Map<String, dynamic> toJson() => {
        'requirementId': requirement.id,
        'description': requirement.description,
        'decision': requirement.decision.name,
        'ownerRef': requirement.ownerRef,
        'mode': intent?.mode.name,
        'capability': intent?.capability.name,
        'serviceId': declaration?.service.id,
        'contractRef': declaration?.contract.id,
        'stateOwnerRef': declaration?.contract.stateOwnerRef,
        'associationStatus': associationStatus,
        'textImplementationClaim': textImplementationClaim,
        'acceptanceExecution': acceptanceExecution,
        'requirementSatisfied': requirementSatisfied,
        'acceptanceRefs': requirement.acceptanceRefs,
        'acceptanceCases': [
          for (final item in acceptanceCases)
            {...item.toJson(), 'execution': 'notRun'}
        ],
        'missingAcceptanceKinds': missingAcceptanceKinds.toList(),
        'diagnostics': diagnostics.map((item) => item.toJson()).toList(),
      };
}

/// Pure resolution over already parsed declarations, without recursive plan resolution or resource acquisition.
class ServiceRequirementResolution {
  static const acceptanceKinds = {
    'positive',
    'invalid',
    'duplicate',
    'recovery',
    'unknownResult'
  };
  final List<ServiceRequirementEntry> entries;
  final List<Diagnostic> diagnostics;

  /// Ambiguous duplicate node IDs are deliberately excluded from this lookup.
  final Map<String, ServiceRequirementEntry> byRequirementId;

  const ServiceRequirementResolution.empty()
      : entries = const [],
        diagnostics = const [],
        byRequirementId = const {};

  ServiceRequirementResolution._(
      List<ServiceRequirementEntry> rows, List<Diagnostic> issues)
      : entries = List.unmodifiable(rows),
        diagnostics = List.unmodifiable(issues),
        byRequirementId = _uniqueRows(rows);

  static Map<String, ServiceRequirementEntry> _uniqueRows(
      List<ServiceRequirementEntry> rows) {
    final counts = <String, int>{};
    for (final row in rows) {
      counts.update(row.requirement.id, (n) => n + 1, ifAbsent: () => 1);
    }
    return Map.unmodifiable({
      for (final row in rows)
        if (counts[row.requirement.id] == 1) row.requirement.id: row
    });
  }

  bool get valid => diagnostics.every((issue) => !issue.blocking);

  factory ServiceRequirementResolution.resolve({
    required RequirementGraph graph,
    required List<ServiceCapabilityContract> declarations,
    required Map<String, BlueprintObject> dataDomains,
  }) =>
      _RequirementResolver(graph, declarations, dataDomains).resolve();

  Map<String, dynamic> toJson() => {
        'schema': 'zero.service-requirements.v1',
        'valid': valid,
        'textImplementationClaim': 'notEvaluated',
        'acceptanceExecution': 'notRun',
        'requirementSatisfied': false,
        'entries': entries.map((entry) => entry.toJson()).toList(),
        'diagnostics': diagnostics.map((issue) => issue.toJson()).toList(),
      };
}

class _RequirementResolver {
  final RequirementGraph graph;
  final Map<String, BlueprintObject> dataDomains;
  final owners = <String, Set<ServiceDesign>>{};
  final declarations =
      <(String, OnlineCapability), List<ServiceCapabilityContract>>{};
  final nodeIds = <String, int>{};
  final cases = <String, List<AcceptanceCase>>{};
  final casesByNode = <String, List<AcceptanceCase>>{};
  final diagnostics = <Diagnostic>[];
  final byNode = <String, List<Diagnostic>>{};
  final intents = <String, ServiceRequirementIntent>{};
  final associated = <String, ServiceCapabilityContract>{};

  _RequirementResolver(
      this.graph, List<ServiceCapabilityContract> source, this.dataDomains) {
    for (final declaration in source) {
      owners
          .putIfAbsent(declaration.service.id, () => {})
          .add(declaration.service);
      declarations.putIfAbsent((declaration.service.id, declaration.feature),
          () => []).add(declaration);
    }
    for (final node in graph.nodes) {
      nodeIds.update(node.id, (count) => count + 1, ifAbsent: () => 1);
    }
    for (final item in graph.acceptanceCases) {
      cases.putIfAbsent(item.id, () => []).add(item);
      casesByNode.putIfAbsent(item.requirementRef, () => []).add(item);
    }
  }

  ServiceRequirementResolution resolve() {
    for (final node in graph.nodes) {
      _node(node);
    }
    _graph();
    return ServiceRequirementResolution._([
      for (final node in graph.nodes)
        ServiceRequirementEntry._(
            _snapshotRequirement(node),
            nodeIds[node.id] == 1 ? intents[node.id] : null,
            nodeIds[node.id] == 1 ? associated[node.id] : null,
            (casesByNode[node.id] ?? const [])
                .map((item) => AcceptanceCase.fromJson(item.toJson())),
            byNode[node.id] ?? const []),
    ], diagnostics);
  }

  RequirementNode _snapshotRequirement(RequirementNode node) => RequirementNode(
      id: node.id,
      description: node.description,
      decision: node.decision,
      ownerRef: node.ownerRef,
      stateRefs: List.unmodifiable(node.stateRefs),
      constraintRefs: List.unmodifiable(node.constraintRefs),
      acceptanceRefs: List.unmodifiable(node.acceptanceRefs),
      attributes: Map.unmodifiable({
        for (final entry in node.attributes.entries)
          entry.key: _snapshotAttribute(entry.value)
      }));

  Object? _snapshotAttribute(Object? value) {
    if (value is List) return List.unmodifiable(value.map(_snapshotAttribute));
    if (value is Map)
      return Map.unmodifiable({
        for (final entry in value.entries)
          entry.key: _snapshotAttribute(entry.value)
      });
    return value;
  }

  void reject(String code, String path, String message,
      {Iterable<String> nodes = const [],
      Iterable<String> related = const [],
      List<String> suggestions = const []}) {
    final issue = Diagnostic(
        code: 'REQUIREMENT-BINDING-$code',
        severity: DiagnosticSeverity.error,
        path: path,
        explanation: message,
        relatedIds: List.unmodifiable({...nodes, ...related}),
        suggestions: suggestions,
        blocking: true);
    diagnostics.add(issue);
    for (final node in nodes.toSet()) {
      byNode.putIfAbsent(node, () => []).add(issue);
    }
  }

  void _node(RequirementNode node) {
    final base = 'requirements.nodes.${node.id}';
    void bad(String code, String field, String message) =>
        reject(code, field.isEmpty ? base : '$base.$field', message,
            nodes: [node.id]);
    if (node.id.trim().isEmpty || nodeIds[node.id] != 1) {
      bad('ID', 'id', '需求 ID 必须非空且唯一；不能从重复节点选择一个关联。');
    }
    if (node.description.trim().isEmpty) {
      bad('DESCRIPTION', 'description', '请记录这条需求的业务意图。');
    }
    if (node.decision != DecisionState.confirmed) {
      bad('DECISION', 'decision', '需求意图尚未确认；暂缓或排除状态不自动视为本次需求已满足。');
    }
    for (final key in node.attributes.keys.where((key) =>
        key != ServiceRequirementIntent.attributeKey && key != 'contract')) {
      bad(
          'ATTRIBUTE',
          'attributes.$key',
          key == 'verticalCapabilityRef'
              ? '旧垂直能力引用不能替代服务能力关联；原引用保留，需要明确迁移。'
              : '这项需求属性没有本次装配的解释器；保留输入，不能静默视为已生效。');
    }
    ServiceRequirementIntent? intent;
    try {
      intent = ServiceRequirementIntent.read(node);
    } on FormatException catch (failure) {
      if (failure is ServiceRequirementFormatException &&
          failure.fields.isNotEmpty) {
        for (final field in failure.fields) {
          bad('INTENT', 'attributes.serviceRequirement.$field',
              failure.message);
        }
      } else {
        bad('INTENT', 'attributes.serviceRequirement', failure.message);
      }
    }
    if (!node.attributes.containsKey(ServiceRequirementIntent.attributeKey)) {
      bad('INTENT', 'attributes.serviceRequirement',
          '请选择需求用途和需要关联的已选服务能力，不从描述猜测。');
    }
    if (intent != null) {
      intents[node.id] = intent;
    }
    final owner = node.ownerRef;
    final validOwner = owner != null && owners[owner]?.length == 1;
    if (!validOwner) {
      bad('OWNER', 'ownerRef', '请指定唯一实际服务职责；组件、进程、数据域或失效引用不是该服务 owner。');
    }
    ServiceCapabilityContract? declaration;
    if (validOwner && intent != null) {
      final selected = declarations[(owner, intent.capability)] ?? const [];
      if (selected.length != 1) {
        bad('CAPABILITY', 'attributes.serviceRequirement.capability',
            '关联能力没有由该服务唯一承担；能力移除后原需求和验收仍保留。');
      } else {
        declaration = selected.single;
        associated[node.id] = declaration;
      }
    }
    if (intent?.mode == ServiceRequirementMode.runtimeRule) {
      bad('RUNTIME-GAP', 'attributes.serviceRequirement.mode',
          '新增运行规则尚无本次可执行规则绑定；需实现 ServiceBusiness/ServiceRules 对应规则并验证，关联和确认不会生成规则。');
    }
    _stateAndConstraints(node, declaration);
    _contract(node, declaration);
    _acceptance(node);
  }

  void _stateAndConstraints(
      RequirementNode node, ServiceCapabilityContract? declaration) {
    final allowed = <String>{
      if (declaration != null) declaration.service.id,
      if (declaration?.feature == OnlineCapability.userData &&
          dataDomains[node.ownerRef] != null)
        dataDomains[node.ownerRef]!.id,
    };
    final seen = <String>{};
    for (var index = 0; index < node.stateRefs.length; index++) {
      final value = node.stateRefs[index];
      if (!allowed.contains(value) || !seen.add(value)) {
        reject('STATE', 'requirements.nodes.${node.id}.stateRefs[$index]',
            '状态引用必须唯一并指向该服务或其实际用户数据域；state 前缀不代表已取得状态资源。',
            nodes: [node.id], related: [value]);
      }
    }
    for (var index = 0; index < node.constraintRefs.length; index++) {
      reject(
          'CONSTRAINT',
          'requirements.nodes.${node.id}.constraintRefs[$index]',
          '该约束尚无本次运行解释器；请在共享参数入口配置实际值，或保留需要实现的业务规则。',
          nodes: [node.id],
          related: [node.constraintRefs[index]]);
    }
  }

  void _contract(RequirementNode node, ServiceCapabilityContract? declaration) {
    if (!node.attributes.containsKey('contract')) return;
    final raw = node.attributes['contract'];
    final base = 'requirements.nodes.${node.id}.attributes.contract';
    void bad(String suffix, String message) =>
        reject('CONTRACT', suffix.isEmpty ? base : '$base.$suffix', message,
            nodes: [node.id]);
    if (raw is! Map) {
      bad('', '契约一致性声明必须是对象，不是新的运行覆盖。');
      return;
    }
    final expected = declaration?.contract.toJson();
    const fields = {
      'inputs',
      'outputs',
      'executionDomainRef',
      'failurePolicy',
      'resourceBudget'
    };
    for (final field in raw.keys) {
      if (!fields.contains(field)) {
        bad('$field', '未知契约字段不能被静默忽略。');
        continue;
      }
      if (expected == null) {
        bad('$field', '先修复服务能力关联，才能核对实际派生契约。');
        continue;
      }
      if (field == 'failurePolicy' || field == 'resourceBudget') {
        final values = raw[field];
        if (values is! Map) {
          bad('$field', '声明必须为已存在契约键值的对象。');
          continue;
        }
        final actual = expected[field] as Map;
        for (final key in values.keys) {
          if (!actual.containsKey(key) ||
              !configCsvSame(actual[key], values[key])) {
            bad('$field.$key', '声明与实际策略或最终有效参数不一致；修改共享配置或实现，不能在文字需求中覆盖运行值。');
          }
        }
      } else if (!configCsvSame(expected[field], raw[field])) {
        bad('$field', '声明必须与该服务已选能力的真实契约一致，不会根据文字重写输入、输出或执行域。');
      }
    }
  }

  void _acceptance(RequirementNode node) {
    final base = 'requirements.nodes.${node.id}.acceptanceRefs';
    final refs = <String>{};
    for (var index = 0; index < node.acceptanceRefs.length; index++) {
      final ref = node.acceptanceRefs[index];
      final matches = cases[ref] ?? const [];
      if (!refs.add(ref) ||
          matches.length != 1 ||
          matches.single.requirementRef != node.id) {
        reject('ACCEPTANCE', '$base[$index]', '验收引用必须唯一、存在且归属当前需求，不能借用其他需求的案例。',
            nodes: [node.id], related: [ref]);
      }
    }
    if (refs.isEmpty) {
      reject('ACCEPTANCE', base, '至少记录一项完整业务验收计划；填写案例不表示已经执行。',
          nodes: [node.id]);
    }
    for (final item in casesByNode[node.id] ?? const <AcceptanceCase>[]) {
      final casePath = 'requirements.acceptanceCases.${item.id}';
      if (!refs.contains(item.id)) {
        reject('ACCEPTANCE', '$casePath.requirementRef',
            '案例归属当前需求但未被其 acceptanceRefs 引用，须修复双向关联。',
            nodes: [node.id], related: [item.id]);
      }
      if (item.title.trim().isEmpty ||
          item.steps.isEmpty ||
          item.assertions.isEmpty ||
          item.steps.any((value) => value.trim().isEmpty) ||
          item.assertions.any((value) => value.trim().isEmpty)) {
        reject('ACCEPTANCE', casePath, '案例标题、步骤和断言必须完整且非空；不自动生成通过结果。',
            nodes: [node.id], related: [item.id]);
      }
      if (!ServiceRequirementResolution.acceptanceKinds.contains(item.kind)) {
        reject('ACCEPTANCE', '$casePath.kind', '未知验收类型；原输入保留，不能默认归为正常流程。',
            nodes: [node.id], related: [item.id]);
      }
    }
  }

  void _graph() {
    for (final entry in cases.entries) {
      if (entry.key.trim().isEmpty ||
          entry.value.length != 1 ||
          nodeIds.containsKey(entry.key)) {
        reject('ACCEPTANCE', 'requirements.acceptanceCases.${entry.key}.id',
            '验收 ID 必须非空、唯一且不与需求 ID 冲突。',
            nodes: entry.value.map((item) => item.requirementRef),
            related: [entry.key]);
      }
      for (final item
          in entry.value.where((item) => nodeIds[item.requirementRef] != 1)) {
        reject(
            'ACCEPTANCE',
            'requirements.acceptanceCases.${item.id}.requirementRef',
            '案例必须引用唯一现有需求，不能保留无归属的案例而报告完整。',
            related: [item.id, item.requirementRef]);
      }
    }
    for (var index = 0; index < graph.edges.length; index++) {
      final edge = graph.edges[index];
      final known = nodeIds[edge.from] == 1 && nodeIds[edge.to] == 1;
      reject(
          'FLOW',
          'requirements.edges[$index]',
          known
              ? '该需求关系没有生成业务编排；顺序、失败分支和依赖不能只作为已生效的文字忽略。'
              : '需求关系必须引用唯一现有节点；原关系保留，不静默删除。',
          nodes: [edge.from, edge.to]);
    }
    for (var index = 0; index < graph.openQuestionRefs.length; index++) {
      reject('QUESTION', 'requirements.openQuestionRefs[$index]',
          '该待确认问题仍未解决，需求关联不能覆盖它。',
          related: [graph.openQuestionRefs[index]]);
    }
  }
}
