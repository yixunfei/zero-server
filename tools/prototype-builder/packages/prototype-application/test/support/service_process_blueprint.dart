import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

BlueprintDocument twoProcesses() {
  const editing = ServiceDesignEditing();
  var blueprint = BlueprintDocument(
    project: const ProjectSpec(id: 'process-test', name: '独立服务'),
    extensions: {
      RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline()
          .copyWith(gameplay: GameplayLocation.none, state: StateBoundary.remote,
            deployment: ServerDeployment.singleMachine).toJson(),
    },
  );
  for (final id in ['alpha', 'beta']) {
    blueprint = editing.save(blueprint, ServiceDesign(
      role: BlueprintObject(id: 'role.$id', kind: 'role', name: id, scope: ScopeKind.role),
      location: ServiceRuntimeLocation.server, features: [],
    ));
    blueprint = editing.configureEndpoint(blueprint, roleId: 'role.$id', transport: 'tcp', enabled: true);
    blueprint = editing.placeInProcess(blueprint,
      roleId: 'role.$id', processId: 'process.$id', processName: '$id进程');
  }
  return blueprint;
}
