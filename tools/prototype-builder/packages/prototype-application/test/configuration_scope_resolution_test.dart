import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

/// 配置作用域解析与回退合并测试。
///
/// 这里只断言工具层生成的设计规则：覆盖顺序、上下文回落、冲突阻断与缺口提示。
/// 运行时的分层加载（按区域/部署读取、热更新生效顺序、缓存回退）仍是 gap。
void main() {
  const starter = ArchitectureStarterUseCase();
  final catalog = builtInCatalog();

  CompositionPlan compose(BlueprintDocument blueprint) =>
      const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: catalog),
      );

  ConfigValue config(
    String path,
    ScopeKind scope,
    Object? data, {
    String? scopeRef,
    String? unit,
    String type = 'int',
    bool allowOverride = true,
  }) =>
      ConfigValue(
        path: path,
        type: type,
        value: data,
        unit: unit,
        source: 'test:${scope.name}',
        scope: scope,
        scopeRef: scopeRef,
        allowOverride: allowOverride,
      );

  BlueprintDocument blueprint(
    List<ConfigValue> configuration, {
    bool twoDataDomains = true,
  }) =>
      BlueprintDocument(
        project: const ProjectSpec(id: 'config-scope', name: 'Config scope'),
        architecture: ArchitectureBlueprint(
          regions: const [
            BlueprintObject(
              id: 'realm.primary',
              kind: 'realm',
              name: '主区服',
              scope: ScopeKind.realm,
            ),
          ],
          deployments: const [
            BlueprintObject(
              id: 'deployment.game',
              kind: 'deployment',
              name: 'Game',
              scope: ScopeKind.deployment,
            ),
          ],
          dataDomains: [
            const BlueprintObject(
              id: 'data.session',
              kind: 'dataDomain',
              name: 'Session',
              scope: ScopeKind.dataDomain,
            ),
            if (twoDataDomains)
              const BlueprintObject(
                id: 'data.room',
                kind: 'dataDomain',
                name: 'Room',
                scope: ScopeKind.dataDomain,
              ),
          ],
        ),
        configuration: configuration,
      );

  /// 结构校验与作用域解析走同一条出口，测试直接组合两者的诊断。
  List<Diagnostic> diagnosticsOf(BlueprintDocument document) => [
        ...const BlueprintValidator().validate(document),
        ...const ConfigurationScopeResolver().resolve(document).diagnostics,
      ];

  List<Diagnostic> withCode(List<Diagnostic> all, String code) =>
      all.where((item) => item.code == code).toList();

  ConfigurationScopeChain chainOf(
    ConfigurationScopeResolver resolver,
    BlueprintDocument document,
    String path,
  ) =>
      resolver
          .resolve(document)
          .chains
          .singleWhere((chain) => chain.path == path);

  test('generated blueprint exposes one ordered scope chain per path', () {
    final document = starter.apply(
      blueprint: const BlueprintDocument(
        project: ProjectSpec(id: 'config-chain', name: 'Config chain'),
      ),
      catalog: catalog,
      request: const QuickStartRequest(
        archetype: GameArchetype.turnBasedRoom,
        scale: ArchitectureScale.singleRegion,
        includeIdentity: true,
        includePersistence: true,
      ),
    );

    final plan = compose(document);
    expect(plan.configurationScopes, isNotEmpty);
    expect(
      plan.configurationScopes.map((chain) => chain.path).toSet().length,
      plan.configurationScopes.length,
      reason: '每条路径只能有一条解析链',
    );
    final ttl = plan.configurationScopes
        .singleWhere((chain) => chain.path == 'auth.sessions[].ttl');
    expect(ttl.layers.single.scopeRef, 'data.session');
    expect(ttl.layers.single.rung, ConfigurationScopeRung.objectOverride);
    expect(
      plan.diagnostics.where((item) => item.code == 'CONFIG-05'),
      isEmpty,
      reason: '生成蓝图不应出现无法排序的覆盖',
    );

    // 计划包会随工程导出：解析链只记录来源，绝不能复制配置值。
    final scopes = (plan.toJson()['configurationScopes'] as List)
        .cast<Map<String, dynamic>>();
    for (final chain in scopes) {
      for (final layer in (chain['layers'] as List).cast<Map>()) {
        expect(layer.containsKey('value'), isFalse);
      }
    }
  });

  test('overrides order from the most specific scope to the global default',
      () {
    final resolver = const ConfigurationScopeResolver();
    final document = blueprint([
      config('room.tick', ScopeKind.project, 50, type: 'duration'),
      config('room.tick', ScopeKind.dataDomain, 20, type: 'duration'),
      config(
        'room.tick',
        ScopeKind.realm,
        30,
        scopeRef: 'realm.primary',
        type: 'duration',
      ),
      config(
        'room.tick',
        ScopeKind.deployment,
        40,
        scopeRef: 'deployment.game',
        type: 'duration',
      ),
    ]);

    final chain = chainOf(resolver, document, 'room.tick');
    expect(
      chain.layers.map((layer) => layer.rung).toList(),
      [
        ConfigurationScopeRung.deploymentOverride,
        ConfigurationScopeRung.realmOverride,
        ConfigurationScopeRung.objectDefault,
        ConfigurationScopeRung.globalDefault,
      ],
    );
    expect(chain.winningLayerId, 'deployment:deployment.game:test:deployment');
    expect(chain.ambiguous, isFalse);
  });

  test('a context without the covering objects falls back to wider scopes', () {
    final resolver = const ConfigurationScopeResolver();
    final document = blueprint([
      config('admin.audit.required', ScopeKind.project, false, type: 'bool'),
      config(
        'admin.audit.required',
        ScopeKind.realm,
        true,
        scopeRef: 'realm.primary',
        type: 'bool',
      ),
    ]);

    final chain = chainOf(resolver, document, 'admin.audit.required');
    expect(chain.winningIndexFor({'realm.primary'}), 0);
    expect(chain.winningIndexFor(const <String>{}), 1);
    expect(
      chain.layers[chain.winningIndexFor(const <String>{})!].rung,
      ConfigurationScopeRung.globalDefault,
    );
  });

  test('two different values at one override position are blocked', () {
    final reported = withCode(
      diagnosticsOf(
        blueprint([
          config(
            'data.session.ttl',
            ScopeKind.dataDomain,
            '15m',
            scopeRef: 'data.session',
            type: 'duration',
          ),
          config(
            'data.session.ttl',
            ScopeKind.dataDomain,
            '30m',
            scopeRef: 'data.session',
            type: 'duration',
          ),
        ]),
      ),
      'CONFIG-02',
    );

    expect(reported.single.blocking, isTrue);
    expect(reported.single.relatedIds, contains('data.session'));
    expect(reported.single.explanation, contains('两个不同值'));
  });

  test('a scope reference must match the scope kind it overrides', () {
    final reported = withCode(
      diagnosticsOf(
        blueprint([
          config(
            'realm.tick',
            ScopeKind.realm,
            30,
            scopeRef: 'data.session',
            type: 'duration',
          ),
        ]),
      ),
      'CONFIG-03',
    );

    expect(reported.single.blocking, isTrue);
    expect(reported.single.explanation, contains('data.session'));
    expect(reported.single.explanation, contains('dataDomain'));
  });

  test('object-level values without a reference are reported as a gap', () {
    final many = withCode(
      diagnosticsOf(
        blueprint([
          config('backup.schedule', ScopeKind.dataDomain, 'hourly',
              type: 'string'),
        ]),
      ),
      'CONFIG-04',
    );
    expect(many.single.blocking, isFalse);
    expect(many.single.severity, DiagnosticSeverity.gap);
    expect(many.single.explanation, contains('2 个对象'));

    final single = withCode(
      diagnosticsOf(
        blueprint(
          [
            config('backup.schedule', ScopeKind.dataDomain, 'hourly',
                type: 'string'),
          ],
          twoDataDomains: false,
        ),
      ),
      'CONFIG-04',
    );
    expect(single, isEmpty, reason: '只有一份对象时不需要再指明覆盖对象');
  });

  test('values that cannot be ordered at one scope rank block the plan', () {
    final document = blueprint([
      config(
        'auth.sessions[].ttl',
        ScopeKind.dataDomain,
        '15m',
        scopeRef: 'data.session',
        type: 'duration',
      ),
      config(
        'auth.sessions[].ttl',
        ScopeKind.dataDomain,
        '30m',
        scopeRef: 'data.room',
        type: 'duration',
      ),
    ]);

    final chain = chainOf(
      const ConfigurationScopeResolver(),
      document,
      'auth.sessions[].ttl',
    );
    expect(chain.ambiguous, isTrue);
    expect(chain.conflictRefs.length, 2);

    final reported = withCode(diagnosticsOf(document), 'CONFIG-05');
    expect(reported.single.blocking, isTrue);
    expect(reported.single.explanation, contains('object'));
  });

  test('resolved configuration keeps the override target and unit', () {
    final resolved = const ConfigurationResolver().resolve(
      blueprint([
        config(
          'auth.sessions[].ttl',
          ScopeKind.dataDomain,
          '15m',
          scopeRef: 'data.session',
          type: 'duration',
          unit: 'min',
        ),
      ]),
    );

    final value = resolved.values.single;
    expect(value.scopeRef, 'data.session');
    expect(value.unit, 'min');
  });
}
