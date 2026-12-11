import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

import 'support/service_process_blueprint.dart';

export 'support/service_process_blueprint.dart' show twoProcesses;

void main() {
  test('移动不删除旧进程，显式移除空进程后归属唯一且不改变边界', () {
    const editing = ServiceDesignEditing();
    final original = twoProcesses();
    final moved = editing.placeInProcess(original,
        roleId: 'role.alpha', processId: 'process.beta');
    expect(moved.architecture.deployments, hasLength(2));
    expect(ServiceAssemblyPlan.resolve(moved).valid, isFalse);
    final cleaned =
        editing.removeEmptyProcess(moved, processId: 'process.alpha');
    final assembly = ServiceAssemblyPlan.resolve(cleaned);
    expect(assembly.diagnostics, isEmpty);
    expect(assembly.processFor('role.alpha'), 'process.beta');
    expect(assembly.processFor('role.beta'), 'process.beta');
    expect(cleaned.extensions, original.extensions);
    expect(() => editing.removeEmptyProcess(cleaned, processId: 'process.beta'),
        throwsA(isA<ProjectGenerationException>()));
  });

  test('空进程的详细放置和外部配置引用不能在清理时丢弃', () {
    const editing = ServiceDesignEditing();
    final moved = editing.placeInProcess(twoProcesses(),
        roleId: 'role.alpha', processId: 'process.beta');
    for (final detailed in [true, false]) {
      final json =
          jsonDecode(jsonEncode(moved.toJson())) as Map<String, dynamic>;
      if (detailed) {
        final deployments =
            (json['architecture'] as Map)['deployments'] as List;
        ((deployments.first as Map)['attributes'] as Map)['placement'] = 'keep';
      } else {
        (json['extensions'] as Map)['customTarget'] = 'process.alpha';
      }
      final original = BlueprintDocument.fromJson(json);
      expect(
          () =>
              editing.removeEmptyProcess(original, processId: 'process.alpha'),
          throwsA(isA<ProjectGenerationException>()));
      expect(original.toJson(), json);
    }
  });

  test('移动运行进程不改写已有部署和实例组规划', () {
    const editing = ServiceDesignEditing();
    final json = twoProcesses().toJson();
    final architecture = json['architecture'] as Map;
    final detailed = BlueprintObject(
      id: 'deploy.planned',
      kind: 'deployment',
      name: '规划机群',
      scope: ScopeKind.deployment,
      refs: const ['role.alpha'],
      attributes: const {
        'roleRefs': ['role.alpha'],
        'replicas': 3
      },
    );
    final group = BlueprintObject(
      id: 'group.planned',
      kind: 'instanceGroup',
      name: '规划副本组',
      scope: ScopeKind.instanceGroup,
      refs: const ['deploy.planned', 'role.alpha'],
      attributes: const {'replicas': 3},
    );
    (architecture['deployments'] as List).add(detailed.toJson());
    (architecture['instanceGroups'] as List).add(group.toJson());
    final original = BlueprintDocument.fromJson(json);
    final moved = editing.placeInProcess(original,
        roleId: 'role.alpha', processId: 'process.beta');

    expect(
      moved.architecture.deployments
          .singleWhere((item) => item.id == detailed.id)
          .toJson(),
      detailed.toJson(),
    );
    expect(moved.architecture.instanceGroups.single.toJson(), group.toJson());
    final plan = ServiceAssemblyPlan.resolve(moved);
    expect(plan.processFor('role.alpha'), 'process.beta');
    expect(plan.valid, isFalse);
    expect(
      plan.diagnostics,
      contains(predicate<Diagnostic>((item) =>
          item.blocking &&
          item.path == 'architecture.deployment.${detailed.id}')),
    );
    expect(
      () => editing.placeInProcess(original,
          roleId: 'role.alpha', processId: detailed.id),
      throwsA(isA<ProjectGenerationException>()),
    );
  });

  test('单进程边界仍拒绝两个进程，不静默改变需求', () {
    final json =
        jsonDecode(jsonEncode(twoProcesses().toJson())) as Map<String, dynamic>;
    final extensions = json['extensions'] as Map;
    extensions[RuntimeBoundary.extensionKey] =
        RuntimeBoundary.read(Map<String, dynamic>.from(extensions))!
            .copyWith(deployment: ServerDeployment.singleProcess)
            .toJson();
    expect(ServiceAssemblyPlan.resolve(BlueprintDocument.fromJson(json)).valid,
        isFalse);
  });

  test('独立职责可以放入同机两个进程，不要求追加游戏能力或隐式通信', () {
    final blueprint = twoProcesses();
    final assembly = ServiceAssemblyPlan.resolve(blueprint);
    expect(assembly.diagnostics, isEmpty);
    final plan = const PrototypeComposer().compose(
      CompositionInput(blueprint: blueprint, catalog: builtInCatalog()),
    );
    final lifecycle =
        plan.diagnostics.singleWhere((d) => d.code == 'LIFECYCLE-01');
    expect(lifecycle.severity, DiagnosticSeverity.info);
    expect(lifecycle.explanation, contains('独立启动和关闭'));
    expect(lifecycle.blocking, isFalse);
    expect(
        const GenerationReadinessUseCase()
            .check(blueprint: blueprint, plan: plan)
            .ready,
        isTrue);
    expect(assembly.requiredModules,
        {'zero-core', 'zero-net', 'zero-runtime-bootstrap'});
    expect(blueprint.architecture.links, isEmpty);
  });

  test('部署节点随进程保留，大小写归一，冲突指向运行边界', () {
    const editing = ServiceDesignEditing();
    final first = editing.setProcessNode(twoProcesses(),
        processId: 'process.alpha', nodeId: ' Site-A ');
    final same = editing.setProcessNode(first,
        processId: 'process.beta', nodeId: 'SITE-a');
    final plan = ServiceAssemblyPlan.resolve(same);
    expect(plan.diagnostics, isEmpty);
    expect(plan.processNodes,
        {'process.alpha': 'site-a', 'process.beta': 'site-a'});
    expect(plan.nodeFor('role.alpha'), 'site-a');
    final moved = editing.placeInProcess(same,
        roleId: 'role.alpha', processId: 'process.beta');
    expect(moved.architecture.deployments.map(serviceProcessNodeId),
        ['site-a', 'site-a']);
    final split = editing.setProcessNode(first,
        processId: 'process.beta', nodeId: 'site-b');
    final issue = ServiceAssemblyPlan.resolve(split).diagnostics.single;
    expect(issue.code, ServiceAssemblyPlan.processNodeDiagnosticCode);
    expect(issue.path, 'extensions.runtimeBoundary.deployment');
    expect(issue.relatedIds, ['process.alpha', 'process.beta']);
    final cleared =
        editing.setProcessNode(same, processId: 'process.beta', nodeId: null);
    expect(ServiceAssemblyPlan.resolve(cleared).nodeFor('role.beta'), isNull);
    expect(cleared.architecture.deployments.last.refs, ['role.beta']);
  });

  test('无效导入节点可定位和原位修复，进程与服务引用完整保留', () {
    final data =
        jsonDecode(jsonEncode(twoProcesses().toJson())) as Map<String, dynamic>;
    final first =
        ((data['architecture'] as Map)['deployments'] as List).first as Map;
    (first['attributes'] as Map)[serviceProcessNodeField] = null;
    final blueprint = BlueprintDocument.fromJson(data);
    final issue = ServiceAssemblyPlan.resolve(blueprint).diagnostics.single;
    expect(issue.code, ServiceAssemblyPlan.processNodeDiagnosticCode);
    expect(issue.path, 'architecture.deployments.process.alpha.nodeId');
    const editing = ServiceDesignEditing();
    expect(
        () => editing.setProcessNode(blueprint,
            processId: 'process.alpha', nodeId: 'invalid/host'),
        throwsFormatException);
    final fixed = editing.setProcessNode(blueprint,
        processId: 'process.alpha', nodeId: 'node-a');
    expect(ServiceAssemblyPlan.resolve(fixed).diagnostics, isEmpty);
    expect(fixed.architecture.deployments.first.refs, ['role.alpha']);
    expect(fixed.architecture.deployments.last.toJson(),
        blueprint.architecture.deployments.last.toJson());
  });
}
