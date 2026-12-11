import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  test('服务删除只清理标准监听和简单放置，保留调用、数据与稳定标识', () {
    const services = ServiceDesignEditing();
    const calls = ServiceCallEditing();
    var blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'service-removal', name: '服务移除'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline().toJson(),
      },
    );
    for (var i = 0; i < 2; i++) {
      blueprint = services.add(blueprint, ServiceRuntimeLocation.server);
      blueprint = services.placeInProcess(blueprint,
          roleId: blueprint.architecture.roles.last.id,
          processId: 'process.main');
    }
    const source = 'role.service1';
    const target = 'role.service2';
    for (final id in [source, target]) {
      blueprint = services.configureEndpoint(blueprint,
          roleId: id, transport: 'tcp', enabled: true);
    }
    blueprint =
        const ServiceStateEditing().add(blueprint, owner: target, name: '状态');
    blueprint = calls
        .add(blueprint, source: source, target: target, operations: ['read']);
    final next = services.remove(blueprint, target);
    expect(next.architecture.roles.single.id, source);
    expect(next.architecture.deployments.single.refs, [source]);
    expect(next.architecture.endpoints.single.scopeRef, source);
    expect(next.architecture.dataDomains.single.toJson(),
        blueprint.architecture.dataDomains.single.toJson());
    expect(next.architecture.links.single.toJson(),
        blueprint.architecture.links.single.toJson());
    expect(
        ServiceAssemblyPlan.resolve(next).diagnostics,
        contains(isA<Diagnostic>().having(
            (d) => d.path, 'link path', 'architecture.links.link.call1')));
    final replacement = services.add(next, ServiceRuntimeLocation.server);
    expect(replacement.architecture.roles.last.id, 'role.service3');
    final afterLinkRemoval = calls.remove(replacement, 'link.call1');
    final newLink = calls.add(afterLinkRemoval,
        source: source, target: 'role.service3', operations: ['read']);
    expect(newLink.architecture.links.single.id, 'link.call2');
  });
}
