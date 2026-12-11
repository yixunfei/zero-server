import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

BlueprintDocument boundLocal() {
  const editing = ServiceDesignEditing();
  var blueprint = BlueprintDocument(
    project: const ProjectSpec(id: 'review', name: '来源重审'),
    extensions: {
      RuntimeBoundary.extensionKey: RuntimeBoundary.offline().toJson()
    },
  );
  blueprint = editing.save(
      blueprint,
      ServiceDesign(
          role: const BlueprintObject(
              id: 'role.local',
              kind: 'role',
              name: '本地',
              scope: ScopeKind.role),
          location: ServiceRuntimeLocation.local,
          features: []));
  return const RepositoryImplementationBinding().bind(
      blueprint,
      ArtifactSource(
          kind: SourceKind.local,
          id: 'repository.working-tree',
          version: '0.1.2-SNAPSHOT',
          digest: 'a' * 64,
          license: 'MIT',
          relativeRoot: 'vendor',
          metadata: const {'manifest': 'reports/repository-source.json'}));
}

void main() {
  const review = ServiceSourceReviewPreparation();
  test('通信、状态、观测与 Repository 来源可重审，修改过的同类绑定仍拒绝', () {
    for (final binding in [
      for (final transport in ServiceCallTransport.values)
        if (transport == ServiceCallTransport.kafka || transport.direct)
          ServiceAssemblyPlan.callBindingFor('link.lookup',
              transport: transport),
      ServiceAssemblyPlan.bindingFor('role.local',
          remote: false, localCalls: true),
      ServiceAssemblyPlan.stateBindingFor('data.custom'),
      ServiceAssemblyPlan.otlpBindingFor('role.reader'),
      ServiceAssemblyPlan.postgresqlRepositoryBindingFor('db-a'),
      ServiceAssemblyPlan.mongoRepositoryBindingFor('db-a'),
      ServiceAssemblyPlan.localActorBindingFor('actor-a'),
      ServiceAssemblyPlan.localPeriodicTaskBindingFor('periodic-a'),
      ServiceAssemblyPlan.startupConfigBindingFor('cfg.runtime.a'),
      ServiceAssemblyPlan.csvConfigBindingFor('csv.a'),
      ServiceAssemblyPlan.localLogBindingFor('logs.a'),
      ServiceAssemblyPlan.localMetricsBindingFor('metrics.a'),
    ]) {
      final json = boundLocal().toJson();
      json['bindings'] = [binding.toJson()];
      final input = BlueprintDocument.fromJson(json);
      expect(review.unbound(input).bindings, isEmpty);
      expect(input.bindings.single.toJson(), binding.toJson());
      json['bindings'] = [
        {...binding.toJson(), 'moduleId': 'other'}
      ];
      expect(() => review.unbound(BlueprintDocument.fromJson(json)),
          throwsA(isA<ProjectGenerationException>()));
    }
    final notIssued = boundLocal().toJson();
    notIssued['bindings'] = [
      ServiceAssemblyPlan.callBindingFor('link.lookup',
              transport: ServiceCallTransport.inProcess)
          .toJson(),
    ];
    expect(() => review.unbound(BlueprintDocument.fromJson(notIssued)),
        throwsA(isA<ProjectGenerationException>()));
  });
  test('显式重审仅在副本移出可识别绑定，保留设计且正常生成仍拒绝旧绑定', () {
    final original = boundLocal();
    expect(
        () => ServiceAssemblyPlan.bindingFor('role.local', remote: false)
            .generatedFiles
            .add('unexpected-file'),
        throwsUnsupportedError);
    final changed = const ServiceDesignEditing().save(
        original,
        ServiceDesign(
            role: original.architecture.roles.single,
            location: ServiceRuntimeLocation.local,
            features: [OnlineCapability.statePush]));
    expect(ServiceAssemblyPlan.resolve(changed).valid, isFalse);
    final before = jsonEncode(changed.toJson());
    final unbound = review.unbound(changed);
    expect(unbound.bindings, isEmpty);
    expect(unbound.artifacts, isEmpty);
    expect(unbound.architecture.toJson(), changed.architecture.toJson());
    expect(unbound.requirements.toJson(), changed.requirements.toJson());
    expect(ServiceAssemblyPlan.resolve(unbound).valid, isTrue);
    expect(jsonEncode(changed.toJson()), before);
    expect(changed.bindings.single.toJson(), original.bindings.single.toJson());
  });

  test('外部来源与未知或重复绑定不被静默覆盖', () {
    for (final mutation in ['source', 'module', 'duplicate', 'contract']) {
      final json =
          jsonDecode(jsonEncode(boundLocal().toJson())) as Map<String, dynamic>;
      final bindings = json['bindings'] as List;
      switch (mutation) {
        case 'source':
          (json['artifacts'] as List).single['credentialRef'] =
              'keep-reference';
        case 'module':
          bindings.single['moduleId'] = 'custom-module';
        case 'duplicate':
          bindings.add(Map<String, dynamic>.from(bindings.single));
        case 'contract':
          bindings.single['contractRef'] = 'contract.service.';
      }
      final input = BlueprintDocument.fromJson(json);
      expect(() => review.unbound(input),
          throwsA(isA<ProjectGenerationException>()));
      expect(input.toJson(), json);
    }
  });

  test('本地模块不伪造部署，远端与未知声明仍报告放置缺口', () {
    final original = boundLocal();
    for (final location in ['local', 'server', 'unknown']) {
      final json =
          jsonDecode(jsonEncode(original.toJson())) as Map<String, dynamic>;
      json['architecture']['roles'][0]['attributes']['runtimeLocation'] =
          location;
      final diagnostics =
          const BlueprintValidator().validate(BlueprintDocument.fromJson(json));
      expect(diagnostics.any((d) => d.code == 'PLACEMENT-06'),
          location != 'local');
    }
  });
}
