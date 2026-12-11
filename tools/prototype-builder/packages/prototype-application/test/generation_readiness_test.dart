import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

BlueprintDocument _copy(
  BlueprintDocument blueprint, {
  RequirementGraph? requirements,
  ArchitectureBlueprint? architecture,
}) =>
    BlueprintDocument(
      schema: blueprint.schema,
      schemaVersion: blueprint.schemaVersion,
      catalogVersion: blueprint.catalogVersion,
      project: blueprint.project,
      requirements: requirements ?? blueprint.requirements,
      architecture: architecture ?? blueprint.architecture,
      selections: blueprint.selections,
      configuration: blueprint.configuration,
      contracts: blueprint.contracts,
      bindings: blueprint.bindings,
      artifacts: blueprint.artifacts,
      repositories: blueprint.repositories,
      decisions: blueprint.decisions,
      openQuestions: blueprint.openQuestions,
      extensions: blueprint.extensions,
    );

RequirementGraph _graph(
  BlueprintDocument blueprint,
  List<RequirementNode> nodes, {
  List<AcceptanceCase>? acceptanceCases,
}) =>
    RequirementGraph(
      rawDescription: blueprint.requirements.rawDescription,
      nodes: nodes,
      edges: blueprint.requirements.edges,
      acceptanceCases:
          acceptanceCases ?? blueprint.requirements.acceptanceCases,
      openQuestionRefs: blueprint.requirements.openQuestionRefs,
    );

GenerationReadiness _check(BlueprintDocument blueprint) {
  final plan = const PrototypeComposer().compose(
    CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
  );
  return const GenerationReadinessUseCase().check(
    blueprint: blueprint,
    plan: plan,
  );
}

void main() {
  test('组合和准入复用当次蓝图的装配，保留拒绝详情与顺序', () {
    final catalog = builtInCatalog();
    final base = BlueprintDocument(
      project: const ProjectSpec(id: 'service', name: 'Service'),
      extensions: {RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson()},
    );
    final valid = const ServiceDesignEditing().add(base, ServiceRuntimeLocation.local);
    const composer = PrototypeComposer();
    const check = GenerationReadinessUseCase();
    final ready = composer.evaluate(CompositionInput(blueprint: valid, catalog: catalog));
    expect(check.checkEvaluation(ready).profileId, serviceAssemblyProfileId);

    final empty = composer.evaluate(CompositionInput(blueprint: base, catalog: catalog));
    final before = check.check(blueprint: base, plan: empty.plan);
    final after = check.checkEvaluation(empty);
    expect(after.ready, isFalse);
    expect(after.blockers, isNotEmpty);
    expect(after.profileId, before.profileId);
    List<Object> details(GenerationReadiness result) => [
      for (final issue in result.blockers)
        [issue.area, issue.message, issue.requirementId, issue.diagnostic?.toJson()],
    ];
    expect(details(after), details(before));
    expect(check.checkEvaluation(ready).ready, isTrue);
  });

  test('an empty blueprint cannot generate a runtime project', () {
    final readiness = _check(
      const BlueprintDocument(project: ProjectSpec(id: 'empty', name: 'Empty')),
    );
    expect(readiness.ready, isFalse);
    expect(readiness.profileId, isNull);
    expect(readiness.blockers.single.area,
        GenerationReadinessArea.requirementCoverage);
    expect(readiness.summary, contains('快速开局或空白画板'));
    expect(readiness.summary, contains('服务职责或本地模块'));
    expect(readiness.summary, isNot(contains('双玩家房间')));
  });

  test('the room example is ready for the room profile', () {
    final blueprint = const RoomLifecycleRequirementUseCase().addTo(
      const BlueprintDocument(project: ProjectSpec(id: 'room', name: 'Room')),
    );
    final readiness = _check(blueprint);
    expect(readiness.blockers, isEmpty);
    expect(readiness.ready, isTrue);
    expect(readiness.profileId, roomLifecycleProfileId);
    expect(readiness.requirements, hasLength(1));
  });

  test('identity plus room selects the identity profile', () {
    final withRoom = const RoomLifecycleRequirementUseCase().addTo(
      const BlueprintDocument(project: ProjectSpec(id: 'both', name: 'Both')),
    );
    final blueprint = const IdentityAccessRequirementUseCase().addTo(withRoom);
    final readiness = _check(blueprint);
    expect(readiness.ready, isTrue);
    expect(readiness.profileId, identityRoomProfileId);
    expect(readiness.requirements, hasLength(2));
  });

  test('an ordinary requirement blocks instead of being silently ignored', () {
    final withRoom = const RoomLifecycleRequirementUseCase().addTo(
      const BlueprintDocument(project: ProjectSpec(id: 'mixed', name: 'Mixed')),
    );
    final blueprint = _copy(
      withRoom,
      requirements: _graph(withRoom, [
        ...withRoom.requirements.nodes,
        const RequirementNode(id: 'ordinary', description: 'uncovered need'),
      ]),
    );
    final readiness = _check(blueprint);
    expect(readiness.ready, isFalse);
    final issue = readiness.blockers.firstWhere(
      (item) => item.area == GenerationReadinessArea.requirementCoverage,
    );
    expect(issue.message, contains('ordinary'));
  });

  test('unconfirmed capability and missing owner are reported separately', () {
    final withRoom = const RoomLifecycleRequirementUseCase().addTo(
      const BlueprintDocument(project: ProjectSpec(id: 'draft', name: 'Draft')),
    );
    final node = withRoom.requirements.nodes.single;
    final blueprint = _copy(
      withRoom,
      requirements: _graph(withRoom, [
        RequirementNode(
          id: node.id,
          description: node.description,
          decision: DecisionState.pending,
          acceptanceRefs: node.acceptanceRefs,
          attributes: node.attributes,
        ),
      ]),
    );
    final readiness = _check(blueprint);
    expect(readiness.ready, isFalse);
    expect(
      readiness.blockers.map((issue) => issue.area),
      containsAll([
        GenerationReadinessArea.decision,
        GenerationReadinessArea.owner,
      ]),
    );
  });

  test('missing acceptance coverage names the missing scenario types', () {
    final withRoom = const RoomLifecycleRequirementUseCase().addTo(
      const BlueprintDocument(
          project: ProjectSpec(id: 'accept', name: 'Accept')),
    );
    final node = withRoom.requirements.nodes.single;
    final remaining = withRoom.requirements.acceptanceCases
        .where((item) => item.kind != 'invalid')
        .toList(growable: false);
    final blueprint = _copy(
      withRoom,
      requirements: _graph(
        withRoom,
        [node],
        acceptanceCases: remaining,
      ),
    );
    final readiness = _check(blueprint);
    expect(readiness.ready, isFalse);
    final issue = readiness.blockers.firstWhere(
      (item) => item.area == GenerationReadinessArea.acceptance,
    );
    expect(issue.message, contains('非法输入'));
  });
}
