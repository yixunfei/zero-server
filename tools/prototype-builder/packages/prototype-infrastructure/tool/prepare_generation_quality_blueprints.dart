import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

enum _Case { full, local, rpc, message, withoutRedis, splitKafka, tlsIngress, tlsNacos }

const _services = ServiceDesignEditing();
const _dependencies = ArchitectureDependencyEditing();
const _ports = ArchitecturePortEditing();
const _modules = ModuleEditing();
const _query = 'protocol.lookup';
const _event = 'protocol.signal';

/// 写出尚未审查来源的通用验收蓝图，供 GUI 或正式 CLI 重开。
Future<void> main(List<String> args) async {
  if (args.length != 5) {
    stderr
        .writeln('用法：dart run tool/prepare_generation_quality_blueprints.dart '
            '<full|local|rpc|message|withoutRedis|splitKafka|tlsIngress|tlsNacos> <新蓝图路径> '
            '<Kafka端口> <Nacos端口> <Redis端口>');
    exitCode = 2;
    return;
  }
  final mode = _Case.values.byName(args[0]);
  final [kafka, nacos, redis] = args.skip(2).map(_endpoint).toList();
  final blueprint = _prepare(mode, kafka, nacos, redis);
  await const BlueprintFileWriter()
      .write(args[1], const BlueprintCodec().encode(blueprint));
}

String _endpoint(String value) {
  final endpoint = '127.0.0.1:$value';
  if (!ArchitectureDependency.acceptsLoopbackEndpoint(endpoint)) {
    throw const FormatException('验收端口须为 1–65535 的整数。');
  }
  return endpoint;
}

BlueprintDocument _prepare(
    _Case mode, String kafka, String nacos, String redis) {
  final local = mode == _Case.local;
  final tlsIngress = mode == _Case.tlsIngress;
  final multi = !local && !tlsIngress;
  final useRpc = multi && mode != _Case.message;
  final useMessages = multi && mode != _Case.rpc;
  final discover =
      const {_Case.full, _Case.withoutRedis, _Case.splitKafka, _Case.tlsNacos}.contains(mode);
  final boundary = local
      ? RuntimeBoundary.offline()
      : RuntimeBoundary.localOnline().copyWith(
          gameplay: GameplayLocation.none,
          state: StateBoundary.remote,
          deployment: ServerDeployment.singleMachine,
        );
  var model = BlueprintDocument(
    schemaVersion: ModuleInstanceSpec.schemaVersion,
    project: const ProjectSpec(id: 'quality-scaffold', name: '通用多服务验收'),
    extensions: {RuntimeBoundary.extensionKey: boundary.toJson()},
  );
  for (final (id, name) in [
    ('ingress', '入口服务'),
    if (multi) ('scheduler', '调度服务'),
    if (useRpc) ('query', '查询服务'),
    if (useMessages) ('observer', '观察服务'),
  ]) {
    final role = 'role.$id';
    model = _services.save(
      model,
      ServiceDesign(
        role: BlueprintObject(
            id: role, kind: 'role', name: name, scope: ScopeKind.role),
        location: local
            ? ServiceRuntimeLocation.local
            : ServiceRuntimeLocation.server,
        features: [],
      ),
    );
    if (local) continue;
    if (id == 'ingress' || useRpc && id == 'scheduler' || discover && id == 'query') {
      model = _services.configureEndpoint(model,
          roleId: role, transport: 'tcp', enabled: true,
          security: tlsIngress ? ServiceEndpointSecurity.tls : null,
          host: tlsIngress ? '0.0.0.0' : '127.0.0.1',
          port: tlsIngress ? 19470 : 0);
    }
    model = _services.placeInProcess(model,
        roleId: role, processId: 'process.$id', processName: '$name进程');
  }
  if (local) return model;
  if (tlsIngress) {
    return ServiceContainerSettings(processes: ['process.ingress'],
      hostIngress: {model.architecture.endpoints.single.id: 29470}).install(model);
  }
  model = const ServiceKafkaEditing().add(model);
  final broker = model.architecture.components.last.id;
  model = const ServiceKafkaEditing()
      .update(model, broker, name: '共享 Kafka 集群', bootstrap: kafka);
  if (discover) model = _withNacos(model, nacos, tls: mode == _Case.tlsNacos);
  if (useRpc) model = _withQueries(model, broker, discover);
  if (useMessages) {
    if (mode == _Case.splitKafka)
      model = const ServiceKafkaEditing().add(model);
    final messageBroker = mode == _Case.splitKafka
        ? model.architecture.components.last.id
        : broker;
    model = _withMessages(model, messageBroker);
  }
  if (mode == _Case.full || mode == _Case.tlsNacos) model = _withRedis(model, redis);
  return model;
}

BlueprintDocument _withQueries(
    BlueprintDocument model, String broker, bool discover) {
  model = _portEdit(
      model,
      SaveOperationContract(const BlueprintObject(
        id: _query,
        name: '读取临时值',
        kind: 'protocol',
        scope: ScopeKind.project,
        attributes: {
          'kind': OperationContract.kind,
          'version': 1,
          'operation': 'lookup',
          'semantics': 'readOnly',
          'request': [
            {'name': 'key', 'type': 'text'},
          ],
          'response': [
            {'name': 'value', 'type': 'text'},
          ],
          'errors': ['VALUE_MISSING'],
        },
      )));
  model = _port(model, 'port.lookup', 'role.query', PortDirection.provide,
      '提供查询', _query);
  for (final role in ['ingress', 'scheduler']) {
    final source = 'port.$role.lookup';
    final link = 'link.$role.lookup';
    model = _port(
        model, source, 'role.$role', PortDirection.consume, '请求查询', _query);
    model = _portEdit(
        model,
        SaveArchitecturePortLink(link,
            name: '查询临时值',
            sourcePortRef: source,
            targetPortRef: 'port.lookup',
            interaction: PortInteraction.requestResponse,
            viaRef: broker));
    model = _portEdit(
        model,
        ConfigurePortRequest(
            link, PortRequestBinding.kafka(5000, discoverTarget: discover)));
  }
  return model;
}

BlueprintDocument _withMessages(BlueprintDocument model, String broker) {
  model = _portEdit(
      model,
      SaveMessagePayloadContract(const BlueprintObject(
        id: _event,
        name: '通用信号',
        kind: 'protocol',
        scope: ScopeKind.project,
        attributes: {
          'kind': MessagePayloadContract.kind,
          'version': 1,
          'message': 'signal',
          'payload': [
            {'name': 'sequence', 'type': 'integer'},
          ],
        },
      )));
  for (final role in ['ingress', 'scheduler', 'observer']) {
    final module = 'module.$role.signal';
    model = _module(
        model, AddPlanningModule(module, ownerRef: 'role.$role', name: '信号端口'));
    final sends = role == 'ingress';
    model = _port(
        model,
        'port.$role.signal',
        module,
        sends ? PortDirection.consume : PortDirection.provide,
        sends ? '发布信号' : '接收信号',
        _event);
    if (role != 'scheduler') {
      model = _port(
          model,
          'port.$role.deliver',
          module,
          sends ? PortDirection.consume : PortDirection.provide,
          sends ? '发送通知' : '接收通知',
          _event);
    }
    model = _module(model, BindMessagePortModule(module));
  }
  for (final (link, source, target, interaction) in [
    (
      'link.scheduler.signal',
      'port.ingress.signal',
      'port.scheduler.signal',
      PortInteraction.publishSubscribe
    ),
    (
      'link.observer.signal',
      'port.ingress.signal',
      'port.observer.signal',
      PortInteraction.publishSubscribe
    ),
    (
      'link.observer.deliver',
      'port.ingress.deliver',
      'port.observer.deliver',
      PortInteraction.oneWay
    ),
  ]) {
    model = _portEdit(
        model,
        SaveArchitecturePortLink(link,
            name: interaction.label,
            sourcePortRef: source,
            targetPortRef: target,
            interaction: interaction,
            viaRef: broker));
    model = _portEdit(
        model,
        ConfigurePortMessage(link, PortMessageBinding.kafka(5000),
            viaRef: broker));
  }
  return model;
}

BlueprintDocument _withNacos(BlueprintDocument model, String endpoint, {required bool tls}) {
  model = _dependencies.add(model, ArchitectureDependency.nacos);
  final node = model.architecture.components.last.id;
  model = _dependencies.configureNacosDirectoryTarget(
      model,
      node,
      NacosDirectoryTarget.read(
          {'serverAddr': endpoint, 'namespace': 'public', if (tls) 'transport': 'tls'}));
  model = _port(model, 'port.nacos', node, PortDirection.provide, '注册和发现');
  for (final role in ['ingress', 'scheduler', 'query']) {
    final module = 'module.$role.discovery';
    final port = 'port.$role.discover';
    model = _module(
        model,
        AddNacosDiscoveryModule(module,
            ownerRef: 'role.$role', name: 'Nacos 发现'));
    model = _port(model, port, module, PortDirection.consume, '发布服务');
    model = _resource(model, 'link.$role.discover', port, 'port.nacos',
        PortResourceBinding.nacosPublication);
  }
  return model;
}

BlueprintDocument _withRedis(BlueprintDocument model, String endpoint) {
  model = _dependencies.add(model, ArchitectureDependency.redis);
  final node = model.architecture.components.last.id;
  model = _dependencies.configureRedisEndpoint(model, node, endpoint);
  model = _module(
      model,
      const AddRedisCacheModule('module.query.cache',
          ownerRef: 'role.query', name: '临时值缓存'));
  model = _port(model, 'port.redis', node, PortDirection.provide, 'Redis 键空间');
  model = _port(model, 'port.query.cache', 'module.query.cache',
      PortDirection.consume, '读取临时值');
  return _resource(model, 'link.query.cache', 'port.query.cache', 'port.redis',
      PortResourceBinding.redisCacheBackend);
}

BlueprintDocument _resource(BlueprintDocument model, String id, String source,
    String target, PortResourceBinding binding) {
  model = _portEdit(
      model,
      SaveArchitecturePortLink(id,
          name: '访问资源',
          sourcePortRef: source,
          targetPortRef: target,
          interaction: PortInteraction.resourceAccess));
  return _portEdit(model, ConfigurePortResource(id, binding));
}

BlueprintDocument _port(BlueprintDocument model, String id, String owner,
        PortDirection direction, String name, [String? contract]) =>
    _portEdit(
        model,
        AddArchitecturePort(ArchitecturePort(
            id: id,
            name: name,
            ownerRef: owner,
            direction: direction,
            contractRef: contract)));

BlueprintDocument _portEdit(BlueprintDocument model, PortEdit edit) =>
    _ports.apply(model, edit, base: model);

BlueprintDocument _module(BlueprintDocument model, ModuleEdit edit) =>
    _modules.apply(model, edit, base: model);
