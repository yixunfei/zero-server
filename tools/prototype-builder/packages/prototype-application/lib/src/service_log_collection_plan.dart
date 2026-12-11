import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_dependency.dart';

/// Pairs a collector's Kafka input with its explicitly selected outputs.
final class ServiceLogCollectionPlan {
  final ModuleInstanceSpec module;
  final ServiceKafkaBroker broker;
  final BlueprintObject? clickhouse;
  final BlueprintObject? hadoop;
  final ArchitecturePortLink collection;
  final ArchitecturePortLink? storage;
  final ArchitecturePortLink? archive;

  const ServiceLogCollectionPlan._(
    this.module, this.broker, this.clickhouse, this.hadoop, this.collection,
    this.storage, this.archive,
  );

  PortLogCollectionBinding get input => collection.logCollectionBinding!;
  PortLogStorageBinding? get output => storage?.logStorageBinding;
  PortLogArchiveBinding? get archiveOutput => archive?.logArchiveBinding;
  String get kafkaMaterialKey => '${module.id}.collector.kafka.credentialsFile';
  String get clickhouseMaterialKey => '${module.id}.collector.clickhouse.credentialsFile';
  String get hadoopMaterialKey => '${module.id}.collector.hadoop.credentialsFile';

  Map<String, Object> toJson(String? process) => {
    'moduleRef': module.id,
    'ownerService': module.ownerRef,
    if (process != null) 'ownerProcess': process,
    'collectionLink': collection.object.id,
    if (storage case final link?) 'storageLink': link.object.id,
    if (archive case final link?) 'archiveLink': link.object.id,
    'brokerRef': broker.id,
    if (clickhouse case final node?) 'clickhouseRef': node.id,
    if (hadoop case final node?) 'hadoopRef': node.id,
    'input': input.toJson(),
    if (output case final destination?) 'output': destination.toJson(),
    if (archiveOutput case final destination?) 'archive': destination.toJson(),
    'kafkaMaterialKey': kafkaMaterialKey,
    if (storage != null) 'clickhouseMaterialKey': clickhouseMaterialKey,
    if (archive != null) 'hadoopMaterialKey': hadoopMaterialKey,
    'offsetCommit': archive != null && storage != null ? 'afterAllSelectedStorage' : 'afterConfirmedStorage',
  };

  static List<ServiceLogCollectionPlan> resolve(
    BlueprintDocument blueprint,
    Set<String> onlineServices,
    List<Diagnostic> diagnostics,
  ) {
    final graph = blueprint.architecture;
    final modules = graph.moduleInstances.where((module) => module.isLogCollector).toList();
    if (modules.isEmpty) return const [];
    final invalid = {
      for (final issue in validateArchitecturePorts(blueprint))
        if (issue.blocking) ...issue.relatedIds,
    };
    final ports = {for (final port in graph.ports) port.id: port};
    final components = {for (final component in graph.components) component.id: component};
    final collect = <String, List<ArchitecturePortLink>>{};
    final store = <String, List<ArchitecturePortLink>>{};
    final archives = <String, List<ArchitecturePortLink>>{};
    for (final object in graph.links) {
      if (!(object.attributes.containsKey(PortLogCollectionBinding.field) ||
            object.attributes.containsKey(PortLogStorageBinding.field) ||
            object.attributes.containsKey(PortLogArchiveBinding.field)) ||
          invalid.contains(object.id) || object.refs.any(invalid.contains)) continue;
      final link = ArchitecturePortLink.read(object);
      if (link == null) continue;
      final owner = ports[link.sourcePortRef]?.ownerRef;
      if (owner == null) continue;
      final routes = link.logCollectionBinding != null ? collect :
          link.logArchiveBinding != null ? archives : store;
      (routes[owner] ??= []).add(link);
    }
    final groups = <(String, String)>{};
    final archiveDirectories = <(String, String, String)>{};
    final plans = <ServiceLogCollectionPlan>[];
    for (final module in modules) {
      final inputs = collect[module.id] ?? const [];
      final outputs = store[module.id] ?? const [];
      final archiveLinks = archives[module.id] ?? const [];
      final routes = [...inputs, ...outputs, ...archiveLinks];
      void reject(String explanation) => diagnostics.add(Diagnostic(
        code: 'ARCH-LOG-COLLECTOR-01',
        path: 'architecture.moduleInstances.${module.id}.portRefs',
        relatedIds: [module.id, module.ownerRef, ...module.portRefs,
          for (final link in routes) link.object.id],
        severity: DiagnosticSeverity.error,
        explanation: explanation,
        blocking: true,
      ));
      if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion ||
          invalid.contains(module.id) || !onlineServices.contains(module.ownerRef) ||
          module.configuration.isNotEmpty || inputs.length != 1 ||
          outputs.length > 1 || archiveLinks.length > 1 || routes.length < 2 ||
          module.portRefs.where((id) => ports[id]?.direction == PortDirection.consume).length != routes.length ||
          routes.map((link) => link.sourcePortRef).toSet().length != routes.length) {
        reject('每个在线日志采集模块需要 Kafka 采集端口和至少一个独立存储端口。');
        continue;
      }
      final input = inputs.single;
      final output = outputs.firstOrNull;
      final archive = archiveLinks.firstOrNull;
      final brokerObject = components[ports[input.targetPortRef]?.ownerRef];
      final clickhouse = components[ports[output?.targetPortRef]?.ownerRef];
      final hadoop = components[ports[archive?.targetPortRef]?.ownerRef];
      ServiceKafkaBroker? broker;
      try {
        broker = brokerObject == null ? null : ServiceKafkaBroker.read(brokerObject);
      } on FormatException catch (failure) {
        reject(failure.message);
        continue;
      }
      bool matches(BlueprintObject? node, ArchitectureDependency type) =>
          node != null && node.attributes['runtime'] == 'external' &&
          ArchitectureDependency.read(node) == type;
      if (broker == null ||
          (output != null && !matches(clickhouse, ArchitectureDependency.clickhouse)) ||
          (archive != null && !matches(hadoop, ArchitectureDependency.hadoop))) {
        reject('采集端口需要连接外部 Kafka，存储端口需要连接对应的外部节点。');
        continue;
      }
      if (!groups.add((broker.id, input.logCollectionBinding!.group))) {
        reject('同一 Kafka 节点上的不同采集模块需要独立消费组。');
        continue;
      }
      if (archive?.logArchiveBinding case final destination?) {
        if (!archiveDirectories.add((destination.nameNode.toLowerCase(),
            destination.directory, input.logCollectionBinding!.topic))) {
          reject('同一 HDFS 目录与主题只能由一个采集模块写入。');
          continue;
        }
      }
      plans.add(ServiceLogCollectionPlan._(module, broker, clickhouse, hadoop,
          input, output, archive));
    }
    return List.unmodifiable(plans);
  }
}
