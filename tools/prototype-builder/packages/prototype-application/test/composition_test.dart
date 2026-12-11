import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

BlueprintDocument _blueprint({
  List<ProviderBinding> bindings = const [],
  List<ArtifactSource> artifacts = const [],
  List<RepositorySpec> repositories = const [],
  Map<String, dynamic> requirementAttributes = const {},
}) {
  final attributes = requirementAttributes['login'] is Map
      ? Map<String, dynamic>.from(requirementAttributes['login'] as Map)
      : const <String, dynamic>{};
  return BlueprintDocument(
    project: const ProjectSpec(id: 'demo', name: 'Demo'),
    requirements: RequirementGraph(
      nodes: [
        RequirementNode(
          id: 'login',
          description: '玩家进入游戏',
          ownerRef: 'role.login',
          acceptanceRefs: ['login.ok'],
          attributes: attributes,
        ),
      ],
      acceptanceCases: const [
        AcceptanceCase(id: 'login.ok', requirementRef: 'login', title: '登录成功'),
      ],
    ),
    architecture: const ArchitectureBlueprint(
      roles: [
        BlueprintObject(
          id: 'role.login',
          kind: 'role',
          name: 'Login',
          scope: ScopeKind.role,
        ),
      ],
      deployments: [
        BlueprintObject(
          id: 'deploy.local',
          kind: 'deployment',
          name: 'Local',
          scope: ScopeKind.deployment,
          refs: ['role.login'],
        ),
      ],
      endpoints: [
        BlueprintObject(
          id: 'endpoint.http',
          kind: 'endpoint',
          name: 'HTTP',
          scope: ScopeKind.endpoint,
          attributes: {
            'bind': {'address': '127.0.0.1', 'port': 8080, 'transport': 'http'},
          },
        ),
      ],
    ),
    bindings: bindings,
    artifacts: artifacts,
    repositories: repositories,
  );
}

void main() {
  test('catalog keeps 01-21 and unnamed 22 slot', () {
    final catalog = builtInCatalog();
    expect(CatalogValidator().validate(catalog), isEmpty);
    expect(catalog.hasAllTopics, isTrue);
    expect(
      catalog.categories
          .singleWhere((category) => category.number == '22')
          .extensionSlot,
      isTrue,
    );
    expect(catalog.recipeIds, contains('RECIPE-22'));
  });

  test('missing provider remains a gap and blocks generation promise', () {
    final result = PrototypeComposer().compose(
      CompositionInput(blueprint: _blueprint(), catalog: builtInCatalog()),
    );
    expect(
      result.contracts.map((contract) => contract.id),
      contains('contract.login'),
    );
    expect(result.gaps.single.contractRef, 'contract.login');
    expect(result.assembly.ports.single.contractRef, 'contract.login');
    expect(result.assembly.ports.single.ownerRef, 'role.login');
    expect(result.dependencies.nodes.map((node) => node.id),
        contains('deploy.local'));
    expect(result.lifecycle.startOrder, ['deploy.local']);
    expect(result.lifecycle.stopOrder, ['deploy.local']);
    expect(result.generation.generationAllowed, isFalse);
  });

  test('projects a structured custom contract into its port and gap', () {
    final source = _blueprint(
      requirementAttributes: {
        'login': {
          'contract': {
            'inputs': ['playerId', 'expeditionId'],
            'outputs': ['rewardItems'],
            'executionDomainRef': 'execution.expedition',
            'failurePolicy': {'timeout': 'unknownResult'},
            'resourceBudget': {'timeoutMs': 2500},
          },
        },
      },
    );
    final result = PrototypeComposer().compose(
      CompositionInput(blueprint: source, catalog: builtInCatalog()),
    );
    final contract = result.contracts.single;
    expect(contract.inputs, ['playerId', 'expeditionId']);
    expect(contract.outputs, ['rewardItems']);
    expect(contract.executionDomainRef, 'execution.expedition');
    expect(contract.failurePolicy['timeout'], 'unknownResult');
    expect(contract.resourceBudget['timeoutMs'], 2500);
    expect(result.assembly.ports.single.contractRef, contract.id);
    expect(result.gaps.single.contractRef, contract.id);
  });

  test('same input produces deterministic normalized blueprint and plan', () {
    final blueprint = _blueprint(
      bindings: const [
        ProviderBinding(
          contractRef: 'contract.login',
          providerId: 'local.login',
          artifactRef: 'artifact.local',
        ),
      ],
      artifacts: const [
        ArtifactSource(
          kind: SourceKind.inline,
          id: 'artifact.local',
          version: '0.1.0',
          digest: 'sha256:test',
          license: 'MIT',
        ),
      ],
    );
    final composer = PrototypeComposer();
    final first = composer.compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );
    final second = composer.compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );
    final codec = BlueprintCodec();
    expect(
      codec.encode(blueprint, composition: first),
      codec.encode(blueprint, composition: second),
    );
    expect(first.dependencies.order, second.dependencies.order);
    expect(
      first.generation.files.map((file) => file.path),
      second.generation.files.map((file) => file.path),
    );
    expect(first.generation.generationAllowed, isFalse);
    expect(
      first.dependencies.order.indexOf('artifact.artifact.local'),
      lessThan(first.dependencies.order.indexOf('provider.local.login')),
    );
    expect(
      first.dependencies.order.indexOf('provider.local.login'),
      lessThan(first.dependencies.order.indexOf('contract.login')),
    );
    expect(
      first.generation.files.map((file) => file.path),
      containsAll(<String>[
        'catalog/catalog-snapshot.json',
        'plans/requirement-graph.json',
        'plans/assembly-graph.json',
        'reports/source-report.json',
        'reports/file-ownership.json',
        'reports/gaps.json',
        'verification/minimal-protocol-client-plan.json',
      ]),
    );
    expect(
      first.generation.files.every((file) => file.owner == FileOwner.generated),
      isTrue,
    );
  });

  test('replays the checked-in composition fixture deterministically',
      () async {
    final source = await File(
      'test/fixtures/minimal-composition.blueprint.json',
    ).readAsString();
    final codec = BlueprintCodec();
    final blueprint = codec.decode(source);
    final composer = PrototypeComposer();
    final first = composer.compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );
    final second = composer.compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );

    expect(blueprint.project.id, 'replay-demo');
    expect(first.gaps.map((gap) => gap.contractRef),
        ['contract.match.assignment']);
    expect(
      codec.encode(blueprint, composition: first),
      codec.encode(blueprint, composition: second),
    );
    expect(first.generation.generationAllowed, isFalse);
  });

  test('endpoint conflict is a blocking diagnostic', () {
    final blueprint = _blueprint().copyWithForTest(endpointConflict: true);
    final result = PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );
    expect(
      result.diagnostics.any(
        (diagnostic) => diagnostic.code == 'RULE-02' && diagnostic.blocking,
      ),
      isTrue,
    );
  });

  test('resource budget above environment limit is blocking', () {
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'budget', name: 'Budget'),
      architecture: const ArchitectureBlueprint(
        deployments: [
          BlueprintObject(
            id: 'deploy.game',
            kind: 'deployment',
            name: 'Game',
            scope: ScopeKind.deployment,
            attributes: {
              'resourceBudget': {'cpu': 3},
            },
          ),
        ],
        environments: [
          BlueprintObject(
            id: 'env.test',
            kind: 'environment',
            name: 'Test',
            scope: ScopeKind.environment,
            attributes: {
              'resourceBudgetLimits': {'cpu': 2},
            },
          ),
        ],
      ),
    );
    final result = PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );

    expect(result.resources.totals['cpu'], 3);
    expect(
      result.diagnostics.any(
        (diagnostic) =>
            diagnostic.path == 'resources.cpu' && diagnostic.blocking,
      ),
      isTrue,
    );
  });

  test('deployment start cycle blocks lifecycle order', () {
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'cycle', name: 'Cycle'),
      architecture: const ArchitectureBlueprint(
        deployments: [
          BlueprintObject(
            id: 'deploy.a',
            kind: 'deployment',
            name: 'A',
            scope: ScopeKind.deployment,
            attributes: {
              'startAfterRefs': ['deploy.b'],
            },
          ),
          BlueprintObject(
            id: 'deploy.b',
            kind: 'deployment',
            name: 'B',
            scope: ScopeKind.deployment,
            attributes: {
              'startAfterRefs': ['deploy.a'],
            },
          ),
        ],
      ),
    );
    final result = PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );

    expect(result.lifecycle.startOrder, isEmpty);
    expect(result.lifecycle.stopOrder, isEmpty);
    expect(
      result.diagnostics.any(
        (diagnostic) => diagnostic.code == 'RULE-16' && diagnostic.blocking,
      ),
      isTrue,
    );
  });

  test('lifecycle follows stable deployment dependency topology', () {
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'topology', name: 'Topology'),
      architecture: const ArchitectureBlueprint(
        deployments: [
          BlueprintObject(
            id: 'deploy.edge',
            kind: 'deployment',
            name: 'Edge',
            scope: ScopeKind.deployment,
            attributes: {
              'startAfterRefs': ['deploy.api'],
            },
          ),
          BlueprintObject(
            id: 'deploy.api',
            kind: 'deployment',
            name: 'API',
            scope: ScopeKind.deployment,
            attributes: {
              'startAfterRefs': ['deploy.db', 'deploy.db'],
            },
          ),
          BlueprintObject(
            id: 'deploy.db',
            kind: 'deployment',
            name: 'Database',
            scope: ScopeKind.deployment,
          ),
        ],
      ),
    );
    final plan = PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );

    expect(
        plan.lifecycle.startOrder, ['deploy.db', 'deploy.api', 'deploy.edge']);
    expect(
        plan.lifecycle.stopOrder, ['deploy.edge', 'deploy.api', 'deploy.db']);
    expect(
      plan.dependencies.edges
          .where((edge) => edge.kind == DependencyKind.startBefore),
      hasLength(2),
    );
  });

  test('keeps process startup and service readiness as separate orders', () {
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'readiness', name: 'Readiness'),
      architecture: const ArchitectureBlueprint(
        deployments: [
          BlueprintObject(
            id: 'deploy.api',
            kind: 'deployment',
            name: 'API',
            scope: ScopeKind.deployment,
            attributes: {
              'startAfterRefs': ['deploy.db'],
              'readyAfterRefs': ['deploy.cache'],
            },
          ),
          BlueprintObject(
            id: 'deploy.cache',
            kind: 'deployment',
            name: 'Cache',
            scope: ScopeKind.deployment,
          ),
          BlueprintObject(
            id: 'deploy.db',
            kind: 'deployment',
            name: 'Database',
            scope: ScopeKind.deployment,
          ),
        ],
      ),
    );
    final plan = PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );

    expect(
        plan.lifecycle.startOrder, ['deploy.cache', 'deploy.db', 'deploy.api']);
    expect(
        plan.lifecycle.readyOrder, ['deploy.cache', 'deploy.db', 'deploy.api']);
    expect(
      plan.dependencies.edges,
      contains(
        predicate<DependencyEdge>(
          (edge) =>
              edge.kind == DependencyKind.readyBefore &&
              edge.from == 'deploy.cache' &&
              edge.to == 'deploy.api',
        ),
      ),
    );
  });

  BlueprintDocument linkedDeployments({
    required bool bidirectional,
    bool withLinks = true,
    String? readyAfterRef,
  }) =>
      BlueprintDocument(
        project: const ProjectSpec(id: 'linked', name: 'Linked'),
        architecture: ArchitectureBlueprint(
          roles: const [
            BlueprintObject(
              id: 'role.a',
              kind: 'role',
              name: 'A',
              scope: ScopeKind.role,
              attributes: {'deploymentRef': 'deploy.a'},
            ),
            BlueprintObject(
              id: 'role.b',
              kind: 'role',
              name: 'B',
              scope: ScopeKind.role,
              attributes: {'deploymentRef': 'deploy.b'},
            ),
          ],
          deployments: [
            BlueprintObject(
              id: 'deploy.a',
              kind: 'deployment',
              name: 'A',
              scope: ScopeKind.deployment,
              attributes: {
                'roleRefs': ['role.a'],
                if (readyAfterRef != null) 'readyAfterRefs': [readyAfterRef],
              },
            ),
            const BlueprintObject(
              id: 'deploy.b',
              kind: 'deployment',
              name: 'B',
              scope: ScopeKind.deployment,
              attributes: {
                'roleRefs': ['role.b'],
              },
            ),
          ],
          links: withLinks
              ? [
                  const BlueprintObject(
                    id: 'link.ab',
                    kind: 'link',
                    name: 'A to B',
                    scope: ScopeKind.link,
                    attributes: {
                      'sourceRef': 'role.a',
                      'targetRef': 'role.b',
                      'kind': 'server',
                      'transport': 'gRPC',
                      'security': 'mTLS',
                    },
                  ),
                  if (bidirectional)
                    const BlueprintObject(
                      id: 'link.ba',
                      kind: 'link',
                      name: 'B to A',
                      scope: ScopeKind.link,
                      attributes: {
                        'sourceRef': 'role.b',
                        'targetRef': 'role.a',
                        'kind': 'server',
                        'transport': 'gRPC',
                        'security': 'mTLS',
                      },
                    ),
                ]
              : const [],
        ),
      );

  test('lifecycle does not infer process order from a server link', () {
    final plan = PrototypeComposer().compose(
      CompositionInput(
        blueprint: linkedDeployments(bidirectional: false),
        catalog: builtInCatalog(),
      ),
    );
    expect(plan.lifecycle.startOrder, ['deploy.a', 'deploy.b']);
    expect(plan.lifecycle.readyOrder, ['deploy.a', 'deploy.b']);
    expect(
      plan.dependencies.edges.any(
        (edge) =>
            edge.kind == DependencyKind.startBefore &&
            edge.from == 'deploy.b' &&
            edge.to == 'deploy.a',
      ),
      isFalse,
    );
    expect(
      plan.diagnostics.any((item) => item.code == 'LIFECYCLE-01'),
      isTrue,
    );
    expect(
      plan.diagnostics
          .singleWhere((item) => item.code == 'LIFECYCLE-03')
          .explanation,
      contains('部署 deploy.a 调用 deploy.b'),
    );
  });

  test('readiness dependency changes ready order without changing startup', () {
    final plan = PrototypeComposer().compose(
      CompositionInput(
        blueprint: linkedDeployments(
          bidirectional: false,
          readyAfterRef: 'deploy.b',
        ),
        catalog: builtInCatalog(),
      ),
    );

    expect(plan.lifecycle.startOrder, ['deploy.a', 'deploy.b']);
    expect(plan.lifecycle.readyOrder, ['deploy.b', 'deploy.a']);
    expect(
      plan.dependencies.edges,
      contains(
        predicate<DependencyEdge>(
          (edge) =>
              edge.kind == DependencyKind.readyBefore &&
              edge.from == 'deploy.b' &&
              edge.to == 'deploy.a',
        ),
      ),
    );
    expect(
      plan.diagnostics.any((item) => item.code == 'LIFECYCLE-03'),
      isTrue,
    );
  });

  test('bidirectional server links leave startup order ambiguous', () {
    final plan = PrototypeComposer().compose(
      CompositionInput(
        blueprint: linkedDeployments(bidirectional: true),
        catalog: builtInCatalog(),
      ),
    );
    expect(
      plan.diagnostics.any(
        (item) => item.code == 'LIFECYCLE-02' && !item.blocking,
      ),
      isTrue,
    );
    expect(
      plan.lifecycle.diagnostics.join(' '),
      contains('双向服务器链路'),
    );
  });

  test('multiple deployments without dependencies keep a lifecycle gap', () {
    final plan = PrototypeComposer().compose(
      CompositionInput(
        blueprint: linkedDeployments(
          bidirectional: false,
          withLinks: false,
        ),
        catalog: builtInCatalog(),
      ),
    );
    expect(
      plan.diagnostics.any(
        (item) => item.code == 'LIFECYCLE-01' && !item.blocking,
      ),
      isTrue,
    );
  });

  test('invalid and duplicate provider references remain blocking gaps', () {
    const artifact = ArtifactSource(
      kind: SourceKind.inline,
      id: 'artifact.duplicate',
      version: '0.1.0',
      digest: 'sha256:test',
      license: 'MIT',
    );
    final blueprint = _blueprint(
      bindings: const [
        ProviderBinding(
          contractRef: 'contract.login',
          providerId: 'provider.one',
          artifactRef: 'artifact.duplicate',
        ),
        ProviderBinding(
          contractRef: 'contract.login',
          providerId: 'provider.two',
        ),
        ProviderBinding(
          contractRef: 'contract.missing',
          providerId: 'provider.unknown',
          artifactRef: 'artifact.duplicate',
        ),
      ],
      artifacts: const [artifact, artifact],
      repositories: const [
        RepositorySpec(id: 'repo.duplicate', url: 'https://repo.invalid'),
        RepositorySpec(id: 'repo.duplicate', url: 'https://mirror.invalid'),
      ],
    );
    final plan = PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );

    expect(plan.bindings, isEmpty);
    expect(plan.gaps.single.contractRef, 'contract.login');
    expect(
      plan.diagnostics.where((item) => item.code == 'RULE-13'),
      isNotEmpty,
    );
    expect(
      plan.diagnostics
          .any((item) => item.path == 'artifacts.artifact.duplicate'),
      isTrue,
    );
    expect(
      plan.diagnostics
          .any((item) => item.path == 'repositories.repo.duplicate'),
      isTrue,
    );
  });

  test('provider ids cannot alias different module or source definitions', () {
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'provider-conflict', name: 'Provider'),
      requirements: const RequirementGraph(
        nodes: [
          RequirementNode(id: 'login', description: 'login'),
          RequirementNode(id: 'save', description: 'save'),
        ],
      ),
      bindings: const [
        ProviderBinding(
          contractRef: 'contract.login',
          providerId: 'shared.provider',
          moduleId: 'module.login',
        ),
        ProviderBinding(
          contractRef: 'contract.save',
          providerId: 'shared.provider',
          moduleId: 'module.save',
        ),
      ],
    );
    final plan = PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );

    expect(plan.bindings, isEmpty);
    expect(
      plan.diagnostics.any(
        (item) =>
            item.code == 'RULE-13' &&
            item.path.startsWith('bindings.contract.'),
      ),
      isTrue,
    );
  });

  test('selection resolver expands implies and reports excludes', () {
    final catalog = CatalogSnapshot(
      version: 'test',
      categories: const [
        CatalogCategory(
          id: 'topic.01',
          number: '01',
          title: 'test',
          optionIds: ['A', 'B', 'C'],
        ),
        CatalogCategory(
          id: 'topic.22',
          number: '22',
          title: '扩展',
          optionIds: const [],
          extensionSlot: true,
        ),
      ],
      options: const [
        CatalogOption(
          id: 'A',
          categoryId: 'topic.01',
          title: 'A',
          description: 'A',
          relation: SelectionRelation.single,
          scope: ScopeKind.project,
          candidates: ['on'],
          implies: ['B'],
          excludes: ['C'],
        ),
        CatalogOption(
          id: 'B',
          categoryId: 'topic.01',
          title: 'B',
          description: 'B',
          relation: SelectionRelation.single,
          scope: ScopeKind.project,
          candidates: ['on'],
        ),
        CatalogOption(
          id: 'C',
          categoryId: 'topic.01',
          title: 'C',
          description: 'C',
          relation: SelectionRelation.single,
          scope: ScopeKind.project,
          candidates: ['on'],
        ),
      ],
    );
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'demo', name: 'Demo'),
      selections: const [
        Selection(
          id: 'selection.a.demo',
          optionId: 'A',
          relation: SelectionRelation.single,
          scope: ScopeKind.project,
          scopeRef: 'demo',
          values: ['on'],
        ),
        Selection(
          id: 'selection.c.demo',
          optionId: 'C',
          relation: SelectionRelation.single,
          scope: ScopeKind.project,
          scopeRef: 'demo',
          values: ['on'],
        ),
      ],
    );
    final result = const SelectionResolver().resolve(
      blueprint: blueprint,
      catalog: catalog,
    );
    expect(result.selections.map((item) => item.optionId), contains('B'));
    expect(
      result.diagnostics.any((item) => item.code == 'RULE-06'),
      isTrue,
    );
  });

  test('configuration resolver normalizes source chain and protects secrets',
      () {
    final blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'demo', name: 'Demo'),
      configuration: const [
        ConfigValue(
          path: 'server.port',
          type: 'int',
          value: 8080,
          source: 'user',
          scope: ScopeKind.project,
        ),
        ConfigValue(
          path: 'auth.credential',
          type: 'string',
          value: 'secret',
          source: 'user',
          scope: ScopeKind.project,
          sensitive: true,
        ),
      ],
    );
    final result = const ConfigurationResolver().resolve(blueprint);
    expect(result.values, hasLength(2));
    expect(
        result.values
            .firstWhere((item) => item.path == 'server.port')
            .sourceChain,
        ['user']);
    expect(
      result.diagnostics.any((item) => item.path.contains('auth.credential')),
      isTrue,
    );
  });

  test(
      'scenario preset is saved as sourced suggestion without changing selections',
      () {
    final catalog = builtInCatalog();
    final blueprint = _blueprint();
    final suggested = const ScenarioPresetUseCase().apply(
      blueprint: blueprint,
      catalog: catalog,
      recipeId: 'RECIPE-03',
    );
    final item = (suggested.extensions['scenarioSuggestions'] as List).single;

    expect(item['source'], 'catalog:${catalog.version}');
    expect(item['decision'], DecisionState.pending.name);
    expect(item['scenario'], contains('实时回合'));
    expect(suggested.selections, blueprint.selections);
    expect(
      BlueprintCodec()
          .decode(BlueprintCodec().encode(suggested))
          .extensions['scenarioSuggestions'],
      suggested.extensions['scenarioSuggestions'],
    );

    final removed = const ScenarioPresetUseCase().remove(
      blueprint: suggested,
      recipeId: 'RECIPE-03',
    );
    expect(removed.extensions['scenarioSuggestions'], isEmpty);
    expect(removed.selections, blueprint.selections);
    expect(removed.requirements.nodes, blueprint.requirements.nodes);
  });
}

extension on BlueprintDocument {
  BlueprintDocument copyWithForTest({bool endpointConflict = false}) {
    if (!endpointConflict) return this;
    final endpoints = [
      ...architecture.endpoints,
      const BlueprintObject(
        id: 'endpoint.http.duplicate',
        kind: 'endpoint',
        name: 'Duplicate',
        scope: ScopeKind.endpoint,
        attributes: {
          'bind': {'address': '127.0.0.1', 'port': 8080, 'transport': 'http'},
        },
      ),
    ];
    return BlueprintDocument(
      schema: schema,
      schemaVersion: schemaVersion,
      catalogVersion: catalogVersion,
      project: project,
      requirements: requirements,
      architecture: ArchitectureBlueprint(
        regions: architecture.regions,
        roles: architecture.roles,
        deployments: architecture.deployments,
        instanceGroups: architecture.instanceGroups,
        endpoints: endpoints,
        links: architecture.links,
        protocols: architecture.protocols,
        dataDomains: architecture.dataDomains,
        configSets: architecture.configSets,
        executionDomains: architecture.executionDomains,
        pools: architecture.pools,
        tasks: architecture.tasks,
        integrations: architecture.integrations,
        environments: architecture.environments,
      ),
      selections: selections,
      configuration: configuration,
      contracts: contracts,
      bindings: bindings,
      artifacts: artifacts,
      repositories: repositories,
      decisions: decisions,
      openQuestions: openQuestions,
      extensions: extensions,
    );
  }
}
