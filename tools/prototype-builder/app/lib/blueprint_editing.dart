import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

enum ArchitectureCollection {
  regions,
  roles,
  deployments,
  instanceGroups,
  links,
  endpoints,
  protocols,
  configSets,
  dataDomains,
  executionDomains,
  pools,
  tasks,
  integrations,
  environments,
  placements,
  messageContracts,
  components,
}

class ArchitectureCollectionSpec {
  final ArchitectureCollection collection;
  final String label;
  final ScopeKind scope;

  const ArchitectureCollectionSpec(this.collection, this.label, this.scope);
}

class BlueprintEditing {
  const BlueprintEditing._();

  /// 恢复为独立副本，只重定向明确属于原项目的作用域，保留实例及资源 ID。
  static BlueprintDocument recoveredCopy(BlueprintDocument source, String id) {
    final prior = source.project.id;
    return copy(
      source,
      project: ProjectSpec.fromJson({...source.project.toJson(), 'id': id}),
      configuration: [
        for (final value in source.configuration)
          if (value.scope == ScopeKind.project && value.scopeRef == prior)
            ConfigValue.fromJson({...value.toJson(), 'scopeRef': id})
          else
            value,
      ],
      selections: [
        for (final selection in source.selections)
          if (selection.scope == ScopeKind.project &&
              selection.scopeRef == prior)
            Selection.fromJson({...selection.toJson(), 'scopeRef': id})
          else
            selection,
      ],
    );
  }

  static BlueprintDocument copy(
    BlueprintDocument source, {
    ProjectSpec? project,
    RequirementGraph? requirements,
    ArchitectureBlueprint? architecture,
    List<Selection>? selections,
    List<ConfigValue>? configuration,
    List<ArtifactSource>? artifacts,
    List<RepositorySpec>? repositories,
    Map<String, dynamic>? extensions,
    Map<String, dynamic>? editorView,
  }) => BlueprintDocument(
    schema: source.schema,
    schemaVersion: source.schemaVersion,
    catalogVersion: source.catalogVersion,
    project: project ?? source.project,
    requirements: requirements ?? source.requirements,
    architecture: architecture ?? source.architecture,
    selections: selections ?? source.selections,
    configuration: configuration ?? source.configuration,
    contracts: source.contracts,
    bindings: source.bindings,
    artifacts: artifacts ?? source.artifacts,
    repositories: repositories ?? source.repositories,
    decisions: source.decisions,
    openQuestions: source.openQuestions,
    extensions: extensions ?? source.extensions,
    editorView: editorView ?? source.editorView,
  );

  static List<BlueprintObject> objects(
    ArchitectureBlueprint architecture,
    ArchitectureCollection collection,
  ) => switch (collection) {
    ArchitectureCollection.regions => architecture.regions,
    ArchitectureCollection.roles => architecture.roles,
    ArchitectureCollection.deployments => architecture.deployments,
    ArchitectureCollection.instanceGroups => architecture.instanceGroups,
    ArchitectureCollection.links => architecture.links,
    ArchitectureCollection.endpoints => architecture.endpoints,
    ArchitectureCollection.protocols => architecture.protocols,
    ArchitectureCollection.configSets => architecture.configSets,
    ArchitectureCollection.dataDomains => architecture.dataDomains,
    ArchitectureCollection.executionDomains => architecture.executionDomains,
    ArchitectureCollection.pools => architecture.pools,
    ArchitectureCollection.tasks => architecture.tasks,
    ArchitectureCollection.integrations => architecture.integrations,
    ArchitectureCollection.environments => architecture.environments,
    ArchitectureCollection.placements => architecture.placements,
    ArchitectureCollection.messageContracts => architecture.messageContracts,
    ArchitectureCollection.components => architecture.components,
  };

  /// 选中值的稳定顺序。
  ///
  /// 流程节点必须保留目录顺序，否则 `AUTH.STEP` 等选择会被字符排序打乱；
  /// 其他选项继续按字典序保存，避免无意义的顺序变化。
  static List<String> orderedSelectionValues(
    CatalogOption option,
    Set<String> selected,
  ) {
    if (option.candidateKind == CatalogCandidateKind.workflow) {
      final ordered = [
        for (final candidate in option.candidates)
          if (selected.contains(candidate)) candidate,
      ];
      ordered.addAll(
        selected.where((value) => !option.candidates.contains(value)).toList()
          ..sort(),
      );
      return ordered;
    }
    return selected.toList()..sort();
  }

  static ArchitectureBlueprint replaceObjects(
    ArchitectureBlueprint source,
    ArchitectureCollection collection,
    List<BlueprintObject> objects,
  ) => replaceMany(source, {collection: objects});

  /// 一次替换多个集合。
  ///
  /// 消息契约与承载链路的 `messageRefs` 是一条关系的两侧，必须同时写入，
  /// 否则蓝图会短暂（或永久）出现互相矛盾的来源。未列出的集合原样保留。
  static ArchitectureBlueprint replaceMany(
    ArchitectureBlueprint source,
    Map<ArchitectureCollection, List<BlueprintObject>> replacements,
  ) {
    final values = <ArchitectureCollection, List<BlueprintObject>>{
      for (final key in ArchitectureCollection.values)
        key: replacements[key] ?? BlueprintEditing.objects(source, key),
    };
    return ArchitectureBlueprint(
      regions: values[ArchitectureCollection.regions]!,
      roles: values[ArchitectureCollection.roles]!,
      deployments: values[ArchitectureCollection.deployments]!,
      instanceGroups: values[ArchitectureCollection.instanceGroups]!,
      endpoints: values[ArchitectureCollection.endpoints]!,
      ports: source.ports,
      links: values[ArchitectureCollection.links]!,
      protocols: values[ArchitectureCollection.protocols]!,
      dataDomains: values[ArchitectureCollection.dataDomains]!,
      configSets: values[ArchitectureCollection.configSets]!,
      executionDomains: values[ArchitectureCollection.executionDomains]!,
      pools: values[ArchitectureCollection.pools]!,
      tasks: values[ArchitectureCollection.tasks]!,
      integrations: values[ArchitectureCollection.integrations]!,
      environments: values[ArchitectureCollection.environments]!,
      placements: values[ArchitectureCollection.placements]!,
      messageContracts: values[ArchitectureCollection.messageContracts]!,
      components: values[ArchitectureCollection.components]!,
      moduleInstances: source.moduleInstances,
      // 生成期诊断只存在于内存；编辑任何一个集合都不能把它们丢掉。
      diagnostics: source.diagnostics,
    );
  }
}
