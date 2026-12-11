import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_dependency.dart';
import 'service_call_plan.dart';
import 'stateless_replica_group.dart';

/// One selected control-plane directory and its authorized direct relationship.
class LeaseDirectoryPlan {
  static const diagnosticCode = 'SERVICE-LEASE-DIRECTORY-01';
  final String id;
  final LeaseRegistryTarget target;
  final ServiceCallLink call;
  final String receiverProcess;
  final StatelessReplicaAssembly? replica;

  const LeaseDirectoryPlan(
    this.id,
    this.target,
    this.call,
    this.receiverProcess,
    this.replica,
  );

  String clientKey(String role) => '$role.leaseDirectory.credentialsFile';
  String serverKey(String role) => '$id.leaseDirectory.$role.credentialsFile';

  Map<String, Object> toJson() => {
    'id': id,
    ...target.toJson(),
    'linkId': call.id,
    'caller': call.source,
    'receiver': call.target,
    'receiverProcess': receiverProcess,
    if (replica case final group?) 'replicaGroup': group.group.id,
    'clientKeys': [clientKey(call.source), clientKey(call.target)],
    'registryKeys': [serverKey(call.source), serverKey(call.target)],
  };

  static List<LeaseDirectoryPlan> resolve(
    ArchitectureBlueprint architecture,
    List<ServiceCallLink> calls,
    List<ServiceDesign> services,
    Map<String, String?> processByService,
    Set<String> nacosRoles,
    List<StatelessReplicaAssembly> replicas,
    List<Diagnostic> diagnostics,
  ) {
    final directories = <LeaseDirectoryPlan>[];
    final registeredRoles = <String>{...nacosRoles};
    final addresses = <String>{};
    final declared = calls.where((call) => call.leaseDirectoryRef != null);
    final roles = {for (final service in services) service.id: service};
    for (final call in declared) {
      final ref = call.leaseDirectoryRef!;
      final matches = architecture.components.where(
        (object) => object.id == ref,
      );
      final node = matches.length == 1 ? matches.single : null;
      final settings = LeaseRegistryTarget.read(
        node?.attributes[LeaseRegistryTarget.field],
      );
      final process = processByService[call.target];
      final receiver = roles[call.target];
      final participants = [call.source, call.target];
      final incompatible = participants.any(
        (role) =>
            registeredRoles.contains(role) ||
            roles[role]?.nacosDiscovery == true,
      );
      if (node == null ||
          node.kind != 'component' ||
          node.scope != ScopeKind.project ||
          node.scopeRef != null ||
          node.refs.isNotEmpty ||
          node.attributes['runtime'] != 'external' ||
          ArchitectureDependency.read(node) !=
              ArchitectureDependency.leaseRegistry ||
          architecture.allObjects.where((object) => object.id == ref).length !=
              1 ||
          declared.where((other) => other.leaseDirectoryRef == ref).length !=
              1 ||
          settings == null ||
          addresses.contains(settings.serverAddr) ||
          settings.port == call.direct!.port ||
          process == null ||
          incompatible ||
          receiver == null ||
          receiver.localCache ||
          ServiceCallPlan.hasModulesOutsideInboundRequests(
            architecture.moduleInstances,
            call.target,
            [call],
          )) {
        diagnostics.add(
          Diagnostic(
            code: diagnosticCode,
            path: 'architecture.links.${call.id}.requestBinding.discoveryRef',
            relatedIds: [call.id, ref],
            severity: DiagnosticSeverity.error,
            explanation: '租约目录需要独立的回环地址、有效租期、单独的只读关系及无状态接收职责。各职责只选择一个动态目录。',
            blocking: true,
          ),
        );
        continue;
      }
      registeredRoles.addAll(participants);
      addresses.add(settings.serverAddr);
      final replica = replicas.where((group) =>
          group.service == call.target &&
          group.group.routing == StatelessReplicaRouting.leaseDirectory).firstOrNull;
      directories.add(LeaseDirectoryPlan(ref, settings, call, process, replica));
    }
    return List.unmodifiable(directories);
  }
}
