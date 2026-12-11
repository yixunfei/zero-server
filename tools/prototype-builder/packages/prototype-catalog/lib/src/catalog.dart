import 'package:prototype_domain/prototype_domain.dart';

/// 候选区的语义类型。
///
/// [SelectionRelation] 只回答“能选几个”，这里回答“选的是什么”。两者分开
/// 后，流程节点、建议默认值、预算维度和实现候选不再共用同一套文案。
enum CatalogCandidateKind {
  /// 可替换的实现、产品、provider 或技术栈。
  implementation,

  /// 项目要纳入的业务能力、职责或治理项。
  capability,

  /// 在同一目标下可组合或互斥的方案策略。
  strategy,

  /// 有顺序、分支或依赖的流程节点/状态。
  workflow,

  /// 建议默认值；不是实现候选。
  value,

  /// 预算、目标或覆盖维度；选中表示要定义该维度。
  dimension,
}

class CatalogOption {
  final String id;
  final String categoryId;
  final String title;
  final String description;
  final SelectionRelation relation;
  final CatalogCandidateKind candidateKind;
  final ScopeKind scope;
  final String relationSpecification;
  final String? candidateSpecification;
  final String? scenarioSpecification;
  final String? defaultCandidate;
  final String source;
  final List<String> candidates;
  final List<String> requires;
  final List<String> excludes;
  final List<String> implies;
  final List<String> configPaths;
  final List<String> policyIds;
  final List<String> scenarioTags;
  final ObjectStatus status;

  const CatalogOption({
    required this.id,
    required this.categoryId,
    required this.title,
    required this.description,
    required this.relation,
    this.candidateKind = CatalogCandidateKind.implementation,
    required this.scope,
    this.relationSpecification = '',
    this.candidateSpecification,
    this.scenarioSpecification,
    this.defaultCandidate,
    this.source = 'builtin',
    this.candidates = const [],
    this.requires = const [],
    this.excludes = const [],
    this.implies = const [],
    this.configPaths = const [],
    this.policyIds = const [],
    this.scenarioTags = const [],
    this.status = const ObjectStatus(tool: ToolCapabilityState.browsable),
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'categoryId': categoryId,
        'title': title,
        'description': description,
        'relation': relation.name,
        'candidateKind': candidateKind.name,
        'scope': scope.name,
        'relationSpecification': relationSpecification,
        if (candidateSpecification != null)
          'candidateSpecification': candidateSpecification,
        if (scenarioSpecification != null)
          'scenarioSpecification': scenarioSpecification,
        if (defaultCandidate != null) 'defaultCandidate': defaultCandidate,
        'source': source,
        'candidates': candidates,
        'requires': requires,
        'excludes': excludes,
        'implies': implies,
        'configPaths': configPaths,
        'policyIds': policyIds,
        'scenarioTags': scenarioTags,
        'status': status.toJson(),
      };

  factory CatalogOption.fromJson(Map<String, dynamic> json) => CatalogOption(
        id: json['id'] as String,
        categoryId: json['categoryId'] as String,
        title: json['title'] as String,
        description: json['description'] as String,
        relation: SelectionRelation.values.byName(json['relation'] as String),
        candidateKind: CatalogCandidateKind.values.byName(
          json['candidateKind'] as String? ?? 'implementation',
        ),
        scope: ScopeKind.values.byName(json['scope'] as String),
        relationSpecification: json['relationSpecification'] as String? ?? '',
        candidateSpecification: json['candidateSpecification'] as String?,
        scenarioSpecification: json['scenarioSpecification'] as String?,
        defaultCandidate: json['defaultCandidate'] as String?,
        source: json['source'] as String? ?? 'builtin',
        candidates:
            (json['candidates'] as List<dynamic>? ?? const []).cast<String>(),
        requires:
            (json['requires'] as List<dynamic>? ?? const []).cast<String>(),
        excludes:
            (json['excludes'] as List<dynamic>? ?? const []).cast<String>(),
        implies: (json['implies'] as List<dynamic>? ?? const []).cast<String>(),
        configPaths:
            (json['configPaths'] as List<dynamic>? ?? const []).cast<String>(),
        policyIds:
            (json['policyIds'] as List<dynamic>? ?? const []).cast<String>(),
        scenarioTags:
            (json['scenarioTags'] as List<dynamic>? ?? const []).cast<String>(),
        status: ObjectStatus.fromJson(
          Map<String, dynamic>.from(json['status'] as Map? ?? const {}),
        ),
      );
}

class CatalogCategory {
  final String id;
  final String number;
  final String title;
  final List<String> optionIds;
  final bool extensionSlot;

  const CatalogCategory({
    required this.id,
    required this.number,
    required this.title,
    required this.optionIds,
    this.extensionSlot = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'number': number,
        'title': title,
        'optionIds': optionIds,
        'extensionSlot': extensionSlot,
      };

  factory CatalogCategory.fromJson(Map<String, dynamic> json) =>
      CatalogCategory(
        id: json['id'] as String,
        number: json['number'] as String,
        title: json['title'] as String,
        optionIds:
            (json['optionIds'] as List<dynamic>? ?? const []).cast<String>(),
        extensionSlot: json['extensionSlot'] as bool? ?? false,
      );
}

class CatalogRecipe {
  final String id;
  final String scenario;
  final String architecture;
  final String failureFocus;

  const CatalogRecipe({
    required this.id,
    required this.scenario,
    required this.architecture,
    required this.failureFocus,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'scenario': scenario,
        'architecture': architecture,
        'failureFocus': failureFocus,
      };

  factory CatalogRecipe.fromJson(Map<String, dynamic> json) => CatalogRecipe(
        id: json['id'] as String,
        scenario: json['scenario'] as String,
        architecture: json['architecture'] as String,
        failureFocus: json['failureFocus'] as String,
      );
}

/// A game-facing vertical capability mapped to the scenario recipes and
/// architecture topics that must be reviewed to express it.
class CatalogVerticalCapability {
  final String id;
  final String title;
  final String summary;
  final List<String> recipeIds;
  final List<String> topicNumbers;
  final List<String> normalCases;
  final List<String> failureCases;
  final List<String> recoveryCases;
  final List<String> acceptanceCases;
  final String source;
  final ObjectStatus status;

  const CatalogVerticalCapability({
    required this.id,
    required this.title,
    required this.summary,
    required this.recipeIds,
    required this.topicNumbers,
    required this.normalCases,
    required this.failureCases,
    required this.recoveryCases,
    required this.acceptanceCases,
    required this.source,
    this.status = const ObjectStatus(),
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'summary': summary,
        'recipeIds': recipeIds,
        'topicNumbers': topicNumbers,
        'normalCases': normalCases,
        'failureCases': failureCases,
        'recoveryCases': recoveryCases,
        'acceptanceCases': acceptanceCases,
        'source': source,
        'status': status.toJson(),
      };

  factory CatalogVerticalCapability.fromJson(Map<String, dynamic> json) =>
      CatalogVerticalCapability(
        id: json['id'] as String,
        title: json['title'] as String,
        summary: json['summary'] as String,
        recipeIds:
            (json['recipeIds'] as List<dynamic>? ?? const []).cast<String>(),
        topicNumbers:
            (json['topicNumbers'] as List<dynamic>? ?? const []).cast<String>(),
        normalCases:
            (json['normalCases'] as List<dynamic>? ?? const []).cast<String>(),
        failureCases:
            (json['failureCases'] as List<dynamic>? ?? const []).cast<String>(),
        recoveryCases: (json['recoveryCases'] as List<dynamic>? ?? const [])
            .cast<String>(),
        acceptanceCases: (json['acceptanceCases'] as List<dynamic>? ?? const [])
            .cast<String>(),
        source: json['source'] as String,
        status: ObjectStatus.fromJson(
          Map<String, dynamic>.from(json['status'] as Map? ?? const {}),
        ),
      );
}

/// A reusable game-flow track that can be combined with other scenario tracks.
class CatalogScenario {
  final String id;
  final String title;
  final String summary;
  final List<String> flow;
  final List<String> capabilityIds;
  final List<String> recipeIds;
  final List<String> topicNumbers;
  final List<String> failureCases;
  final List<String> recoveryCases;
  final List<String> acceptanceCases;
  final String source;
  final ObjectStatus status;

  const CatalogScenario({
    required this.id,
    required this.title,
    required this.summary,
    required this.flow,
    required this.capabilityIds,
    required this.recipeIds,
    required this.topicNumbers,
    required this.failureCases,
    required this.recoveryCases,
    required this.acceptanceCases,
    required this.source,
    this.status = const ObjectStatus(),
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'summary': summary,
        'flow': flow,
        'capabilityIds': capabilityIds,
        'recipeIds': recipeIds,
        'topicNumbers': topicNumbers,
        'failureCases': failureCases,
        'recoveryCases': recoveryCases,
        'acceptanceCases': acceptanceCases,
        'source': source,
        'status': status.toJson(),
      };

  factory CatalogScenario.fromJson(Map<String, dynamic> json) =>
      CatalogScenario(
        id: json['id'] as String,
        title: json['title'] as String,
        summary: json['summary'] as String,
        flow: (json['flow'] as List<dynamic>? ?? const []).cast<String>(),
        capabilityIds: (json['capabilityIds'] as List<dynamic>? ?? const [])
            .cast<String>(),
        recipeIds:
            (json['recipeIds'] as List<dynamic>? ?? const []).cast<String>(),
        topicNumbers:
            (json['topicNumbers'] as List<dynamic>? ?? const []).cast<String>(),
        failureCases:
            (json['failureCases'] as List<dynamic>? ?? const []).cast<String>(),
        recoveryCases: (json['recoveryCases'] as List<dynamic>? ?? const [])
            .cast<String>(),
        acceptanceCases: (json['acceptanceCases'] as List<dynamic>? ?? const [])
            .cast<String>(),
        source: json['source'] as String,
        status: ObjectStatus.fromJson(
          Map<String, dynamic>.from(json['status'] as Map? ?? const {}),
        ),
      );
}

/// A policy row from the option decision tables. Keeping the prose as data
/// allows the workbench and reports to show the same source-backed contract.
class CatalogPolicy {
  final String id;
  final String categoryNumber;
  final String summary;
  final String trigger;
  final String actions;
  final String parametersAndAcceptance;
  final String source;

  const CatalogPolicy({
    required this.id,
    required this.categoryNumber,
    this.summary = '',
    this.trigger = '',
    this.actions = '',
    this.parametersAndAcceptance = '',
    required this.source,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'categoryNumber': categoryNumber,
        'summary': summary,
        'trigger': trigger,
        'actions': actions,
        'parametersAndAcceptance': parametersAndAcceptance,
        'source': source,
      };

  factory CatalogPolicy.fromJson(Map<String, dynamic> json) => CatalogPolicy(
        id: json['id'] as String,
        categoryNumber: json['categoryNumber'] as String,
        summary: json['summary'] as String? ?? '',
        trigger: json['trigger'] as String? ?? '',
        actions: json['actions'] as String? ?? '',
        parametersAndAcceptance:
            json['parametersAndAcceptance'] as String? ?? '',
        source: json['source'] as String,
      );
}

class CatalogDocumentSource {
  final String path;
  final String sha256;
  final int rowCount;

  const CatalogDocumentSource({
    required this.path,
    required this.sha256,
    required this.rowCount,
  });

  Map<String, dynamic> toJson() => {
        'path': path,
        'sha256': sha256,
        'rowCount': rowCount,
      };

  factory CatalogDocumentSource.fromJson(Map<String, dynamic> json) =>
      CatalogDocumentSource(
        path: json['path'] as String,
        sha256: json['sha256'] as String,
        rowCount: json['rowCount'] as int,
      );
}

/// A typed configuration dictionary row. `source` is the documented default
/// or activation rule; it is not a runtime secret or a resolved value.
class CatalogConfigurationField {
  final String path;
  final String type;
  final String activation;
  final String validation;
  final String categoryNumber;
  final String categoryTitle;
  final String source;

  const CatalogConfigurationField({
    required this.path,
    required this.type,
    required this.activation,
    required this.validation,
    required this.categoryNumber,
    required this.categoryTitle,
    required this.source,
  });

  Map<String, dynamic> toJson() => {
        'path': path,
        'type': type,
        'activation': activation,
        'validation': validation,
        'categoryNumber': categoryNumber,
        'categoryTitle': categoryTitle,
        'source': source,
      };

  factory CatalogConfigurationField.fromJson(Map<String, dynamic> json) =>
      CatalogConfigurationField(
        path: json['path'] as String,
        type: json['type'] as String,
        activation: json['activation'] as String,
        validation: json['validation'] as String,
        categoryNumber: json['categoryNumber'] as String,
        categoryTitle: json['categoryTitle'] as String,
        source: json['source'] as String,
      );
}

class CatalogSnapshot {
  final String version;
  final List<CatalogCategory> categories;
  final List<CatalogOption> options;
  final List<String> policyIds;
  final List<String> configurationPaths;
  final List<String> recipeIds;
  final List<CatalogRecipe> recipes;
  final List<CatalogPolicy> policies;
  final List<CatalogConfigurationField> configurationFields;
  final List<CatalogDocumentSource> sources;
  final List<CatalogVerticalCapability> verticalCapabilities;
  final List<CatalogScenario> scenarios;

  const CatalogSnapshot({
    required this.version,
    required this.categories,
    required this.options,
    this.policyIds = const [],
    this.configurationPaths = const [],
    this.recipeIds = const [],
    this.recipes = const [],
    this.policies = const [],
    this.configurationFields = const [],
    this.sources = const [],
    this.verticalCapabilities = const [],
    this.scenarios = const [],
  });

  CatalogOption? option(String id) {
    for (final value in options) {
      if (value.id == id) return value;
    }
    return null;
  }

  CatalogPolicy? policy(String id) {
    for (final value in policies) {
      if (value.id == id) return value;
    }
    return null;
  }

  CatalogConfigurationField? configurationField(String path) {
    for (final value in configurationFields) {
      if (value.path == path) return value;
    }
    return null;
  }

  CatalogVerticalCapability? verticalCapability(String id) {
    for (final value in verticalCapabilities) {
      if (value.id == id) return value;
    }
    return null;
  }

  CatalogScenario? scenario(String id) {
    for (final value in scenarios) {
      if (value.id == id) return value;
    }
    return null;
  }

  bool get hasAllTopics =>
      categories.map((category) => category.number).toSet().containsAll(
            List.generate(21, (index) => '${index + 1}'.padLeft(2, '0')),
          );

  Map<String, dynamic> toJson() => {
        'version': version,
        'categories': categories.map((e) => e.toJson()).toList(),
        'options': options.map((e) => e.toJson()).toList(),
        'policyIds': policyIds,
        'configurationPaths': configurationPaths,
        'recipeIds': recipeIds,
        'recipes': recipes.map((recipe) => recipe.toJson()).toList(),
        'policies': policies.map((policy) => policy.toJson()).toList(),
        'configurationFields':
            configurationFields.map((field) => field.toJson()).toList(),
        'sources': sources.map((source) => source.toJson()).toList(),
        'verticalCapabilities':
            verticalCapabilities.map((item) => item.toJson()).toList(),
        'scenarios': scenarios.map((item) => item.toJson()).toList(),
      };

  factory CatalogSnapshot.fromJson(Map<String, dynamic> json) =>
      CatalogSnapshot(
        version: json['version'] as String,
        categories: (json['categories'] as List<dynamic>)
            .map((item) => CatalogCategory.fromJson(
                Map<String, dynamic>.from(item as Map)))
            .toList(growable: false),
        options: (json['options'] as List<dynamic>)
            .map((item) =>
                CatalogOption.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList(growable: false),
        policyIds:
            (json['policyIds'] as List<dynamic>? ?? const []).cast<String>(),
        configurationPaths:
            (json['configurationPaths'] as List<dynamic>? ?? const [])
                .cast<String>(),
        recipeIds:
            (json['recipeIds'] as List<dynamic>? ?? const []).cast<String>(),
        recipes: (json['recipes'] as List<dynamic>? ?? const [])
            .map((item) =>
                CatalogRecipe.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList(growable: false),
        policies: (json['policies'] as List<dynamic>? ?? const [])
            .map((item) =>
                CatalogPolicy.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList(growable: false),
        configurationFields:
            (json['configurationFields'] as List<dynamic>? ?? const [])
                .map((item) => CatalogConfigurationField.fromJson(
                    Map<String, dynamic>.from(item as Map)))
                .toList(growable: false),
        sources: (json['sources'] as List<dynamic>? ?? const [])
            .map((item) => CatalogDocumentSource.fromJson(
                Map<String, dynamic>.from(item as Map)))
            .toList(growable: false),
        verticalCapabilities:
            (json['verticalCapabilities'] as List<dynamic>? ?? const [])
                .map((item) => CatalogVerticalCapability.fromJson(
                    Map<String, dynamic>.from(item as Map)))
                .toList(growable: false),
        scenarios: (json['scenarios'] as List<dynamic>? ?? const [])
            .map((item) => CatalogScenario.fromJson(
                Map<String, dynamic>.from(item as Map)))
            .toList(growable: false),
      );
}

class CatalogValidator {
  const CatalogValidator();

  List<Diagnostic> validate(CatalogSnapshot snapshot) {
    final diagnostics = <Diagnostic>[];
    final categoryIds = _validateCategories(snapshot, diagnostics);
    _validateOptions(snapshot, categoryIds, diagnostics);
    final policyIds = _validatePolicies(snapshot, diagnostics);
    _validatePolicyReferences(snapshot, policyIds, diagnostics);
    _validateConfigurationFields(snapshot, diagnostics);
    _validateSources(snapshot, diagnostics);
    _validateVerticalCapabilities(snapshot, diagnostics);
    _validateScenarios(snapshot, diagnostics);
    _validateCompleteTopicSet(snapshot, diagnostics);
    return diagnostics;
  }

  Set<String> _validateCategories(
    CatalogSnapshot snapshot,
    List<Diagnostic> diagnostics,
  ) {
    final ids = <String>{};
    for (final category in snapshot.categories) {
      if (!ids.add(category.id)) {
        diagnostics.add(
          Diagnostic(
            code: 'CAT-01',
            severity: DiagnosticSeverity.error,
            path: 'categories.${category.id}',
            explanation: '目录分类 ID 重复。',
            blocking: true,
          ),
        );
      }
      final number = int.tryParse(category.number);
      if (category.number != '22' &&
          (number == null || number < 1 || number > 21)) {
        diagnostics.add(
          Diagnostic(
            code: 'CAT-02',
            severity: DiagnosticSeverity.error,
            path: 'categories.${category.id}.number',
            explanation: '目录编号必须是 01–21，或第 22 项扩展槽。',
            blocking: true,
          ),
        );
      }
      if (category.number == '22' && !category.extensionSlot) {
        diagnostics.add(
          Diagnostic(
            code: 'CAT-03',
            severity: DiagnosticSeverity.error,
            path: 'categories.${category.id}',
            explanation: '第 22 项必须保持未命名扩展槽。',
            blocking: true,
          ),
        );
      }
    }
    return ids;
  }

  Set<String> _validateOptions(
    CatalogSnapshot snapshot,
    Set<String> categoryIds,
    List<Diagnostic> diagnostics,
  ) {
    final ids = snapshot.options.map((option) => option.id).toSet();
    final visited = <String>{};
    final categoriesById = {
      for (final category in snapshot.categories) category.id: category,
    };
    for (final option in snapshot.options) {
      if (!visited.add(option.id)) {
        diagnostics.add(
          Diagnostic(
            code: 'CAT-01',
            severity: DiagnosticSeverity.error,
            path: 'options.${option.id}',
            explanation: '选项 ID 重复。',
            blocking: true,
          ),
        );
      }
      if (!categoryIds.contains(option.categoryId)) {
        diagnostics.add(
          Diagnostic(
            code: 'CAT-04',
            severity: DiagnosticSeverity.error,
            path: 'options.${option.id}.categoryId',
            explanation: '选项引用不存在的目录分类。',
            blocking: true,
          ),
        );
      }
      if (categoriesById[option.categoryId]?.number == '22') {
        diagnostics.add(
          Diagnostic(
            code: 'CAT-03',
            severity: DiagnosticSeverity.error,
            path: 'options.${option.id}.categoryId',
            explanation: '第 22 项是未命名扩展槽，不能声明功能候选。',
            blocking: true,
          ),
        );
      }
      if (option.defaultCandidate != null &&
          !option.candidates.contains(option.defaultCandidate)) {
        diagnostics.add(
          Diagnostic(
            code: 'CAT-07',
            severity: DiagnosticSeverity.error,
            path: 'options.${option.id}.defaultCandidate',
            explanation: '默认候选必须属于该选项声明的候选集合。',
            blocking: true,
          ),
        );
      }
      _validateOptionRelations(option, ids, diagnostics);
    }
    for (final category in snapshot.categories) {
      for (final optionId in category.optionIds) {
        final option = snapshot.option(optionId);
        if (option == null) {
          diagnostics.add(
            Diagnostic(
              code: 'CAT-06',
              severity: DiagnosticSeverity.error,
              path: 'categories.${category.id}.optionIds',
              relatedIds: [category.id, optionId],
              explanation: '目录分类引用不存在的候选 $optionId。',
              suggestions: const ['补充候选项或移除悬空引用。'],
              blocking: true,
            ),
          );
        } else if (option.categoryId != category.id) {
          diagnostics.add(
            Diagnostic(
              code: 'CAT-15',
              severity: DiagnosticSeverity.error,
              path: 'categories.${category.id}.optionIds',
              relatedIds: [category.id, optionId, option.categoryId],
              explanation: '候选 $optionId 被列在与其 categoryId 不一致的分类中。',
              blocking: true,
            ),
          );
        }
      }
    }
    for (final option in snapshot.options) {
      final category = categoriesById[option.categoryId];
      if (category == null || category.optionIds.contains(option.id)) continue;
      diagnostics.add(
        Diagnostic(
          code: 'CAT-15',
          severity: DiagnosticSeverity.error,
          path: 'options.${option.id}.categoryId',
          relatedIds: [option.id, category.id],
          explanation: '候选未列入其 categoryId 指向的分类。',
          blocking: true,
        ),
      );
    }
    return ids;
  }

  void _validateOptionRelations(
    CatalogOption option,
    Set<String> optionIds,
    List<Diagnostic> diagnostics,
  ) {
    for (final relation in [
      ...option.requires,
      ...option.excludes,
      ...option.implies,
    ]) {
      if (optionIds.contains(relation)) continue;
      diagnostics.add(
        Diagnostic(
          code: 'CAT-06',
          severity: DiagnosticSeverity.error,
          path: 'options.${option.id}.relations',
          relatedIds: [option.id, relation],
          explanation: '选项关系引用不存在的候选 $relation。',
          suggestions: const ['修正关系 ID 或补充候选目录项。'],
          blocking: true,
        ),
      );
    }
  }

  Set<String> _validatePolicies(
    CatalogSnapshot snapshot,
    List<Diagnostic> diagnostics,
  ) {
    final ids = <String>{};
    for (final policy in snapshot.policies) {
      if (!ids.add(policy.id)) {
        diagnostics.add(
          Diagnostic(
            code: 'CAT-08',
            severity: DiagnosticSeverity.error,
            path: 'policies.${policy.id}',
            explanation: '策略 ID 重复。',
            blocking: true,
          ),
        );
      }
      if (policy.source.isEmpty ||
          (policy.summary.isEmpty && policy.trigger.isEmpty)) {
        diagnostics.add(
          Diagnostic(
            code: 'CAT-09',
            severity: DiagnosticSeverity.error,
            path: 'policies.${policy.id}',
            explanation: '策略必须保留来源和摘要或触发条件。',
            blocking: true,
          ),
        );
      }
    }
    return ids;
  }

  void _validatePolicyReferences(
    CatalogSnapshot snapshot,
    Set<String> policyIds,
    List<Diagnostic> diagnostics,
  ) {
    for (final option in snapshot.options) {
      for (final policyId in option.policyIds) {
        if (policyIds.contains(policyId)) continue;
        diagnostics.add(
          Diagnostic(
            code: 'CAT-10',
            severity: DiagnosticSeverity.error,
            path: 'options.${option.id}.policyIds',
            relatedIds: [option.id, policyId],
            explanation: '选项引用未载入的策略 $policyId。',
            blocking: true,
          ),
        );
      }
    }
  }

  void _validateConfigurationFields(
    CatalogSnapshot snapshot,
    List<Diagnostic> diagnostics,
  ) {
    final paths = <String>{};
    for (final field in snapshot.configurationFields) {
      if (!paths.add(field.path)) {
        diagnostics.add(
          Diagnostic(
            code: 'CAT-11',
            severity: DiagnosticSeverity.error,
            path: 'configurationFields.${field.path}',
            explanation: '配置字段路径重复。',
            blocking: true,
          ),
        );
      }
      if (field.type.isEmpty || field.source.isEmpty) {
        diagnostics.add(
          Diagnostic(
            code: 'CAT-12',
            severity: DiagnosticSeverity.error,
            path: 'configurationFields.${field.path}',
            explanation: '配置字段必须保留类型和来源。',
            blocking: true,
          ),
        );
      }
    }
  }

  void _validateSources(
    CatalogSnapshot snapshot,
    List<Diagnostic> diagnostics,
  ) {
    final paths = <String>{};
    for (final source in snapshot.sources) {
      if (paths.add(source.path) &&
          RegExp(r'^[0-9a-f]{64}$').hasMatch(source.sha256) &&
          source.rowCount >= 0) {
        continue;
      }
      diagnostics.add(
        Diagnostic(
          code: 'CAT-13',
          severity: DiagnosticSeverity.error,
          path: 'sources.${source.path}',
          explanation: '目录来源必须唯一并含有效摘要和记录数量。',
          blocking: true,
        ),
      );
    }
  }

  void _validateVerticalCapabilities(
    CatalogSnapshot snapshot,
    List<Diagnostic> diagnostics,
  ) {
    final capabilityIds = <String>{};
    final recipeIds = snapshot.recipes.map((recipe) => recipe.id).toSet();
    final categoriesByNumber = {
      for (final category in snapshot.categories) category.number: category,
    };
    for (final capability in snapshot.verticalCapabilities) {
      final path = 'verticalCapabilities.${capability.id}';
      if (!capabilityIds.add(capability.id)) {
        diagnostics.add(_verticalDiagnostic(
          'CAT-16',
          '$path.id',
          '业务功能 ID 重复。',
          [capability.id],
        ));
      }
      if (capability.title.trim().isEmpty ||
          capability.summary.trim().isEmpty ||
          capability.source.trim().isEmpty) {
        diagnostics.add(_verticalDiagnostic(
          'CAT-17',
          path,
          '业务功能必须包含标题、描述和来源。',
          [capability.id],
        ));
      }
      if (capability.topicNumbers.isEmpty || capability.recipeIds.isEmpty) {
        diagnostics.add(_verticalDiagnostic(
          'CAT-17',
          path,
          '业务功能必须关联至少一个主题和场景模板。',
          [capability.id],
        ));
      }
      for (final number in capability.topicNumbers) {
        if (!categoriesByNumber.containsKey(number) || number == '22') {
          diagnostics.add(_verticalDiagnostic(
            'CAT-18',
            '$path.topicNumbers',
            '业务功能引用了不存在或保留的主题 $number。',
            [capability.id, number],
          ));
        }
      }
      for (final recipeId in capability.recipeIds) {
        if (!recipeIds.contains(recipeId)) {
          diagnostics.add(_verticalDiagnostic(
            'CAT-18',
            '$path.recipeIds',
            '业务功能引用了不存在的场景模板 $recipeId。',
            [capability.id, recipeId],
          ));
        }
      }
      if (capability.normalCases.isEmpty ||
          capability.failureCases.isEmpty ||
          capability.recoveryCases.isEmpty ||
          capability.acceptanceCases.isEmpty) {
        diagnostics.add(_verticalDiagnostic(
          'CAT-17',
          path,
          '业务功能必须覆盖正常、失败、恢复和验收场景。',
          [capability.id],
        ));
      }
    }
  }

  Diagnostic _verticalDiagnostic(
    String code,
    String path,
    String explanation,
    List<String> relatedIds,
  ) =>
      Diagnostic(
        code: code,
        severity: DiagnosticSeverity.error,
        path: path,
        relatedIds: relatedIds,
        explanation: explanation,
        blocking: true,
      );

  void _validateScenarios(
    CatalogSnapshot snapshot,
    List<Diagnostic> diagnostics,
  ) {
    final scenarioIds = <String>{};
    final capabilityIds = snapshot.verticalCapabilities
        .map((capability) => capability.id)
        .toSet();
    final recipeIds = snapshot.recipes.map((recipe) => recipe.id).toSet();
    final categoryNumbers =
        snapshot.categories.map((category) => category.number).toSet();
    for (final scenario in snapshot.scenarios) {
      final path = 'scenarios.${scenario.id}';
      if (!scenarioIds.add(scenario.id)) {
        diagnostics.add(_verticalDiagnostic(
          'CAT-16',
          '$path.id',
          '核心场景 ID 重复。',
          [scenario.id],
        ));
      }
      if (scenario.title.trim().isEmpty ||
          scenario.summary.trim().isEmpty ||
          scenario.source.trim().isEmpty ||
          scenario.flow.isEmpty ||
          scenario.recipeIds.isEmpty ||
          scenario.capabilityIds.isEmpty) {
        diagnostics.add(_verticalDiagnostic(
          'CAT-17',
          path,
          '核心场景必须包含标题、流程、业务功能、场景模板和来源。',
          [scenario.id],
        ));
      }
      if (scenario.failureCases.isEmpty ||
          scenario.recoveryCases.isEmpty ||
          scenario.acceptanceCases.isEmpty) {
        diagnostics.add(_verticalDiagnostic(
          'CAT-17',
          path,
          '核心场景必须覆盖失败、恢复和验收案例。',
          [scenario.id],
        ));
      }
      for (final id in scenario.capabilityIds) {
        if (!capabilityIds.contains(id)) {
          diagnostics.add(_verticalDiagnostic(
            'CAT-18',
            '$path.capabilityIds',
            '核心场景引用了不存在的业务功能 $id。',
            [scenario.id, id],
          ));
        }
      }
      for (final id in scenario.recipeIds) {
        if (!recipeIds.contains(id)) {
          diagnostics.add(_verticalDiagnostic(
            'CAT-18',
            '$path.recipeIds',
            '核心场景引用了不存在的场景模板 $id。',
            [scenario.id, id],
          ));
        }
      }
      for (final number in scenario.topicNumbers) {
        if (!categoryNumbers.contains(number) || number == '22') {
          diagnostics.add(_verticalDiagnostic(
            'CAT-18',
            '$path.topicNumbers',
            '核心场景引用了不存在或保留的主题 $number。',
            [scenario.id, number],
          ));
        }
      }
    }
  }

  void _validateCompleteTopicSet(
    CatalogSnapshot snapshot,
    List<Diagnostic> diagnostics,
  ) {
    final expected = {
      ...List.generate(21, (index) => '${index + 1}'.padLeft(2, '0')),
      '22',
    };
    final actual = snapshot.categories.map((category) => category.number);
    final actualSet = actual.toSet();
    if (actual.length != actualSet.length) {
      diagnostics.add(
        const Diagnostic(
          code: 'CAT-14',
          severity: DiagnosticSeverity.error,
          path: 'categories.number',
          explanation: '目录主题编号不能重复。',
          blocking: true,
        ),
      );
    }
    if (actualSet.length != expected.length ||
        !actualSet.containsAll(expected)) {
      diagnostics.add(
        const Diagnostic(
          code: 'CAT-05',
          severity: DiagnosticSeverity.error,
          path: 'categories',
          explanation: '目录没有完整保留 01–21 和 22 空位。',
          blocking: true,
        ),
      );
    }
  }
}
