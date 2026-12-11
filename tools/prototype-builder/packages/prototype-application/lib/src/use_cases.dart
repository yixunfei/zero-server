import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'composition.dart';

class BlueprintDraftUseCase {
  final PrototypeComposer composer;

  const BlueprintDraftUseCase({this.composer = const PrototypeComposer()});

  CompositionPlan review(
    BlueprintDocument blueprint, {
    CatalogSnapshot? catalog,
  }) {
    return composer.compose(
      CompositionInput(
        blueprint: blueprint,
        catalog: catalog ?? builtInCatalog(),
      ),
    );
  }
}

/// Stores a recipe as a reviewable suggestion without silently changing choices.
class ScenarioPresetUseCase {
  const ScenarioPresetUseCase();

  BlueprintDocument apply({
    required BlueprintDocument blueprint,
    required CatalogSnapshot catalog,
    required String recipeId,
  }) {
    final recipe = catalog.recipes.where((item) => item.id == recipeId);
    if (recipe.isEmpty) {
      throw ArgumentError.value(recipeId, 'recipeId', 'Unknown catalog recipe');
    }
    final selected = recipe.first;
    final suggestions = _existingSuggestions(blueprint.extensions);
    suggestions.removeWhere((item) => item['id'] == selected.id);
    suggestions.add({
      'id': selected.id,
      'source': 'catalog:${catalog.version}',
      'scenario': selected.scenario,
      'architectureSuggestion': selected.architecture,
      'failureFocusSuggestion': selected.failureFocus,
      'decision': DecisionState.pending.name,
    });
    suggestions.sort((a, b) => '${a['id']}'.compareTo('${b['id']}'));
    return _withSuggestions(
      blueprint,
      suggestions,
      catalogVersion: catalog.version,
    );
  }

  /// 移除一条场景参考建议；不触碰需求、选择或架构。
  BlueprintDocument remove({
    required BlueprintDocument blueprint,
    required String recipeId,
  }) {
    final suggestions = _existingSuggestions(blueprint.extensions)
      ..removeWhere((item) => item['id'] == recipeId);
    return _withSuggestions(blueprint, suggestions);
  }

  BlueprintDocument _withSuggestions(
    BlueprintDocument blueprint,
    List<Map<String, dynamic>> suggestions, {
    String? catalogVersion,
  }) {
    final extensions = Map<String, dynamic>.from(blueprint.extensions)
      ..['scenarioSuggestions'] = suggestions;
    return BlueprintDocument(
      schema: blueprint.schema,
      schemaVersion: blueprint.schemaVersion,
      catalogVersion: catalogVersion ?? blueprint.catalogVersion,
      project: blueprint.project,
      requirements: blueprint.requirements,
      architecture: blueprint.architecture,
      selections: blueprint.selections,
      configuration: blueprint.configuration,
      contracts: blueprint.contracts,
      bindings: blueprint.bindings,
      artifacts: blueprint.artifacts,
      repositories: blueprint.repositories,
      decisions: blueprint.decisions,
      openQuestions: blueprint.openQuestions,
      extensions: extensions,
    );
  }

  List<Map<String, dynamic>> _existingSuggestions(
    Map<String, dynamic> extensions,
  ) {
    final current = extensions['scenarioSuggestions'];
    if (current is! List) return [];
    return current
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }
}
