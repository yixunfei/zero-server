import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

class NoWriter implements ProjectWriterPort {
  int calls = 0;
  @override
  Future<ProjectWriteReport> write(
      String output, GeneratedProject project) async {
    calls++;
    throw StateError('source review cannot write');
  }
}

BlueprintDocument changedLocal() {
  var b = BlueprintDocument(
      project: const ProjectSpec(id: 'review', name: 'Review'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson()
      });
  const editing = ServiceDesignEditing();
  const role = BlueprintObject(
      id: 'role.local', kind: 'role', name: 'Local', scope: ScopeKind.role);
  b = editing.save(
      b,
      ServiceDesign(
          role: role, location: ServiceRuntimeLocation.local, features: []));
  b = const RepositoryImplementationBinding().bind(
      b,
      ArtifactSource(
          kind: SourceKind.local,
          id: 'repository.working-tree',
          version: '0.1.2-SNAPSHOT',
          digest: 'a' * 64,
          license: 'MIT',
          relativeRoot: 'vendor',
          metadata: const {'manifest': 'reports/repository-source.json'}));
  return editing.save(
      b,
      ServiceDesign(
          role: role,
          location: ServiceRuntimeLocation.local,
          features: [OnlineCapability.statePush]));
}

void main() {
  test('重审识别原样生成的目录和资源绑定，拒绝修改与重复绑定', () {
    final original = changedLocal();
    const prepare = ServiceSourceReviewPreparation();
    final directories = [
      ServiceAssemblyPlan.leaseDirectoryBindingFor('component.directory'),
      ServiceAssemblyPlan.nacosDirectBindingFor('link.read'),
      ServiceAssemblyPlan.clickHouseViewBindingFor('module.view'),
    ];
    for (final directory in directories) {
      final json = original.toJson();
      final generated = directory.toJson();
      json['bindings'] = [generated];
      final imported = BlueprintDocument.fromJson(json);
      final prepared = prepare.unbound(imported);
      expect(prepared.bindings, isEmpty);
      expect(prepared.artifacts, isEmpty);
      expect(prepared.architecture.toJson(), imported.architecture.toJson());
      expect(imported.bindings.single.toJson(), generated);

      json['bindings'] = [
        {...generated, 'generatedFiles': ['src/main/java/UserCode.java']}
      ];
      expect(() => prepare.unbound(BlueprintDocument.fromJson(json)),
          throwsA(isA<ProjectGenerationException>()));
      json['bindings'] = [generated, generated];
      expect(() => prepare.unbound(BlueprintDocument.fromJson(json)),
          throwsA(isA<ProjectGenerationException>()));
    }
  });

  test('已生成房间可重审来源，切换职责时显示移除且保留画板位置', () async {
    final originalService = changedLocal();
    final room = const RepositoryImplementationBinding().bind(
        const RoomLifecycleRequirementUseCase().addTo(BlueprintDocument(
            project: const ProjectSpec(id: 'room-review', name: 'Room'))),
        originalService.artifacts.single);
    final writer = NoWriter();
    final generator = RepositoryGenerationService(writer: writer);
    final repository = Directory('../../../..').absolute.path;
    final catalog = builtInCatalog();
    await expectLater(
        generator.generate(
            repositoryRoot: repository,
            outputDirectory: Directory.systemTemp.path,
            blueprint: room,
            catalog: catalog),
        throwsA(isA<ProjectGenerationException>().having(
            (failure) => failure.failureKind,
            'kind',
            ProjectGenerationFailureKind.repositorySourceChanged)));
    final roomReview = await generator.reviewServiceSource(
        repositoryRoot: repository, blueprint: room, catalog: catalog);
    expect(roomReview.modules, contains('zero-room'));
    expect(roomReview.addedContracts, isEmpty);
    expect(roomReview.removedContracts, isEmpty);
    expect(roomReview.nextDigest, isNot(roomReview.previousDigest));
    expect(roomReview.apply(room).bindings.single.toJson(),
        room.bindings.single.toJson());

    final json = originalService.toJson();
    json['bindings'] = room.bindings.map((item) => item.toJson()).toList();
    json['editorView'] = {
      'architectureCanvas': {
        'version': 1,
        'positions': {
          'role.local': [98, 20]
        },
      },
    };
    final switched = BlueprintDocument.fromJson(json);
    final review = await generator.reviewServiceSource(
        repositoryRoot: repository, blueprint: switched, catalog: catalog);
    expect(review.removedContracts, [room.bindings.single.contractRef]);
    expect(review.addedContracts, ['contract.service.role.local.statePush']);
    final applied = review.apply(switched);
    expect(applied.editorView, switched.editorView);
    expect(applied.architecture.toJson(), switched.architecture.toJson());
    expect(switched.bindings.single.toJson(), room.bindings.single.toJson());
    expect(writer.calls, 0);

    json['bindings'] = [
      {
        ...room.bindings.single.toJson(),
        'generatedFiles': ['user/Rule.java']
      }
    ];
    await expectLater(
        generator.reviewServiceSource(
            repositoryRoot: repository,
            blueprint: BlueprintDocument.fromJson(json),
            catalog: catalog),
        throwsA(isA<ProjectGenerationException>()));
    expect(writer.calls, 0);
  });

  test('同契约模块变化显示原新绑定且嵌套差异不可修改', () {
    final original = changedLocal();
    final json = original.toJson();
    json['bindings'] = [
      ServiceAssemblyPlan.bindingFor('role.local', remote: true).toJson()
    ];
    final review = RepositorySourceReview(
        original: original,
        candidate: BlueprintDocument.fromJson(json),
        modules: ['zero-runtime-bootstrap']);
    expect(review.addedContracts, isEmpty);
    expect(review.removedContracts, isEmpty);
    expect(review.changedBindings, hasLength(1));
    final change = review.changedBindings.single;
    expect(change['contractRef'], 'contract.service.role.local.customBusiness');
    expect(change['before'], contains('"moduleId":"zero-core"'));
    expect(change['after'], contains('"moduleId":"zero-runtime-bootstrap"'));
    expect(() => change['before'] = 'changed', throwsUnsupportedError);
    expect(() => review.changedBindings.clear(), throwsUnsupportedError);
    expect(review.toJson()['changedBindings'], review.changedBindings);
  });

  test('实际读取来源、展示增删、候选应用与过期拒绝均不调用writer', () async {
    final writer = NoWriter();
    final generator = RepositoryGenerationService(writer: writer);
    final original = changedLocal();
    final before = const BlueprintCodec().encode(original);
    final review = await generator.reviewServiceSource(
        repositoryRoot: Directory('../../../..').absolute.path,
        blueprint: original,
        catalog: builtInCatalog());
    expect(writer.calls, 0);
    expect(const BlueprintCodec().encode(original), before);
    expect(review.addedContracts, ['contract.service.role.local.statePush']);
    expect(review.removedContracts,
        ['contract.service.role.local.customBusiness']);
    expect(review.modules, contains('zero-state-sync'));
    expect(review.nextDigest, isNot(review.previousDigest));
    final applied = review.apply(original);
    expect(ServiceAssemblyPlan.resolve(applied).valid, isTrue);
    expect(applied.architecture.toJson(), original.architecture.toJson());
    final changed = const ServiceDesignEditing().save(
        original,
        ServiceDesign(
            role: original.architecture.roles.single.copyWith(name: 'Changed'),
            location: ServiceRuntimeLocation.local,
            features: [OnlineCapability.statePush]));
    expect(() => review.apply(changed),
        throwsA(isA<ProjectGenerationException>()));
    expect(() => review.modules.add('extra'), throwsUnsupportedError);
    expect(writer.calls, 0);
  });

  test('重审失败保留设计，普通生成不自动重审旧绑定', () async {
    final writer = NoWriter();
    final generator = RepositoryGenerationService(writer: writer);
    final original = changedLocal();
    final before = const BlueprintCodec().encode(original);
    await expectLater(
        generator.reviewServiceSource(
            repositoryRoot: 'missing-source',
            blueprint: original,
            catalog: builtInCatalog()),
        throwsA(isA<ProjectGenerationException>()));
    await expectLater(
        generator.generate(
            repositoryRoot: Directory('../../../..').absolute.path,
            outputDirectory: Directory.systemTemp.path,
            blueprint: original,
            catalog: builtInCatalog()),
        throwsA(isA<ProjectGenerationException>()));
    expect(const BlueprintCodec().encode(original), before);
    expect(writer.calls, 0);
  });
}
