import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// Normalized user selections and the diagnostics produced while resolving them.
class SelectionResolution {
  final List<Selection> selections;
  final List<Diagnostic> diagnostics;

  const SelectionResolution({
    this.selections = const [],
    this.diagnostics = const [],
  });
}

/// Resolves selection cardinality and catalog relationships without UI state.
class SelectionResolver {
  const SelectionResolver();

  SelectionResolution resolve({
    required BlueprintDocument blueprint,
    required CatalogSnapshot catalog,
  }) {
    final diagnostics = <Diagnostic>[];
    final byOption = {for (final option in catalog.options) option.id: option};
    final selections = _readSelections(blueprint, byOption, diagnostics);
    _expandRelations(blueprint, byOption, selections, diagnostics);
    final normalized = selections.values.toList()
      ..sort((a, b) => _selectionKey(a).compareTo(_selectionKey(b)));
    diagnostics
        .sort((a, b) => '${a.path}:${a.code}'.compareTo('${b.path}:${b.code}'));
    return SelectionResolution(
      selections: List<Selection>.unmodifiable(normalized),
      diagnostics: List<Diagnostic>.unmodifiable(diagnostics),
    );
  }

  Map<String, Selection> _readSelections(
    BlueprintDocument blueprint,
    Map<String, CatalogOption> byOption,
    List<Diagnostic> diagnostics,
  ) {
    final selections = <String, Selection>{};
    final selectionIds = <String>{};
    for (final selection in blueprint.selections) {
      final option = byOption[selection.optionId];
      if (option == null) {
        diagnostics.add(
          Diagnostic(
            code: 'RULE-05',
            severity: DiagnosticSeverity.error,
            path: 'selections.${selection.id}',
            relatedIds: [selection.id, selection.optionId],
            explanation: '选择引用不存在的目录选项。',
            suggestions: const ['从当前目录重新选择，或导入匹配的目录版本。'],
            blocking: true,
          ),
        );
        continue;
      }
      if (!selectionIds.add(selection.id)) {
        diagnostics.add(
          Diagnostic(
            code: 'RULE-05',
            severity: DiagnosticSeverity.error,
            path: 'selections.${selection.id}',
            relatedIds: [selection.id],
            explanation: '选择 ID 重复，无法区分重复对象和推导来源。',
            suggestions: const ['为每个选择分配唯一稳定 ID。'],
            blocking: true,
          ),
        );
        continue;
      }
      final key = _selectionKey(selection);
      if (selections.containsKey(key)) {
        diagnostics.add(
          Diagnostic(
            code: 'RULE-05',
            severity: DiagnosticSeverity.error,
            path: 'selections.${selection.id}',
            relatedIds: [selection.id],
            explanation: '同一作用域存在重复的选项选择。',
            suggestions: const ['合并选择值并保留一个稳定选择 ID。'],
            blocking: true,
          ),
        );
        continue;
      }
      if (selection.relation != option.relation) {
        diagnostics.add(
          Diagnostic(
            code: 'RULE-05',
            severity: DiagnosticSeverity.error,
            path: 'selections.${selection.id}.relation',
            relatedIds: [selection.id, option.id],
            explanation: '选择关系与目录声明不一致。',
            suggestions: ['使用目录声明的 ${option.relation.name} 关系。'],
            blocking: true,
          ),
        );
      }
      final invalidValues = selection.values
          .where((value) => !option.candidates.contains(value))
          .toList();
      if (invalidValues.isNotEmpty) {
        diagnostics.add(
          Diagnostic(
            code: 'RULE-05',
            severity: DiagnosticSeverity.error,
            path: 'selections.${selection.id}.values',
            relatedIds: [selection.id, option.id],
            explanation: '选择包含目录未声明的候选值：${invalidValues.join(', ')}。',
            suggestions: const ['从当前候选列表选择，或更新目录版本。'],
            blocking: true,
          ),
        );
      }
      if (_requiresSingleValue(option.relation) &&
          selection.values.length > 1) {
        diagnostics.add(
          Diagnostic(
            code: 'RULE-05',
            severity: DiagnosticSeverity.error,
            path: 'selections.${selection.id}.values',
            relatedIds: [selection.id, option.id],
            explanation: '单值选择关系不能包含多个候选值。',
            suggestions: const ['只保留一个候选值，或改用多选关系。'],
            blocking: true,
          ),
        );
      }
      selections[key] = selection;
    }
    return selections;
  }

  void _expandRelations(
    BlueprintDocument blueprint,
    Map<String, CatalogOption> byOption,
    Map<String, Selection> selections,
    List<Diagnostic> diagnostics,
  ) {
    final selectedOptions =
        selections.values.map((selection) => selection.optionId).toSet();
    final pendingOptions = selectedOptions.toList()..sort();
    while (pendingOptions.isNotEmpty) {
      final optionId = pendingOptions.removeAt(0);
      final option = byOption[optionId];
      if (option == null) continue;
      _validateRelations(option, selectedOptions, diagnostics);
      _addImpliedSelections(
        blueprint,
        option,
        byOption,
        selections,
        selectedOptions,
        pendingOptions,
        diagnostics,
      );
    }
  }

  void _validateRelations(
    CatalogOption option,
    Set<String> selectedOptions,
    List<Diagnostic> diagnostics,
  ) {
    for (final required in option.requires) {
      if (selectedOptions.contains(required)) continue;
      diagnostics.add(
        Diagnostic(
          code: 'RULE-06',
          severity: DiagnosticSeverity.error,
          path: 'selections.${option.id}.requires',
          relatedIds: [option.id, required],
          explanation: '${option.id} 要求同时选择 $required。',
          suggestions: const ['补充依赖选项，或撤销当前选择。'],
          blocking: true,
        ),
      );
    }
    for (final excluded in option.excludes) {
      if (!selectedOptions.contains(excluded)) continue;
      diagnostics.add(
        Diagnostic(
          code: 'RULE-06',
          severity: DiagnosticSeverity.error,
          path: 'selections.${option.id}.excludes',
          relatedIds: [option.id, excluded],
          explanation: '${option.id} 与 $excluded 不能同时选择。',
          suggestions: const ['保留一个候选方案，并记录排除理由。'],
          blocking: true,
        ),
      );
    }
  }

  void _addImpliedSelections(
    BlueprintDocument blueprint,
    CatalogOption option,
    Map<String, CatalogOption> byOption,
    Map<String, Selection> selections,
    Set<String> selectedOptions,
    List<String> pendingOptions,
    List<Diagnostic> diagnostics,
  ) {
    for (final implied in option.implies) {
      if (selectedOptions.contains(implied)) continue;
      final impliedOption = byOption[implied];
      if (impliedOption == null) {
        diagnostics.add(
          Diagnostic(
            code: 'RULE-06',
            severity: DiagnosticSeverity.error,
            path: 'catalog.options.${option.id}.implies',
            relatedIds: [option.id, implied],
            explanation: '${option.id} 推导了不存在的选项 $implied。',
            suggestions: const ['修复目录关系或升级目录版本。'],
            blocking: true,
          ),
        );
        continue;
      }
      final defaultCandidate = impliedOption.defaultCandidate;
      final key = _selectionKeyFor(impliedOption, blueprint.project.id);
      selections[key] = Selection(
        id: 'selection.${impliedOption.id}.${blueprint.project.id}',
        optionId: impliedOption.id,
        relation: impliedOption.relation,
        scope: impliedOption.scope,
        scopeRef: blueprint.project.id,
        values: defaultCandidate == null ? const [] : [defaultCandidate],
        reason: defaultCandidate == null
            ? '由 ${option.id} 推导；候选值待确认'
            : '由 ${option.id} 推导默认候选',
        source: defaultCandidate == null
            ? 'implied:${option.id}'
            : impliedOption.source,
        ruleRefs: ['${option.id}.implies.$implied'],
      );
      if (defaultCandidate == null) {
        diagnostics.add(
          Diagnostic(
            code: 'RULE-06',
            severity: DiagnosticSeverity.question,
            path: 'selections.${impliedOption.id}.values',
            relatedIds: [option.id, impliedOption.id],
            explanation: '${option.id} 推导出 ${impliedOption.id}，但目录没有声明默认候选。',
            suggestions: const ['由用户选择候选值并记录决策来源。'],
            blocking: true,
          ),
        );
      }
      selectedOptions.add(implied);
      pendingOptions.add(implied);
    }
  }

  String _selectionKey(Selection selection) => _selectionKeyForValues(
        selection.optionId,
        selection.scope,
        selection.scopeRef,
      );

  String _selectionKeyFor(CatalogOption option, String scopeRef) =>
      _selectionKeyForValues(option.id, option.scope, scopeRef);

  String _selectionKeyForValues(
    String optionId,
    ScopeKind scope,
    String scopeRef,
  ) =>
      '$optionId:${scope.name}:$scopeRef';

  bool _requiresSingleValue(SelectionRelation relation) =>
      relation == SelectionRelation.single ||
      relation == SelectionRelation.value;
}

/// Normalized configuration values and diagnostics for a blueprint.
class ConfigurationResolution {
  final List<ConfigValue> values;
  final List<Diagnostic> diagnostics;

  const ConfigurationResolution(
      {this.values = const [], this.diagnostics = const []});
}

/// Validates field types, source chains and sensitive-value boundaries.
class ConfigurationResolver {
  const ConfigurationResolver();

  ConfigurationResolution resolve(BlueprintDocument blueprint) {
    final diagnostics = <Diagnostic>[];
    final valuesByKey = <String, ConfigValue>{};
    for (final value in blueprint.configuration) {
      // 覆盖位置包含作用域对象：同一路径在不同区域/部署上是不同层，
      // 不能按 scope 合并，否则多区域覆盖会被当成重复字段。
      final key = '${value.scope.name}:${value.scopeRef ?? ''}:${value.path}';
      final previous = valuesByKey[key];
      if (previous != null && !value.allowOverride) {
        diagnostics.add(
          Diagnostic(
            code: 'RULE-14',
            severity: DiagnosticSeverity.error,
            path: 'configuration.${value.path}',
            explanation: '同一覆盖位置存在重复配置字段，但当前来源不允许覆盖。',
            suggestions: const ['启用明确覆盖权限，或保留一个来源。'],
            blocking: true,
          ),
        );
        continue;
      }
      if (value.source.trim().isEmpty) {
        diagnostics.add(
          Diagnostic(
            code: 'RULE-14',
            severity: DiagnosticSeverity.error,
            path: 'configuration.${value.path}.source',
            explanation: '配置字段必须声明来源。',
            suggestions: const ['填写 catalog、preset、user 或 derived 来源。'],
            blocking: true,
          ),
        );
      }
      if (value.sourceChain.toSet().length != value.sourceChain.length) {
        diagnostics.add(
          Diagnostic(
            code: 'RULE-14',
            severity: DiagnosticSeverity.error,
            path: 'configuration.${value.path}.sourceChain',
            explanation: '配置来源链存在循环或重复来源。',
            suggestions: const ['移除重复来源并保留确定的覆盖顺序。'],
            blocking: true,
          ),
        );
      }
      if (value.sensitive && value.value != null) {
        diagnostics.add(
          Diagnostic(
            code: 'RULE-14',
            severity: DiagnosticSeverity.error,
            path: 'configuration.${value.path}.value',
            explanation: '敏感配置只能保存凭据引用，不能保存真实值。',
            suggestions: const ['使用 credentialRef 或环境变量名。'],
            blocking: true,
          ),
        );
      }
      _validateType(value, diagnostics);
      final chain = <String>[
        if (previous != null) ...previous.sourceChain,
        if (value.sourceChain.isEmpty) value.source else ...value.sourceChain,
      ];
      valuesByKey[key] = ConfigValue(
        path: value.path,
        type: value.type,
        value: value.value,
        unit: value.unit,
        source: value.source,
        sourceChain: chain,
        scope: value.scope,
        // 解析结果必须保留覆盖对象，否则计划包无法区分“主区覆盖”与“全局默认”。
        scopeRef: value.scopeRef,
        sensitive: value.sensitive,
        changeMode: value.changeMode,
        allowOverride: value.allowOverride,
      );
    }
    final values = valuesByKey.values.toList()
      ..sort(
        (a, b) => '${a.scope.name}:${a.scopeRef ?? ''}:${a.path}'.compareTo(
          '${b.scope.name}:${b.scopeRef ?? ''}:${b.path}',
        ),
      );
    diagnostics
        .sort((a, b) => '${a.path}:${a.code}'.compareTo('${b.path}:${b.code}'));
    return ConfigurationResolution(
      values: List<ConfigValue>.unmodifiable(values),
      diagnostics: List<Diagnostic>.unmodifiable(diagnostics),
    );
  }

  void _validateType(ConfigValue value, List<Diagnostic> diagnostics) {
    final valid = switch (value.type) {
      'string' ||
      'enum' ||
      'duration' ||
      'bytes' =>
        value.value == null || value.value is String,
      'int' => value.value == null || value.value is int,
      'double' => value.value == null || value.value is num,
      'bool' => value.value == null || value.value is bool,
      'list' => value.value == null || value.value is List,
      'map' => value.value == null || value.value is Map,
      _ => true,
    };
    if (!valid) {
      diagnostics.add(
        Diagnostic(
          code: 'RULE-14',
          severity: DiagnosticSeverity.error,
          path: 'configuration.${value.path}.value',
          explanation: '配置值类型 ${value.type} 与实际值不匹配。',
          suggestions: const ['修正字段类型或输入值。'],
          blocking: true,
        ),
      );
    }
  }
}
