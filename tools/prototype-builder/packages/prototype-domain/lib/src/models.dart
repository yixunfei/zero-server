import 'dart:collection';

import 'architecture_port.dart';
import 'configuration_scopes.dart';
import 'monitor_blueprint_input.dart';
import 'gm_blueprint_input.dart';
import 'module_instance.dart';

/// Four independent lifecycle dimensions are intentionally not collapsed.
enum DecisionState { pending, confirmed, deferred, excluded }

enum ToolCapabilityState {
  browsable,
  editable,
  validatable,
  savable,
  plannable,
}

enum ImplementationState {
  absent,
  contractExists,
  providerBound,
  outputImplemented,
}

enum VerificationState {
  generatable,
  built,
  started,
  scenarioPassed,
  requirementsPassed,
}

enum DiagnosticSeverity { error, warning, gap, question, info }

enum SelectionRelation {
  single,
  multi,
  repeatSingle,
  repeatMulti,
  graph,
  value,
  derived,
}

enum ScopeKind {
  project,
  realm,
  role,
  deployment,
  instanceGroup,
  endpoint,
  link,
  dataDomain,
  configSet,
  executionDomain,
  task,
  environment,

  /// 角色放置作用域：一个角色落在哪个部署、哪个区域、以什么状态所有权运行。
  placement,

  /// 消息契约作用域：一条消息族拥有语义、交付、顺序、幂等和重试 owner。
  message,

  /// 通用组件作用域：数据库、缓存、消息代理、观测后端等可放置组件。
  component,
}

enum SourceKind { local, github, maven, inline, generated }

enum FileOwner { generated, user, shared }

enum DependencyKind {
  compile,
  runtime,
  test,
  generateBefore,
  startBefore,

  /// 服务已启动后，仍需等待另一部署完成就绪检查。
  readyBefore,
  stopAfter,
}

String _enumName(Object? value) => value.toString().split('.').last;

T _enumValue<T>(Iterable<T> values, String name) {
  return values.firstWhere(
    (value) => _enumName(value) == name,
    orElse: () => throw FormatException('Unknown enum value: $name'),
  );
}

Map<String, dynamic> _copyMap(Map<String, dynamic> value) =>
    Map<String, dynamic>.unmodifiable(value);

List<T> _copyList<T>(Iterable<T> value) => List<T>.unmodifiable(value);

/// Shared status for every catalog, blueprint and generated object.
class ObjectStatus {
  final DecisionState decision;
  final ToolCapabilityState tool;
  final ImplementationState implementation;
  final VerificationState verification;

  const ObjectStatus({
    this.decision = DecisionState.pending,
    this.tool = ToolCapabilityState.browsable,
    this.implementation = ImplementationState.absent,
    this.verification = VerificationState.generatable,
  });

  Map<String, dynamic> toJson() => {
        'decision': _enumName(decision),
        'tool': _enumName(tool),
        'implementation': _enumName(implementation),
        'verification': _enumName(verification),
      };

  factory ObjectStatus.fromJson(Map<String, dynamic> json) => ObjectStatus(
        decision: _enumValue(
          DecisionState.values,
          json['decision'] as String? ?? 'pending',
        ),
        tool: _enumValue(
          ToolCapabilityState.values,
          json['tool'] as String? ?? 'browsable',
        ),
        implementation: _enumValue(
          ImplementationState.values,
          json['implementation'] as String? ?? 'absent',
        ),
        verification: _enumValue(
          VerificationState.values,
          json['verification'] as String? ?? 'generatable',
        ),
      );
}

/// A stable object identifier. Display names never participate in references.
class BlueprintObject {
  final String id;
  final String kind;
  final String name;
  final ScopeKind scope;
  final String? scopeRef;
  final List<String> refs;
  final Map<String, dynamic> attributes;
  final ObjectStatus status;

  const BlueprintObject({
    required this.id,
    required this.kind,
    required this.name,
    required this.scope,
    this.scopeRef,
    this.refs = const [],
    this.attributes = const {},
    this.status = const ObjectStatus(),
  });

  BlueprintObject copyWith({
    String? id,
    String? kind,
    String? name,
    ScopeKind? scope,
    String? scopeRef,
    List<String>? refs,
    Map<String, dynamic>? attributes,
    ObjectStatus? status,
  }) =>
      BlueprintObject(
        id: id ?? this.id,
        kind: kind ?? this.kind,
        name: name ?? this.name,
        scope: scope ?? this.scope,
        scopeRef: scopeRef ?? this.scopeRef,
        refs: refs ?? this.refs,
        attributes: attributes ?? this.attributes,
        status: status ?? this.status,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'name': name,
        'scope': _enumName(scope),
        if (scopeRef != null) 'scopeRef': scopeRef,
        'refs': refs,
        'attributes': attributes,
        'status': status.toJson(),
      };

  factory BlueprintObject.fromJson(Map<String, dynamic> json) =>
      BlueprintObject(
        id: json['id'] as String,
        kind: json['kind'] as String,
        name: json['name'] as String? ?? json['id'] as String,
        scope: _enumValue(
          ScopeKind.values,
          json['scope'] as String? ?? 'project',
        ),
        scopeRef: json['scopeRef'] as String?,
        refs: _copyList(
          (json['refs'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        attributes: _copyMap(
          Map<String, dynamic>.from(json['attributes'] as Map? ?? const {}),
        ),
        status: ObjectStatus.fromJson(
          Map<String, dynamic>.from(json['status'] as Map? ?? const {}),
        ),
      );
}

class ProjectSpec {
  final String id;
  final String name;
  final String? description;
  final Map<String, dynamic> coordinates;
  final ObjectStatus status;

  const ProjectSpec({
    required this.id,
    required this.name,
    this.description,
    this.coordinates = const {},
    this.status = const ObjectStatus(),
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (description != null) 'description': description,
        'coordinates': coordinates,
        'status': status.toJson(),
      };

  factory ProjectSpec.fromJson(Map<String, dynamic> json) => ProjectSpec(
        id: json['id'] as String,
        name: json['name'] as String,
        description: json['description'] as String?,
        coordinates: _copyMap(
          Map<String, dynamic>.from(json['coordinates'] as Map? ?? const {}),
        ),
        status: ObjectStatus.fromJson(
          Map<String, dynamic>.from(json['status'] as Map? ?? const {}),
        ),
      );
}

class RequirementNode {
  final String id;
  final String description;
  final DecisionState decision;
  final String? ownerRef;
  final List<String> stateRefs;
  final List<String> constraintRefs;
  final List<String> acceptanceRefs;
  final Map<String, dynamic> attributes;

  const RequirementNode({
    required this.id,
    required this.description,
    this.decision = DecisionState.pending,
    this.ownerRef,
    this.stateRefs = const [],
    this.constraintRefs = const [],
    this.acceptanceRefs = const [],
    this.attributes = const {},
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'description': description,
        'decision': _enumName(decision),
        if (ownerRef != null) 'ownerRef': ownerRef,
        'stateRefs': stateRefs,
        'constraintRefs': constraintRefs,
        'acceptanceRefs': acceptanceRefs,
        'attributes': attributes,
      };

  factory RequirementNode.fromJson(Map<String, dynamic> json) =>
      RequirementNode(
        id: json['id'] as String,
        description: json['description'] as String,
        decision: _enumValue(
          DecisionState.values,
          json['decision'] as String? ?? 'pending',
        ),
        ownerRef: json['ownerRef'] as String?,
        stateRefs: _copyList(
          (json['stateRefs'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        constraintRefs: _copyList(
          (json['constraintRefs'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        acceptanceRefs: _copyList(
          (json['acceptanceRefs'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        attributes: _copyMap(
          Map<String, dynamic>.from(json['attributes'] as Map? ?? const {}),
        ),
      );
}

class RequirementEdge {
  final String from;
  final String to;
  final String relation;
  final String? condition;

  const RequirementEdge({
    required this.from,
    required this.to,
    required this.relation,
    this.condition,
  });

  Map<String, dynamic> toJson() => {
        'from': from,
        'to': to,
        'relation': relation,
        if (condition != null) 'condition': condition,
      };

  factory RequirementEdge.fromJson(Map<String, dynamic> json) =>
      RequirementEdge(
        from: json['from'] as String,
        to: json['to'] as String,
        relation: json['relation'] as String,
        condition: json['condition'] as String?,
      );
}

class AcceptanceCase {
  final String id;
  final String requirementRef;
  final String title;
  final List<String> steps;
  final List<String> assertions;
  final String kind;

  const AcceptanceCase({
    required this.id,
    required this.requirementRef,
    required this.title,
    this.steps = const [],
    this.assertions = const [],
    this.kind = 'positive',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'requirementRef': requirementRef,
        'title': title,
        'steps': steps,
        'assertions': assertions,
        'kind': kind,
      };

  factory AcceptanceCase.fromJson(Map<String, dynamic> json) => AcceptanceCase(
        id: json['id'] as String,
        requirementRef: json['requirementRef'] as String,
        title: json['title'] as String,
        steps: _copyList(
          (json['steps'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        assertions: _copyList(
          (json['assertions'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        kind: json['kind'] as String? ?? 'positive',
      );
}

class RequirementGraph {
  final String rawDescription;
  final List<RequirementNode> nodes;
  final List<RequirementEdge> edges;
  final List<AcceptanceCase> acceptanceCases;
  final List<String> openQuestionRefs;

  const RequirementGraph({
    this.rawDescription = '',
    this.nodes = const [],
    this.edges = const [],
    this.acceptanceCases = const [],
    this.openQuestionRefs = const [],
  });

  Map<String, dynamic> toJson() => {
        'rawDescription': rawDescription,
        'nodes': nodes.map((e) => e.toJson()).toList(),
        'edges': edges.map((e) => e.toJson()).toList(),
        'acceptanceCases': acceptanceCases.map((e) => e.toJson()).toList(),
        'openQuestionRefs': openQuestionRefs,
      };

  factory RequirementGraph.fromJson(Map<String, dynamic> json) =>
      RequirementGraph(
        rawDescription: json['rawDescription'] as String? ?? '',
        nodes: (json['nodes'] as List<dynamic>? ?? const [])
            .map(
              (e) =>
                  RequirementNode.fromJson(Map<String, dynamic>.from(e as Map)),
            )
            .toList(growable: false),
        edges: (json['edges'] as List<dynamic>? ?? const [])
            .map(
              (e) =>
                  RequirementEdge.fromJson(Map<String, dynamic>.from(e as Map)),
            )
            .toList(growable: false),
        acceptanceCases: (json['acceptanceCases'] as List<dynamic>? ?? const [])
            .map(
              (e) =>
                  AcceptanceCase.fromJson(Map<String, dynamic>.from(e as Map)),
            )
            .toList(growable: false),
        openQuestionRefs: _copyList(
          (json['openQuestionRefs'] as List<dynamic>? ?? const [])
              .cast<String>(),
        ),
      );
}

class ArchitectureBlueprint {
  final List<BlueprintObject> regions;
  final List<BlueprintObject> roles;
  final List<BlueprintObject> deployments;
  final List<BlueprintObject> instanceGroups;
  final List<BlueprintObject> endpoints;
  final List<ArchitecturePort> ports;
  final List<BlueprintObject> links;
  final List<BlueprintObject> protocols;
  final List<BlueprintObject> dataScopes;
  final List<BlueprintObject> dataDomains;
  final List<BlueprintObject> configSets;
  final List<BlueprintObject> executionDomains;
  final List<BlueprintObject> pools;
  final List<BlueprintObject> tasks;
  final List<BlueprintObject> integrations;
  final List<BlueprintObject> environments;

  /// 角色放置：一个角色可以放在多个部署/区域，放置拥有副本、主备和 epoch。
  ///
  /// 旧蓝图没有此列表时按空列表读取；角色内联的 `placements` 属性是
  /// 兼容视图，顶层列表存在时以顶层对象为准。
  final List<BlueprintObject> placements;

  /// 消息契约：拥有业务语义、交付、顺序、幂等、deadline、重试和死信。
  ///
  /// 链路只负责传输，不重新定义交付保证；一个消息可绑定多条链路。
  final List<BlueprintObject> messageContracts;

  /// 通用组件：数据库、缓存、消息代理、对象存储、配置、观测和网关。
  ///
  /// 组件是设计对象，不代表已部署或已绑定真实 provider；自托管组件通过
  /// `deploymentRef` 归属服务器，外部组件通过 `runtime=external` 声明。
  final List<BlueprintObject> components;

  /// 从 schema 2.0.0 起，进程内模块按独立稳定 ID 保存。
  final List<ModuleInstanceSpec> moduleInstances;

  /// 生成期产生的结构诊断；仅存在于内存，不参与 JSON 序列化。
  ///
  /// 生成器用它把“缺失部署目标”“静默回落被拦截”等结果交给组合层；
  /// 持久化蓝图不含此字段，重新导入后由校验器重新推导。
  final List<Diagnostic> diagnostics;

  const ArchitectureBlueprint({
    this.regions = const [],
    this.roles = const [],
    this.deployments = const [],
    this.instanceGroups = const [],
    this.endpoints = const [],
    this.ports = const [],
    this.links = const [],
    this.protocols = const [],
    this.dataScopes = const [],
    this.dataDomains = const [],
    this.configSets = const [],
    this.executionDomains = const [],
    this.pools = const [],
    this.tasks = const [],
    this.integrations = const [],
    this.environments = const [],
    this.placements = const [],
    this.messageContracts = const [],
    this.components = const [],
    this.moduleInstances = const [],
    this.diagnostics = const [],
  });

  List<BlueprintObject> get allObjects => [
        ...regions,
        ...roles,
        ...deployments,
        ...instanceGroups,
        ...endpoints,
        ...links,
        ...protocols,
        ...dataScopes,
        ...dataDomains,
        ...configSets,
        ...executionDomains,
        ...pools,
        ...tasks,
        ...integrations,
        ...environments,
        ...placements,
        ...messageContracts,
        ...components,
      ];

  Map<String, dynamic> toJson() => {
        'regions': regions.map((e) => e.toJson()).toList(),
        'roles': roles.map((e) => e.toJson()).toList(),
        'deployments': deployments.map((e) => e.toJson()).toList(),
        'instanceGroups': instanceGroups.map((e) => e.toJson()).toList(),
        'endpoints': endpoints.map((e) => e.toJson()).toList(),
        if (ports.isNotEmpty) 'ports': ports.map((e) => e.toJson()).toList(),
        'links': links.map((e) => e.toJson()).toList(),
        'protocols': protocols.map((e) => e.toJson()).toList(),
        if (dataScopes.isNotEmpty)
          'dataScopes': dataScopes.map((e) => e.toJson()).toList(),
        'dataDomains': dataDomains.map((e) => e.toJson()).toList(),
        'configSets': configSets.map((e) => e.toJson()).toList(),
        'executionDomains': executionDomains.map((e) => e.toJson()).toList(),
        'pools': pools.map((e) => e.toJson()).toList(),
        'tasks': tasks.map((e) => e.toJson()).toList(),
        'integrations': integrations.map((e) => e.toJson()).toList(),
        'environments': environments.map((e) => e.toJson()).toList(),
        'placements': placements.map((e) => e.toJson()).toList(),
        'messageContracts': messageContracts.map((e) => e.toJson()).toList(),
        'components': components.map((e) => e.toJson()).toList(),
        if (moduleInstances.isNotEmpty)
          'moduleInstances': moduleInstances.map((e) => e.toJson()).toList(),
      };

  factory ArchitectureBlueprint.fromJson(Map<String, dynamic> json) {
    List<BlueprintObject> read(String key) =>
        (json[key] as List<dynamic>? ?? const [])
            .map(
              (e) =>
                  BlueprintObject.fromJson(Map<String, dynamic>.from(e as Map)),
            )
            .toList(growable: false);
    return ArchitectureBlueprint(
      regions: read('regions'),
      roles: read('roles'),
      deployments: read('deployments'),
      instanceGroups: read('instanceGroups'),
      endpoints: read('endpoints'),
      ports: List.unmodifiable(
        (json['ports'] as List<dynamic>? ?? const [])
            .map(ArchitecturePort.fromJson),
      ),
      links: read('links'),
      protocols: read('protocols'),
      dataScopes: read('dataScopes'),
      dataDomains: read('dataDomains'),
      configSets: read('configSets'),
      executionDomains: read('executionDomains'),
      pools: read('pools'),
      tasks: read('tasks'),
      integrations: read('integrations'),
      environments: read('environments'),
      placements: read('placements'),
      messageContracts: read('messageContracts'),
      components: read('components'),
      moduleInstances: List.unmodifiable(
          (json['moduleInstances'] as List<dynamic>? ?? const [])
              .map(ModuleInstanceSpec.fromJson)),
    );
  }
}

class Selection {
  final String id;
  final String optionId;
  final SelectionRelation relation;
  final ScopeKind scope;
  final String scopeRef;
  final List<String> values;
  final String? reason;
  final String? source;
  final List<String> ruleRefs;
  final ObjectStatus status;

  const Selection({
    required this.id,
    required this.optionId,
    required this.relation,
    required this.scope,
    required this.scopeRef,
    this.values = const [],
    this.reason,
    this.source,
    this.ruleRefs = const [],
    this.status = const ObjectStatus(),
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'optionId': optionId,
        'relation': _enumName(relation),
        'scope': _enumName(scope),
        'scopeRef': scopeRef,
        'values': values,
        if (reason != null) 'reason': reason,
        if (source != null) 'source': source,
        'ruleRefs': ruleRefs,
        'status': status.toJson(),
      };

  factory Selection.fromJson(Map<String, dynamic> json) => Selection(
        id: json['id'] as String,
        optionId: json['optionId'] as String,
        relation:
            _enumValue(SelectionRelation.values, json['relation'] as String),
        scope: _enumValue(ScopeKind.values, json['scope'] as String),
        scopeRef: json['scopeRef'] as String,
        values: _copyList(
          (json['values'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        reason: json['reason'] as String?,
        source: json['source'] as String?,
        ruleRefs: _copyList(
          (json['ruleRefs'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        status: ObjectStatus.fromJson(
          Map<String, dynamic>.from(json['status'] as Map? ?? const {}),
        ),
      );
}

class ConfigValue {
  final String path;
  final String type;
  final dynamic value;
  final String? unit;
  final String source;
  final List<String> sourceChain;
  final ScopeKind scope;

  /// 值适用的作用域对象；为空表示该作用域的全局值。
  ///
  /// 例如 `scope = realm` 且 `scopeRef = realm.secondary` 表示只覆盖第二区域；
  /// 同一路径可以有多个值，按作用域从具体到全局回退。
  final String? scopeRef;
  final bool sensitive;
  final String changeMode;
  final bool allowOverride;

  const ConfigValue({
    required this.path,
    required this.type,
    this.value,
    this.unit,
    required this.source,
    this.sourceChain = const [],
    required this.scope,
    this.scopeRef,
    this.sensitive = false,
    this.changeMode = 'startup',
    this.allowOverride = false,
  });

  Map<String, dynamic> toJson() => {
        'path': path,
        'type': type,
        if (value != null) 'value': value,
        if (unit != null) 'unit': unit,
        'source': source,
        'sourceChain': sourceChain,
        'scope': _enumName(scope),
        if (scopeRef != null) 'scopeRef': scopeRef,
        'sensitive': sensitive,
        'changeMode': changeMode,
        'allowOverride': allowOverride,
      };

  factory ConfigValue.fromJson(Map<String, dynamic> json) => ConfigValue(
        path: json['path'] as String,
        type: json['type'] as String,
        value: json['value'],
        unit: json['unit'] as String?,
        source: json['source'] as String,
        sourceChain: _copyList(
          (json['sourceChain'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        scope:
            _enumValue(ScopeKind.values, json['scope'] as String? ?? 'project'),
        scopeRef: json['scopeRef'] as String?,
        sensitive: json['sensitive'] as bool? ?? false,
        changeMode: json['changeMode'] as String? ?? 'startup',
        allowOverride: json['allowOverride'] as bool? ?? false,
      );
}

class ArtifactSource {
  final SourceKind kind;
  final String id;
  final String version;
  final String digest;
  final String license;
  final String? relativeRoot;
  final String? url;
  final String? ref;
  final String? repositoryId;
  final String? credentialRef;
  final Map<String, dynamic> metadata;

  const ArtifactSource({
    required this.kind,
    required this.id,
    required this.version,
    required this.digest,
    required this.license,
    this.relativeRoot,
    this.url,
    this.ref,
    this.repositoryId,
    this.credentialRef,
    this.metadata = const {},
  });

  Map<String, dynamic> toJson() => {
        'kind': _enumName(kind),
        'id': id,
        'version': version,
        'digest': digest,
        'license': license,
        if (relativeRoot != null) 'relativeRoot': relativeRoot,
        if (url != null) 'url': url,
        if (ref != null) 'ref': ref,
        if (repositoryId != null) 'repositoryId': repositoryId,
        if (credentialRef != null) 'credentialRef': credentialRef,
        'metadata': metadata,
      };

  factory ArtifactSource.fromJson(Map<String, dynamic> json) => ArtifactSource(
        kind: _enumValue(SourceKind.values, json['kind'] as String),
        id: json['id'] as String,
        version: json['version'] as String,
        digest: json['digest'] as String? ?? '',
        license: json['license'] as String? ?? 'unknown',
        relativeRoot: json['relativeRoot'] as String?,
        url: json['url'] as String?,
        ref: json['ref'] as String?,
        repositoryId: json['repositoryId'] as String?,
        credentialRef: json['credentialRef'] as String?,
        metadata: _copyMap(
          Map<String, dynamic>.from(json['metadata'] as Map? ?? const {}),
        ),
      );
}

class RepositorySpec {
  final String id;
  final String url;
  final String type;
  final bool snapshots;
  final String? credentialRef;
  final List<String> allowedScopes;

  const RepositorySpec({
    required this.id,
    required this.url,
    this.type = 'maven',
    this.snapshots = false,
    this.credentialRef,
    this.allowedScopes = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'url': url,
        'type': type,
        'snapshots': snapshots,
        if (credentialRef != null) 'credentialRef': credentialRef,
        'allowedScopes': allowedScopes,
      };

  factory RepositorySpec.fromJson(Map<String, dynamic> json) => RepositorySpec(
        id: json['id'] as String,
        url: json['url'] as String,
        type: json['type'] as String? ?? 'maven',
        snapshots: json['snapshots'] as bool? ?? false,
        credentialRef: json['credentialRef'] as String?,
        allowedScopes: _copyList(
          (json['allowedScopes'] as List<dynamic>? ?? const []).cast<String>(),
        ),
      );
}

class CapabilityContract {
  final String id;
  final String version;
  final String requirementRef;
  final String portRef;
  final List<String> inputs;
  final List<String> outputs;
  final String stateOwnerRef;
  final String executionDomainRef;
  final Map<String, dynamic> failurePolicy;
  final Map<String, dynamic> resourceBudget;
  final List<String> acceptanceRefs;
  final ObjectStatus status;

  const CapabilityContract({
    required this.id,
    this.version = '0.1.0',
    required this.requirementRef,
    required this.portRef,
    this.inputs = const [],
    this.outputs = const [],
    required this.stateOwnerRef,
    required this.executionDomainRef,
    this.failurePolicy = const {},
    this.resourceBudget = const {},
    this.acceptanceRefs = const [],
    this.status = const ObjectStatus(),
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'version': version,
        'requirementRef': requirementRef,
        'portRef': portRef,
        'inputs': inputs,
        'outputs': outputs,
        'stateOwnerRef': stateOwnerRef,
        'executionDomainRef': executionDomainRef,
        'failurePolicy': failurePolicy,
        'resourceBudget': resourceBudget,
        'acceptanceRefs': acceptanceRefs,
        'status': status.toJson(),
      };

  factory CapabilityContract.fromJson(Map<String, dynamic> json) =>
      CapabilityContract(
        id: json['id'] as String,
        version: json['version'] as String? ?? '0.1.0',
        requirementRef: json['requirementRef'] as String,
        portRef: json['portRef'] as String,
        inputs: _copyList(
          (json['inputs'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        outputs: _copyList(
          (json['outputs'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        stateOwnerRef: json['stateOwnerRef'] as String,
        executionDomainRef: json['executionDomainRef'] as String,
        failurePolicy: _copyMap(
          Map<String, dynamic>.from(json['failurePolicy'] as Map? ?? const {}),
        ),
        resourceBudget: _copyMap(
          Map<String, dynamic>.from(json['resourceBudget'] as Map? ?? const {}),
        ),
        acceptanceRefs: _copyList(
          (json['acceptanceRefs'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        status: ObjectStatus.fromJson(
          Map<String, dynamic>.from(json['status'] as Map? ?? const {}),
        ),
      );
}

class ProviderBinding {
  final String contractRef;
  final String providerId;
  final String? moduleId;
  final String? artifactRef;
  final String? templateRef;
  final List<String> generatedFiles;
  final List<String> verificationRefs;

  const ProviderBinding({
    required this.contractRef,
    required this.providerId,
    this.moduleId,
    this.artifactRef,
    this.templateRef,
    this.generatedFiles = const [],
    this.verificationRefs = const [],
  });

  Map<String, dynamic> toJson() => {
        'contractRef': contractRef,
        'providerId': providerId,
        if (moduleId != null) 'moduleId': moduleId,
        if (artifactRef != null) 'artifactRef': artifactRef,
        if (templateRef != null) 'templateRef': templateRef,
        'generatedFiles': generatedFiles,
        'verificationRefs': verificationRefs,
      };

  factory ProviderBinding.fromJson(Map<String, dynamic> json) =>
      ProviderBinding(
        contractRef: json['contractRef'] as String,
        providerId: json['providerId'] as String,
        moduleId: json['moduleId'] as String?,
        artifactRef: json['artifactRef'] as String?,
        templateRef: json['templateRef'] as String?,
        generatedFiles: _copyList(
          (json['generatedFiles'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        verificationRefs: _copyList(
          (json['verificationRefs'] as List<dynamic>? ?? const [])
              .cast<String>(),
        ),
      );
}

class AssemblyPort {
  final String id;
  final String contractRef;
  final String ownerRef;
  final String? linkRef;
  final String? endpointRef;
  final String? protocolRef;
  final List<String> inputs;
  final List<String> outputs;
  final Map<String, dynamic> failurePolicy;
  final Map<String, dynamic> resourceBudget;

  const AssemblyPort({
    required this.id,
    required this.contractRef,
    required this.ownerRef,
    this.linkRef,
    this.endpointRef,
    this.protocolRef,
    this.inputs = const [],
    this.outputs = const [],
    this.failurePolicy = const {},
    this.resourceBudget = const {},
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'contractRef': contractRef,
        'ownerRef': ownerRef,
        if (linkRef != null) 'linkRef': linkRef,
        if (endpointRef != null) 'endpointRef': endpointRef,
        if (protocolRef != null) 'protocolRef': protocolRef,
        'inputs': inputs,
        'outputs': outputs,
        'failurePolicy': failurePolicy,
        'resourceBudget': resourceBudget,
      };
}

class AssemblyLink {
  final String id;
  final String sourcePortRef;
  final String targetPortRef;
  final String architectureLinkRef;
  final String? protocolRef;
  final String ownerRef;

  /// 该装配边承载的消息族；由消息契约的 `linkRefs` 反向推导。
  ///
  /// 链路只负责传输，语义仍在消息契约上；这里只记录“这条装配边上有哪些
  /// 消息族”，不复制交付、顺序或重试语义。
  final List<String> messageRefs;
  final Map<String, dynamic> failurePolicy;
  final Map<String, dynamic> resourceBudget;

  const AssemblyLink({
    required this.id,
    required this.sourcePortRef,
    required this.targetPortRef,
    required this.architectureLinkRef,
    this.protocolRef,
    required this.ownerRef,
    this.messageRefs = const [],
    this.failurePolicy = const {},
    this.resourceBudget = const {},
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'sourcePortRef': sourcePortRef,
        'targetPortRef': targetPortRef,
        'architectureLinkRef': architectureLinkRef,
        if (protocolRef != null) 'protocolRef': protocolRef,
        'ownerRef': ownerRef,
        'messageRefs': messageRefs,
        'failurePolicy': failurePolicy,
        'resourceBudget': resourceBudget,
      };
}

class AssemblyGraph {
  final List<AssemblyPort> ports;
  final List<AssemblyLink> links;

  const AssemblyGraph({this.ports = const [], this.links = const []});

  Map<String, dynamic> toJson() => {
        'ports': ports.map((port) => port.toJson()).toList(),
        'links': links.map((link) => link.toJson()).toList(),
      };
}

class ResourceBudgetPlan {
  final Map<String, Map<String, num>> contributions;
  final Map<String, num> totals;
  final Map<String, num> limits;

  const ResourceBudgetPlan({
    this.contributions = const {},
    this.totals = const {},
    this.limits = const {},
  });

  Map<String, dynamic> toJson() => {
        'contributions':
            contributions.map((key, value) => MapEntry(key, value)),
        'totals': totals,
        'limits': limits,
      };
}

class DependencyNode {
  final String id;
  final String kind;
  final String? sourceRef;

  const DependencyNode({required this.id, required this.kind, this.sourceRef});

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        if (sourceRef != null) 'sourceRef': sourceRef,
      };
  factory DependencyNode.fromJson(Map<String, dynamic> json) => DependencyNode(
        id: json['id'] as String,
        kind: json['kind'] as String,
        sourceRef: json['sourceRef'] as String?,
      );
}

class DependencyEdge {
  final String from;
  final String to;
  final DependencyKind kind;

  const DependencyEdge({
    required this.from,
    required this.to,
    required this.kind,
  });

  Map<String, dynamic> toJson() => {
        'from': from,
        'to': to,
        'kind': _enumName(kind),
      };
  factory DependencyEdge.fromJson(Map<String, dynamic> json) => DependencyEdge(
        from: json['from'] as String,
        to: json['to'] as String,
        kind: _enumValue(DependencyKind.values, json['kind'] as String),
      );
}

class DependencyPlan {
  final List<DependencyNode> nodes;
  final List<DependencyEdge> edges;
  final List<String> order;

  const DependencyPlan({
    this.nodes = const [],
    this.edges = const [],
    this.order = const [],
  });

  Map<String, dynamic> toJson() => {
        'nodes': nodes.map((e) => e.toJson()).toList(),
        'edges': edges.map((e) => e.toJson()).toList(),
        'order': order,
      };
  factory DependencyPlan.fromJson(Map<String, dynamic> json) => DependencyPlan(
        nodes: (json['nodes'] as List<dynamic>? ?? const [])
            .map(
              (e) =>
                  DependencyNode.fromJson(Map<String, dynamic>.from(e as Map)),
            )
            .toList(growable: false),
        edges: (json['edges'] as List<dynamic>? ?? const [])
            .map(
              (e) =>
                  DependencyEdge.fromJson(Map<String, dynamic>.from(e as Map)),
            )
            .toList(growable: false),
        order: _copyList(
          (json['order'] as List<dynamic>? ?? const []).cast<String>(),
        ),
      );
}

class LifecyclePlan {
  final List<String> startOrder;

  /// 业务流量可进入前的就绪顺序；与进程启动顺序分开记录。
  final List<String> readyOrder;
  final List<String> stopOrder;
  final Map<String, List<String>> rollback;
  final List<String> diagnostics;

  const LifecyclePlan({
    this.startOrder = const [],
    this.readyOrder = const [],
    this.stopOrder = const [],
    this.rollback = const {},
    this.diagnostics = const [],
  });

  Map<String, dynamic> toJson() => {
        'startOrder': startOrder,
        'readyOrder': readyOrder,
        'stopOrder': stopOrder,
        'rollback': rollback.map((key, value) => MapEntry(key, value)),
        'diagnostics': diagnostics,
      };
  factory LifecyclePlan.fromJson(Map<String, dynamic> json) => LifecyclePlan(
        startOrder: _copyList(
          (json['startOrder'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        readyOrder: _copyList(
          (json['readyOrder'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        stopOrder: _copyList(
          (json['stopOrder'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        rollback: (json['rollback'] as Map? ?? const {}).map(
          (key, value) => MapEntry(
            key.toString(),
            _copyList((value as List<dynamic>).cast<String>()),
          ),
        ),
        diagnostics: _copyList(
          (json['diagnostics'] as List<dynamic>? ?? const []).cast<String>(),
        ),
      );
}

class FilePlan {
  final String path;
  final FileOwner owner;
  final String? sourceRef;
  final String conflictPolicy;
  final List<String> requirementRefs;

  const FilePlan({
    required this.path,
    required this.owner,
    this.sourceRef,
    this.conflictPolicy = 'fail',
    this.requirementRefs = const [],
  });

  Map<String, dynamic> toJson() => {
        'path': path,
        'owner': _enumName(owner),
        if (sourceRef != null) 'sourceRef': sourceRef,
        'conflictPolicy': conflictPolicy,
        'requirementRefs': requirementRefs,
      };
  factory FilePlan.fromJson(Map<String, dynamic> json) => FilePlan(
        path: json['path'] as String,
        owner: _enumValue(FileOwner.values, json['owner'] as String),
        sourceRef: json['sourceRef'] as String?,
        conflictPolicy: json['conflictPolicy'] as String? ?? 'fail',
        requirementRefs: _copyList(
          (json['requirementRefs'] as List<dynamic>? ?? const [])
              .cast<String>(),
        ),
      );
}

class GenerationPlan {
  final List<FilePlan> files;
  final List<String> taskOrder;
  final List<String> verificationCommands;
  final List<String> gapRefs;
  final bool generationAllowed;

  const GenerationPlan({
    this.files = const [],
    this.taskOrder = const [],
    this.verificationCommands = const [],
    this.gapRefs = const [],
    this.generationAllowed = false,
  });

  Map<String, dynamic> toJson() => {
        'files': files.map((e) => e.toJson()).toList(),
        'taskOrder': taskOrder,
        'verificationCommands': verificationCommands,
        'gapRefs': gapRefs,
        'generationAllowed': generationAllowed,
      };
  factory GenerationPlan.fromJson(Map<String, dynamic> json) => GenerationPlan(
        files: (json['files'] as List<dynamic>? ?? const [])
            .map((e) => FilePlan.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(growable: false),
        taskOrder: _copyList(
          (json['taskOrder'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        verificationCommands: _copyList(
          (json['verificationCommands'] as List<dynamic>? ?? const [])
              .cast<String>(),
        ),
        gapRefs: _copyList(
          (json['gapRefs'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        generationAllowed: json['generationAllowed'] as bool? ?? false,
      );
}

class Diagnostic {
  final String code;
  final DiagnosticSeverity severity;
  final String path;
  final List<String> relatedIds;
  final String explanation;
  final List<String> suggestions;
  final bool blocking;

  const Diagnostic({
    required this.code,
    required this.severity,
    required this.path,
    this.relatedIds = const [],
    required this.explanation,
    this.suggestions = const [],
    this.blocking = false,
  });

  Map<String, dynamic> toJson() => {
        'code': code,
        'severity': _enumName(severity),
        'path': path,
        'relatedIds': relatedIds,
        'explanation': explanation,
        'suggestions': suggestions,
        'blocking': blocking,
      };
  factory Diagnostic.fromJson(Map<String, dynamic> json) => Diagnostic(
        code: json['code'] as String,
        severity:
            _enumValue(DiagnosticSeverity.values, json['severity'] as String),
        path: json['path'] as String,
        relatedIds: _copyList(
          (json['relatedIds'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        explanation: json['explanation'] as String,
        suggestions: _copyList(
          (json['suggestions'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        blocking: json['blocking'] as bool? ?? false,
      );
}

class GapTask {
  final String id;
  final String contractRef;
  final String title;
  final String reason;
  final List<String> prerequisites;
  final String status;

  const GapTask({
    required this.id,
    required this.contractRef,
    required this.title,
    required this.reason,
    this.prerequisites = const [],
    this.status = 'open',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'contractRef': contractRef,
        'title': title,
        'reason': reason,
        'prerequisites': prerequisites,
        'status': status,
      };
  factory GapTask.fromJson(Map<String, dynamic> json) => GapTask(
        id: json['id'] as String,
        contractRef: json['contractRef'] as String,
        title: json['title'] as String,
        reason: json['reason'] as String,
        prerequisites: _copyList(
          (json['prerequisites'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        status: json['status'] as String? ?? 'open',
      );
}

class CompositionPlan {
  final List<Diagnostic> diagnostics;
  final List<Selection> resolvedSelections;
  final List<ConfigValue> resolvedConfiguration;

  /// 配置解析链：每条路径从最具体到最全局的覆盖层与冲突标记。
  ///
  /// 链上只保存作用域与来源，不保存值；真实值见 `resolvedConfiguration`。
  final List<ConfigurationScopeChain> configurationScopes;
  final List<CapabilityContract> contracts;
  final List<ProviderBinding> bindings;
  final AssemblyGraph assembly;
  final DependencyPlan dependencies;
  final ResourceBudgetPlan resources;
  final LifecyclePlan lifecycle;
  final List<GapTask> gaps;
  final GenerationPlan generation;

  const CompositionPlan({
    this.diagnostics = const [],
    this.resolvedSelections = const [],
    this.resolvedConfiguration = const [],
    this.configurationScopes = const [],
    this.contracts = const [],
    this.bindings = const [],
    this.assembly = const AssemblyGraph(),
    this.dependencies = const DependencyPlan(),
    this.resources = const ResourceBudgetPlan(),
    this.lifecycle = const LifecyclePlan(),
    this.gaps = const [],
    this.generation = const GenerationPlan(),
  });

  bool get blocking => diagnostics.any((diagnostic) => diagnostic.blocking);

  Map<String, dynamic> toJson() => {
        'diagnostics': diagnostics.map((e) => e.toJson()).toList(),
        'resolvedSelections':
            resolvedSelections.map((e) => e.toJson()).toList(),
        'resolvedConfiguration':
            resolvedConfiguration.map((e) => e.toJson()).toList(),
        'configurationScopes':
            configurationScopes.map((e) => e.toJson()).toList(),
        'contracts': contracts.map((e) => e.toJson()).toList(),
        'bindings': bindings.map((e) => e.toJson()).toList(),
        'assembly': assembly.toJson(),
        'dependencies': dependencies.toJson(),
        'resources': resources.toJson(),
        'lifecycle': lifecycle.toJson(),
        'gaps': gaps.map((e) => e.toJson()).toList(),
        'generation': generation.toJson(),
      };
}

class BlueprintDocument {
  final String schema;
  final String schemaVersion;
  final String catalogVersion;
  final ProjectSpec project;
  final RequirementGraph requirements;
  final ArchitectureBlueprint architecture;
  final List<Selection> selections;
  final List<ConfigValue> configuration;
  final List<CapabilityContract> contracts;
  final List<ProviderBinding> bindings;
  final List<ArtifactSource> artifacts;
  final List<RepositorySpec> repositories;
  final List<String> decisions;
  final List<String> openQuestions;
  final Map<String, dynamic> extensions;

  /// 可选的编辑器视图元数据。运行能力与参数仍以架构和配置为准。
  final Map<String, dynamic> editorView;

  const BlueprintDocument({
    this.schema = 'zero.prototype.blueprint',

    /// 顶层蓝图结构版本；`1.1.0` 增加 placements 与 messageContracts，
    /// `1.2.0` 增加 components。
    ///
    /// 主版本仍为 1，旧蓝图缺少新列表时按空列表读取。
    this.schemaVersion = '1.2.0',
    this.catalogVersion = '2026.10.19',
    required this.project,
    this.requirements = const RequirementGraph(),
    this.architecture = const ArchitectureBlueprint(),
    this.selections = const [],
    this.configuration = const [],
    this.contracts = const [],
    this.bindings = const [],
    this.artifacts = const [],
    this.repositories = const [],
    this.decisions = const [],
    this.openQuestions = const [],
    this.extensions = const {},
    this.editorView = const {},
  });

  Map<String, dynamic> toJson({CompositionPlan? composition}) => {
        'schema': schema,
        'schemaVersion': schemaVersion,
        'catalogVersion': catalogVersion,
        'project': project.toJson(),
        'requirements': requirements.toJson(),
        'architecture': architecture.toJson(),
        'selections': selections.map((e) => e.toJson()).toList(),
        'configuration': configuration.map((e) => e.toJson()).toList(),
        'contracts': contracts.map((e) => e.toJson()).toList(),
        'bindings': bindings.map((e) => e.toJson()).toList(),
        'artifacts': artifacts.map((e) => e.toJson()).toList(),
        'repositories': repositories.map((e) => e.toJson()).toList(),
        'decisions': decisions,
        'openQuestions': openQuestions,
        if (composition != null) 'composition': composition.toJson(),
        'extensions': extensions,
        if (editorView.isNotEmpty) 'editorView': editorView,
      };

  factory BlueprintDocument.fromJson(
    Map<String, dynamic> json,
  ) {
    validateMonitorBlueprintInput(json);
    validateGmBlueprintInput(json);
    return BlueprintDocument(
        schema: json['schema'] as String? ?? 'zero.prototype.blueprint',
        schemaVersion: json['schemaVersion'] as String? ?? '1.0.0',
        catalogVersion: json['catalogVersion'] as String? ?? 'unknown',
        project: ProjectSpec.fromJson(
          Map<String, dynamic>.from(json['project'] as Map),
        ),
        requirements: RequirementGraph.fromJson(
          Map<String, dynamic>.from(json['requirements'] as Map? ?? const {}),
        ),
        architecture: ArchitectureBlueprint.fromJson(
          Map<String, dynamic>.from(json['architecture'] as Map? ?? const {}),
        ),
        selections: (json['selections'] as List<dynamic>? ?? const [])
            .map((e) => Selection.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(growable: false),
        configuration: (json['configuration'] as List<dynamic>? ?? const [])
            .map((e) =>
                ConfigValue.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(growable: false),
        contracts: (json['contracts'] as List<dynamic>? ?? const [])
            .map(
              (e) => CapabilityContract.fromJson(
                  Map<String, dynamic>.from(e as Map)),
            )
            .toList(growable: false),
        bindings: (json['bindings'] as List<dynamic>? ?? const [])
            .map(
              (e) =>
                  ProviderBinding.fromJson(Map<String, dynamic>.from(e as Map)),
            )
            .toList(growable: false),
        artifacts: (json['artifacts'] as List<dynamic>? ?? const [])
            .map(
              (e) =>
                  ArtifactSource.fromJson(Map<String, dynamic>.from(e as Map)),
            )
            .toList(growable: false),
        repositories: (json['repositories'] as List<dynamic>? ?? const [])
            .map(
              (e) =>
                  RepositorySpec.fromJson(Map<String, dynamic>.from(e as Map)),
            )
            .toList(growable: false),
        decisions: _copyList(
          (json['decisions'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        openQuestions: _copyList(
          (json['openQuestions'] as List<dynamic>? ?? const []).cast<String>(),
        ),
        extensions: _copyMap(
          Map<String, dynamic>.from(json['extensions'] as Map? ?? const {}),
        ),
        editorView: _copyMap(
          Map<String, dynamic>.from(json['editorView'] as Map? ?? const {}),
        ),
      );
  }
}

/// Helper used by deterministic serializers without exposing mutable collections.
Map<String, dynamic> immutableMap(Map<String, dynamic> value) =>
    UnmodifiableMapView(value);
