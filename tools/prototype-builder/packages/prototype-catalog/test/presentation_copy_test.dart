import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:test/test.dart';

/// 目录展示字段与稳定候选键分开检查，避免为了清理文案改变已保存的选择。
void main() {
  final catalog = builtInCatalog();
  final discouraged = RegExp('配方|票据|证明|兑换|能力|家庭组织关联|频道');

  test('catalog display surfaces use natural text without changing keys', () {
    final texts = <String>[
      for (final category in catalog.categories) category.title,
      for (final option in catalog.options) ...[
        catalogNaturalizeText(option.title),
        catalogNaturalizeText(option.description),
        catalogNaturalizeText(option.scenarioSpecification ?? ''),
        catalogNaturalizeText(catalogCandidateSpecificationDisplayText(
          option.id,
          option.candidateSpecification ?? '',
        )),
        for (final candidate in option.candidates)
          catalogCandidateDisplayLabel(option.id, candidate),
        for (final candidate in option.candidates)
          catalogNaturalizeText(
              catalogCandidatePresentation(option.id, candidate)?.description ??
                  ''),
      ],
      for (final field in catalog.configurationFields) ...[
        field.activation,
        field.validation,
        field.categoryTitle,
      ],
      for (final policy in catalog.policies) ...[
        catalogNaturalizeText(policy.summary),
        catalogNaturalizeText(policy.trigger),
        catalogNaturalizeText(policy.actions),
        catalogNaturalizeText(policy.parametersAndAcceptance),
      ],
      for (final recipe in catalog.recipes) ...[
        catalogNaturalizeText(recipe.scenario),
        catalogNaturalizeText(recipe.architecture),
        catalogNaturalizeText(recipe.failureFocus),
      ],
      for (final capability in catalog.verticalCapabilities) ...[
        catalogNaturalizeText(capability.title),
        catalogNaturalizeText(capability.summary),
        ...capability.normalCases.map(catalogNaturalizeText),
        ...capability.failureCases.map(catalogNaturalizeText),
        ...capability.recoveryCases.map(catalogNaturalizeText),
        ...capability.acceptanceCases.map(catalogNaturalizeText),
      ],
    ];
    expect(texts.where(discouraged.hasMatch), isEmpty);
    expect(catalog.option('REALM.CHANNEL')!.candidates, contains('固定频道'));
    expect(catalogCandidateDisplayLabel('REALM.CHANNEL', '固定频道'), '固定分线');
    expect(catalog.option('AUTH.TICKET')!.candidates, contains('设备证明'));
    expect(catalogCandidateDisplayLabel('AUTH.TICKET', '设备证明'), '设备校验');
    expect(catalog.option('GAME.RULES')!.candidates, contains('玩法配方'));
    expect(catalogCandidateDisplayLabel('GAME.RULES', '玩法配方'), '玩法模板');
    expect(catalog.recipeIds, contains('RECIPE-08'));
    expect(
      catalog.verticalCapabilities
          .firstWhere((item) => item.id == 'CAP.IDENTITY_ACCESS')
          .recipeIds,
      contains('RECIPE-01'),
    );
  });

  test('invalid catalog diagnostics use the same natural vocabulary', () {
    final json = catalog.toJson();
    json['verticalCapabilities'] = [
      const CatalogVerticalCapability(
        id: 'invalid',
        title: '',
        summary: '',
        recipeIds: ['missing'],
        topicNumbers: ['missing'],
        normalCases: [],
        failureCases: [],
        recoveryCases: [],
        acceptanceCases: [],
        source: '',
      ).toJson(),
    ];
    final diagnostics =
        const CatalogValidator().validate(CatalogSnapshot.fromJson(json));
    expect(diagnostics, isNotEmpty);
    expect(
        diagnostics.map((item) => item.explanation).where(discouraged.hasMatch),
        isEmpty);
  });
}
