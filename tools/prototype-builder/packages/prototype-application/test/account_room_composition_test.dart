import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

/// 账号 + 房间的既有示例，是组合的唯一合法基座。
BlueprintDocument base() => const AccountAccessRequirementUseCase().addTo(
    const RoomLifecycleRequirementUseCase().addTo(BlueprintDocument(
        project: ProjectSpec(id: 'w5-composition', name: 'W5 composition'))));

/// 修改序列化后的蓝图，用于构造被篡改的形状。
BlueprintDocument tampered(
    BlueprintDocument blueprint, void Function(Map<String, dynamic>) edit) {
  final json = blueprint.toJson();
  edit(json);
  return BlueprintDocument.fromJson(json);
}

CompositionPlan composed(BlueprintDocument blueprint) =>
    const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));

void main() {
  _serializationTests();
  _creationTests();
  _readinessTests();
  _shapeRejectionTests();
  _contractRejectionTests();
}

/// 验证两种组合创建及 schema 装配。
void _creationTests() {
  test('adds composition requirement, monitor component and room rules table',
      () {
    final blueprint =
        const AccountRoomCompositionRequirementUseCase().apply(base());
    final plan = AccountRoomCompositionPlan.resolve(blueprint);
    expect(plan.blockers, isEmpty);
    expect(plan.profileId, accountRoomConfigMonitorProfileId);
    expect(plan.hasConfig, isTrue);
    expect(plan.monitor!.sampleIntervalMillis, 1000);
    expect(plan.rules!.id, accountRoomRulesTableId);
    expect(plan.rules!.file, 'roomrules.csv');
    expect(blueprint.requirements.nodes.length, 3);
    expect(blueprint.architecture.roles.length, 3);
    expect(blueprint.architecture.components.single.id,
        accountRoomMonitorComponentId);
    expect(
        blueprint.architecture.configSets.single.id, accountRoomRulesTableId);
    expect(blueprint.requirements.acceptanceCases.length, 17);
    expect(plan.rules!.fields.map((field) => field.name),
        ['mode', 'maxPlayers', 'reconnectWindowMillis']);
    final composition = blueprint.requirements.nodes
        .singleWhere((node) => node.id == accountRoomCompositionRequirementId);
    expect(composition.ownerRef, accountRoomRootRoleId);
    expect(composition.attributes['runtimeProfile'],
        accountRoomConfigMonitorProfileId);
    expect(composition.attributes['componentRefs'],
        [accountRoomMonitorComponentId]);
    expect(composition.attributes['configSetRefs'], [accountRoomRulesTableId]);
    final policy =
        (composition.attributes['contract'] as Map)['failurePolicy'] as Map;
    expect(policy['settlementGate'], 'reject-while-opponent-reconnectable');
    expect(policy['settlementOutcome'], 'finished-only-storage-accepted');
  });

  test('monitor-only variant omits the configuration table', () {
    final blueprint = const AccountRoomCompositionRequirementUseCase()
        .apply(base(), config: false);
    final plan = AccountRoomCompositionPlan.resolve(blueprint);
    expect(plan.blockers, isEmpty);
    expect(plan.profileId, accountRoomMonitorProfileId);
    expect(plan.hasConfig, isFalse);
    expect(plan.config, isNull);
    expect(blueprint.architecture.configSets, isEmpty);
    expect(blueprint.architecture.allObjects.length, 4);
    expect(
        blueprint.requirements.nodes
            .singleWhere(
                (node) => node.id == accountRoomCompositionRequirementId)
            .attributes
            .containsKey('configSetRefs'),
        isFalse);
  });

  test('blueprint monitor schema flows into the component and plan', () {
    final monitor = MonitorSchema.parse(
        '{"sampleIntervalMillis":2500,"heapWarningRatio":0.9,"alertHoldSeconds":45}');
    final blueprint = const AccountRoomCompositionRequirementUseCase()
        .apply(base(), monitor: monitor);
    final plan = AccountRoomCompositionPlan.resolve(blueprint);
    expect(plan.blockers, isEmpty);
    expect(plan.monitor!.sampleIntervalMillis, 2500);
    expect(plan.monitor!.alertHoldSeconds, 45);
    expect(blueprint.architecture.components.single.attributes['schema'],
        monitor.toJson());
  });
}

/// 验证就绪判断、绑定覆盖及确认状态。
void _readinessTests() {
  test('readiness reports the composition profile and selected requirements',
      () {
    final blueprint =
        const AccountRoomCompositionRequirementUseCase().apply(base());
    final plan = composed(blueprint);
    final readiness = const GenerationReadinessUseCase()
        .check(blueprint: blueprint, plan: plan);
    expect(readiness.ready, isTrue,
        reason: readiness.blockers.map((item) => item.message).join('\n'));
    expect(readiness.profileId, accountRoomConfigMonitorProfileId);
    expect(readiness.isAccountRoomComposition, isTrue);
    expect(readiness.requirements.length, 3);
    expect(readiness.summary, contains('启动配置房间上限'));
  });

  test('binding covers the composition contract exactly', () {
    final blueprint =
        const AccountRoomCompositionRequirementUseCase().apply(base());
    final source = ArtifactSource(
        kind: SourceKind.local,
        id: 'repository.working-tree',
        version: '0.1.0',
        digest: 'a' * 64,
        license: 'MIT',
        relativeRoot: 'vendor',
        metadata: const {'manifest': 'reports/repository-source.json'});
    final bound =
        const RepositoryImplementationBinding().bind(blueprint, source);
    expect(bound.bindings.length, 3);
    expect(bound.artifacts.length, 1);
    final compositionBinding = bound.bindings.singleWhere((item) =>
        item.contractRef == 'contract.$accountRoomCompositionRequirementId');
    expect(compositionBinding.templateRef, accountRoomConfigMonitorProfileId);
    expect(compositionBinding.moduleId, 'zero-monitor');
    expect(compositionBinding.generatedFiles, [
      'src/main/java/group/zn/zero/prototype/monitor/GameMonitor.java',
      'src/main/java/group/zn/zero/prototype/config/GameConfig.java'
    ]);
    expect(AccountRoomCompositionPlan.resolve(bound).blockers, isEmpty);
    final plan = composed(bound);
    final readiness =
        const GenerationReadinessUseCase().check(blueprint: bound, plan: plan);
    expect(readiness.ready, isTrue,
        reason: readiness.blockers.map((item) => item.message).join('\n'));
    expect(readiness.profileId, accountRoomConfigMonitorProfileId);
  });

  test('readiness blocks a composition with an unconfirmed requirement', () {
    final blueprint =
        const AccountRoomCompositionRequirementUseCase().apply(base());
    final unconfirmed = tampered(blueprint, (json) {
      final requirements = json['requirements'] as Map<String, dynamic>;
      for (final node in requirements['nodes'] as List) {
        final map = node as Map<String, dynamic>;
        if (map['id'] != accountRoomCompositionRequirementId) continue;
        map['decision'] = 'pending';
      }
    });
    final plan = composed(unconfirmed);
    final readiness = const GenerationReadinessUseCase()
        .check(blueprint: unconfirmed, plan: plan);
    expect(readiness.ready, isFalse);
    expect(readiness.profileId, isNull);
    expect(
        readiness.blockers.any((item) =>
            item.area == GenerationReadinessArea.capability ||
            item.area == GenerationReadinessArea.decision),
        isTrue);
  });
}

/// 拒绝不完整业务基座和额外架构形状。
void _shapeRejectionTests() {
  test('rejects a blueprint without the account requirement', () {
    final roomOnly = const RoomLifecycleRequirementUseCase().addTo(
        const BlueprintDocument(
            project: ProjectSpec(id: 'room-only', name: 'Room only')));
    expect(
        () => const AccountRoomCompositionRequirementUseCase().apply(roomOnly),
        throwsA(isA<ProjectGenerationException>()));
  });

  test('rejects a second application over its own design', () {
    final once = const AccountRoomCompositionRequirementUseCase().apply(base());
    expect(() => const AccountRoomCompositionRequirementUseCase().apply(once),
        throwsA(isA<ProjectGenerationException>()));
  });

  test('rejects an extra role and an extra configuration table', () {
    final blueprint =
        const AccountRoomCompositionRequirementUseCase().apply(base());
    final extraRole = tampered(blueprint, (json) {
      final architecture = json['architecture'] as Map<String, dynamic>;
      architecture['roles'] = [
        ...(architecture['roles'] as List),
        const BlueprintObject(
                id: 'role.extra',
                kind: 'role',
                name: 'extra role',
                scope: ScopeKind.role)
            .toJson()
      ];
    });
    expect(AccountRoomCompositionPlan.resolve(extraRole).blockers, isNotEmpty);
    final extraTable = tampered(blueprint, (json) {
      final architecture = json['architecture'] as Map<String, dynamic>;
      architecture['configSets'] = [
        ...(architecture['configSets'] as List),
        const ConfigCsvTable('extra', 'extra.csv', 'mode',
            [ConfigCsvField('mode', ConfigCsvType.string)]).toObject().toJson()
      ];
    });
    expect(AccountRoomCompositionPlan.resolve(extraTable).blockers, isNotEmpty);
  });

  test('rejects a monitor schema outside the reviewed range', () {
    final blueprint =
        const AccountRoomCompositionRequirementUseCase().apply(base());
    final broken = tampered(blueprint, (json) {
      final architecture = json['architecture'] as Map<String, dynamic>;
      final component =
          (architecture['components'] as List).single as Map<String, dynamic>;
      final attributes =
          Map<String, dynamic>.from(component['attributes'] as Map);
      attributes['schema'] = {
        'sampleIntervalMillis': 500,
        'heapWarningRatio': 0.8,
        'alertHoldSeconds': 30
      };
      component['attributes'] = attributes;
    });
    expect(AccountRoomCompositionPlan.resolve(broken).blockers, isNotEmpty);
  });
}

/// 拒绝固定契约、验收和预算的改写。
void _contractRejectionTests() {
  test('rejects a rewritten contract, extra acceptance and unbounded config',
      () {
    final blueprint =
        const AccountRoomCompositionRequirementUseCase().apply(base());
    final contract = tampered(blueprint, (json) {
      final requirements = json['requirements'] as Map<String, dynamic>;
      for (final node in requirements['nodes'] as List) {
        final map = node as Map<String, dynamic>;
        if (map['id'] != accountRoomCompositionRequirementId) continue;
        final attributes = Map<String, dynamic>.from(map['attributes'] as Map);
        final policy = Map<String, dynamic>.from(
            (attributes['contract'] as Map)['failurePolicy'] as Map);
        policy['monitorFailure'] = 'ignore';
        attributes['contract'] = {
          ...(attributes['contract'] as Map),
          'failurePolicy': policy
        };
        map['attributes'] = attributes;
      }
    });
    expect(AccountRoomCompositionPlan.resolve(contract).blockers, isNotEmpty);
    final extraCase = tampered(blueprint, (json) {
      final requirements = json['requirements'] as Map<String, dynamic>;
      requirements['acceptanceCases'] = [
        ...(requirements['acceptanceCases'] as List),
        const AcceptanceCase(
            id: 'account-room.runtime.extra',
            requirementRef: accountRoomCompositionRequirementId,
            title: 'extra acceptance',
            kind: 'extra',
            steps: ['x'],
            assertions: ['y']).toJson()
      ];
    });
    expect(AccountRoomCompositionPlan.resolve(extraCase).blockers, isNotEmpty);
    final configuration = tampered(blueprint, (json) {
      json['configuration'] = [
        const ConfigValue(
                path: 'room.maxPlayers',
                type: 'int',
                value: 4,
                source: 'user',
                scope: ScopeKind.project,
                changeMode: 'startup')
            .toJson()
      ];
    });
    expect(
        AccountRoomCompositionPlan.resolve(configuration).blockers, isNotEmpty);
  });
}

/// 序列化允许按 ID 排序验收集合，但不能增删案例或改变单个案例的执行顺序。
void _serializationTests() {
  for (final config in [false, true]) {
    test('composition remains ready after codec round trip config=$config', () {
      final blueprint = const AccountRoomCompositionRequirementUseCase()
          .apply(base(), config: config);
      final imported = const BlueprintCodec()
          .decode(const BlueprintCodec().encode(blueprint));
      final readiness = const GenerationReadinessUseCase()
          .check(blueprint: imported, plan: composed(imported));
      expect(readiness.ready, isTrue,
          reason: readiness.blockers.map((item) => item.message).join('\n'));
    });
  }
  for (final change in ['duplicate', 'steps', 'assertions']) {
    test('reordered acceptance still rejects changed $change', () {
      final blueprint =
          const AccountRoomCompositionRequirementUseCase().apply(base());
      final broken = tampered(blueprint, (json) {
        final requirements = json['requirements'] as Map;
        final cases =
            (requirements['acceptanceCases'] as List).reversed.toList();
        final own = cases
            .where((item) =>
                item['requirementRef'] == accountRoomCompositionRequirementId)
            .toList();
        if (change == 'duplicate') {
          cases[cases.indexOf(own[1])] = own.first;
        } else {
          own.first[change] = ['changed acceptance'];
        }
        requirements['acceptanceCases'] = cases;
      });
      expect(AccountRoomCompositionPlan.resolve(broken).blockers, isNotEmpty);
    });
  }
}
