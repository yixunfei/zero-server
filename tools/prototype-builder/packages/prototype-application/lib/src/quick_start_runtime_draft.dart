import 'package:prototype_domain/prototype_domain.dart';

import 'project_generation.dart';
import 'service_assembly_plan.dart';
import 'service_design_editing.dart';

/// 从商业规划承接一个角色身份，创建可独立编辑和生成的运行草稿。
/// 保存原规划和新草稿由调用方负责，原蓝图保持只读。
class QuickStartRuntimeDraft {
  const QuickStartRuntimeDraft();

  List<BlueprintObject> sourceRoles(BlueprintDocument source) {
    final origin = source.extensions['quickStart'];
    if (origin is! Map ||
        origin['schema'] != 'zero.prototype.quick-start' ||
        origin['version'] != '2.0.0' ||
        !const {'singleRegion', 'multiRegion'}.contains(origin['scale'])) {
      return const [];
    }
    final counts = <String, int>{};
    for (final object in source.architecture.allObjects) {
      counts.update(object.id, (value) => value + 1, ifAbsent: () => 1);
    }
    return List.unmodifiable(source.architecture.roles.where((role) =>
        role.kind == 'role' &&
        role.scope == ScopeKind.role &&
        counts[role.id] == 1 &&
        role.name.trim().isNotEmpty));
  }

  BlueprintDocument create(
    BlueprintDocument source, {
    required String roleId,
    required String newProjectId,
  }) {
    if (newProjectId.trim().isEmpty || newProjectId == source.project.id) {
      throw const ProjectGenerationException('运行草稿需要独立的项目标识。');
    }
    final selected = sourceRoles(source).where((role) => role.id == roleId);
    if (selected.isEmpty) {
      throw const ProjectGenerationException('请选择原规划中唯一的服务角色。');
    }
    final role = selected.single;
    final draft = BlueprintDocument(
      project: ProjectSpec(
        id: newProjectId,
        name: '${source.project.name}（运行草稿）',
        description: source.project.description,
      ),
      catalogVersion: source.catalogVersion,
      requirements: RequirementGraph(
        rawDescription: source.requirements.rawDescription,
      ),
      decisions: [
        '从规划“${source.project.name}”（${source.project.id}）承接角色“${role.name}”（$roleId）的名称和标识。',
      ],
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.serverOnly().toJson(),
      },
    );
    const editing = ServiceDesignEditing();
    final service = editing.save(
      draft,
      ServiceDesign(
        role: BlueprintObject(
          id: role.id,
          kind: role.kind,
          name: role.name,
          scope: role.scope,
        ),
        location: ServiceRuntimeLocation.server,
        features: const [],
      ),
    );
    final process = editing.placeInProcess(
      service,
      roleId: role.id,
      processId: 'process.main',
    );
    final result = editing.configureEndpoint(
      process,
      roleId: role.id,
      transport: 'tcp',
      enabled: true,
      security: ServiceEndpointSecurity.plaintext,
    );
    final plan = ServiceAssemblyPlan.resolve(result);
    if (!plan.valid) {
      throw ProjectGenerationException(
        plan.diagnostics.firstWhere((issue) => issue.blocking).explanation,
      );
    }
    return result;
  }
}
