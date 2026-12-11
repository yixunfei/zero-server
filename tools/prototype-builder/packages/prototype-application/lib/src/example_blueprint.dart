import 'package:prototype_domain/prototype_domain.dart';

/// 向蓝图追加一项已确认示例，统一保留既有字段和仅驻留内存的诊断。
/// 不修改输入；返回新文档，原对象和集合保持既有顺序。
BlueprintDocument appendCapabilityExample(
    BlueprintDocument blueprint,
    RequirementNode requirement,
    BlueprintObject owner,
    List<AcceptanceCase> acceptance) {
  final architecture = blueprint.architecture;
  return BlueprintDocument(
    schema: blueprint.schema,
    schemaVersion: blueprint.schemaVersion,
    catalogVersion: blueprint.catalogVersion,
    project: blueprint.project,
    requirements: RequirementGraph(
      rawDescription: blueprint.requirements.rawDescription,
      nodes: [...blueprint.requirements.nodes, requirement],
      edges: blueprint.requirements.edges,
      acceptanceCases: [
        ...blueprint.requirements.acceptanceCases,
        ...acceptance
      ],
      openQuestionRefs: blueprint.requirements.openQuestionRefs,
    ),
    architecture: ArchitectureBlueprint(
      regions: architecture.regions,
      roles: [...architecture.roles, owner],
      deployments: architecture.deployments,
      instanceGroups: architecture.instanceGroups,
      endpoints: architecture.endpoints,
      links: architecture.links,
      protocols: architecture.protocols,
      dataDomains: architecture.dataDomains,
      configSets: architecture.configSets,
      executionDomains: architecture.executionDomains,
      pools: architecture.pools,
      tasks: architecture.tasks,
      integrations: architecture.integrations,
      environments: architecture.environments,
      placements: architecture.placements,
      messageContracts: architecture.messageContracts,
      components: architecture.components,
      diagnostics: architecture.diagnostics,
    ),
    selections: blueprint.selections,
    configuration: blueprint.configuration,
    contracts: blueprint.contracts,
    bindings: blueprint.bindings,
    artifacts: blueprint.artifacts,
    repositories: blueprint.repositories,
    decisions: blueprint.decisions,
    openQuestions: blueprint.openQuestions,
    extensions: blueprint.extensions,
    editorView: blueprint.editorView,
  );
}
