import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

import 'service_call_assembly_test.dart' show together;
import 'service_process_assembly_test.dart' show twoProcesses;

const _message = BlueprintObject(
  id: 'protocol.measure',
  kind: 'protocol',
  name: 'Measure',
  scope: ScopeKind.project,
  attributes: {
    'kind': MessagePayloadContract.kind,
    'version': 2,
    'message': 'measure',
    'payload': [
      {'name': 'units', 'type': 'integer'},
    ],
  },
);
const _id = 'link.measure';

BlueprintDocument _edit(BlueprintDocument draft, PortEdit command) =>
    const ArchitecturePortEditing().apply(draft, command, base: draft);

BlueprintDocument _messageGraph(BlueprintDocument draft,
    {PortInteraction interaction = PortInteraction.oneWay}) {
  for (final command in [
    SaveMessagePayloadContract(_message),
    AddArchitecturePort(const ArchitecturePort(
      id: 'port.out',
      name: 'Output',
      ownerRef: 'role.alpha',
      direction: PortDirection.consume,
      contractRef: 'protocol.measure',
    )),
    AddArchitecturePort(const ArchitecturePort(
      id: 'port.in',
      name: 'Input',
      ownerRef: 'role.beta',
      direction: PortDirection.provide,
      contractRef: 'protocol.measure',
    )),
    SaveArchitecturePortLink(_id,
        name: 'Measure',
        sourcePortRef: 'port.out',
        targetPortRef: 'port.in',
        interaction: interaction),
    ConfigurePortMessage(_id, PortMessageBinding(500)),
  ]) {
    draft = _edit(draft, command);
  }
  return draft;
}

void main() {
  test('Kafka 单向消息显式绑定外部节点并保留既有本地交付形状', () {
    const migration = ModuleEditing();
    const kafka = ServiceKafkaEditing();
    final draft = kafka.add(_messageGraph(
        migration.previewMigration(twoProcesses()).upgraded!));
    expect(() => _edit(draft, ConfigurePortMessage(_id, PortMessageBinding.kafka(700))),
        throwsFormatException);
    final selected = _edit(draft, ConfigurePortMessage(_id,
        PortMessageBinding.kafka(700), viaRef: 'component.kafka1'));
    final saved = const BlueprintCodec().decode(const BlueprintCodec().encode(selected));
    final plan = ServiceAssemblyPlan.resolve(saved);
    expect(plan.diagnostics.map((issue) => issue.toJson()), isEmpty);
    expect(plan.calls, isEmpty);
    expect(plan.messages.single.broker?.id, 'component.kafka1');
    expect(plan.messages.single.link.object.refs, ['port.out', 'port.in', 'component.kafka1']);
    expect(plan.kafkaBrokers.keys, unorderedEquals(['role.alpha', 'role.beta']));
    expect(plan.materialReferences, contains('role.beta.rpc.credentialsFile'));
    expect(plan.configurations['role.beta']!.values, isNot(contains('runtime.rpc.trace.enabled')));
    expect(plan.bindings.singleWhere((binding) => binding.moduleId == 'zero-rpc-kafka').contractRef,
        'contract.serviceMessage.link.measure');
    final beta = plan.services.singleWhere((service) => service.id == 'role.beta');
    final controls = const ServiceConfigurationResolver().resolve(
        saved, beta, offerCallTracing: true);
    expect(controls.values['runtime.rpc.trace.enabled']?.value, isFalse);
    final traced = ServiceAssemblyPlan.resolve(BlueprintDocument.fromJson({
      ...saved.toJson(),
      'configuration': [
        ...saved.configuration.map((value) => value.toJson()),
        const ConfigValue(
          path: 'runtime.rpc.trace.enabled',
          type: 'bool',
          value: true,
          source: 'fixture',
          scope: ScopeKind.role,
          scopeRef: 'role.beta',
        ).toJson(),
      ],
    }));
    expect(traced.diagnostics.map((issue) => issue.toJson()), isEmpty);
    expect(traced.tracedServices, ['role.beta']);
    expect(traced.requiredModules, contains('zero-log'));
    final local = _edit(saved, ConfigurePortMessage(_id, PortMessageBinding(500)));
    expect(local.architecture.links.single.toJson(), draft.architecture.links.single.toJson());
  });

  test('Kafka 发布端口允许多个订阅并要求同一节点和期限', () {
    const migration = ModuleEditing();
    var draft = const ServiceKafkaEditing().add(_messageGraph(
        migration.previewMigration(twoProcesses()).upgraded!,
        interaction: PortInteraction.publishSubscribe));
    const second = 'link.second';
    for (final command in [
      ConfigurePortMessage(_id, PortMessageBinding.kafka(700), viaRef: 'component.kafka1'),
      AddArchitecturePort(const ArchitecturePort(id: 'port.second', name: 'Second',
          ownerRef: 'role.beta', direction: PortDirection.provide, contractRef: 'protocol.measure')),
      const SaveArchitecturePortLink(second, name: 'Second', sourcePortRef: 'port.out',
          targetPortRef: 'port.second', interaction: PortInteraction.publishSubscribe),
      ConfigurePortMessage(second, PortMessageBinding.kafka(700), viaRef: 'component.kafka1'),
    ]) {
      draft = _edit(draft, command);
    }
    final plan = ServiceAssemblyPlan.resolve(draft);
    expect(plan.diagnostics.map((issue) => issue.toJson()), isEmpty);
    expect(plan.messages.map((route) => route.id), [_id, second]);
    expect(plan.messages.every((route) => route.subscription && route.broker?.id == 'component.kafka1'), isTrue);
    final conflicting = _edit(draft, ConfigurePortMessage(second, PortMessageBinding.kafka(701)));
    expect(ServiceAssemblyPlan.resolve(conflicting).diagnostics.singleWhere((issue) =>
        issue.code == 'ARCH-MESSAGE-01').explanation, contains('发布期限'));
  });

  test('一个发布端口连接多个订阅端口，相同端口对的重复订阅阻断生成', () {
    const migration = ModuleEditing();
    var draft = _messageGraph(migration.previewMigration(together()).upgraded!,
        interaction: PortInteraction.publishSubscribe);
    draft = _edit(
        draft,
        AddArchitecturePort(const ArchitecturePort(
          id: 'port.second',
          name: 'Second input',
          ownerRef: 'role.beta',
          direction: PortDirection.provide,
          contractRef: 'protocol.measure',
        )));
    BlueprintDocument subscribe(
        BlueprintDocument document, String id, String target) {
      final connected = _edit(
          document,
          SaveArchitecturePortLink(
            id,
            name: id,
            sourcePortRef: 'port.out',
            targetPortRef: target,
            interaction: PortInteraction.publishSubscribe,
          ));
      return _edit(
          connected, ConfigurePortMessage(id, PortMessageBinding(700)));
    }

    draft = subscribe(draft, 'link.second', 'port.second');
    final selected = ServiceAssemblyPlan.resolve(draft);
    expect(selected.diagnostics.map((issue) => issue.toJson()), isEmpty);
    expect(selected.messages.map((route) => route.link.targetPortRef),
        ['port.in', 'port.second']);
    expect(selected.messages.every((route) => route.subscription), isTrue);

    final duplicate = ServiceAssemblyPlan.resolve(
        subscribe(draft, 'link.duplicate', 'port.in'));
    expect(duplicate.valid, isFalse);
    expect(
        duplicate.diagnostics
            .where((issue) => issue.code == 'ARCH-MESSAGE-01')
            .single
            .relatedIds,
        contains('link.duplicate'));

    final separated = _messageGraph(
        migration.previewMigration(twoProcesses()).upgraded!,
        interaction: PortInteraction.publishSubscribe);
    expect(ServiceAssemblyPlan.resolve(separated).messages, isEmpty);
  });

  test('同进程在线关系解析为独立消息，跨进程保存设计并阻断生成', () {
    const migration = ModuleEditing();
    final selected =
        _messageGraph(migration.previewMigration(together()).upgraded!);
    final plan = ServiceAssemblyPlan.resolve(selected);
    expect(plan.diagnostics.map((issue) => issue.toJson()), isEmpty);
    expect(plan.calls, isEmpty);
    expect(plan.messages.single.contract.wireMessage,
        'protocol.measure:2:measure');
    expect(plan.messages.single.process, plan.processFor('role.beta'));

    final separated =
        _messageGraph(migration.previewMigration(twoProcesses()).upgraded!);
    final rejected = ServiceAssemblyPlan.resolve(separated);
    expect(rejected.messages, isEmpty);
    expect(rejected.diagnostics.map((issue) => issue.code),
        contains('ARCH-MESSAGE-01'));
  });

  test('引用中的载荷不能移除或同版改形，单向关系不能绑定请求响应', () {
    final original = _messageGraph(
        const ModuleEditing().previewMigration(together()).upgraded!);
    final unchanged = const BlueprintCodec().encode(original);
    final incompatible = _message.copyWith(attributes: {
      ..._message.attributes,
      'payload': [
        {'name': 'units', 'type': 'boolean'},
      ],
    });
    expect(
        () => _edit(
            original, SaveMessagePayloadContract(incompatible, replace: true)),
        throwsFormatException);
    expect(
        () => _edit(
            original, const RemoveMessagePayloadContract('protocol.measure')),
        throwsFormatException);
    expect(
        () =>
            _edit(original, ConfigurePortRequest(_id, PortRequestBinding(500))),
        throwsFormatException);
    expect(const BlueprintCodec().encode(original), unchanged);

    final revision = _edit(
        original,
        SaveMessagePayloadContract(
            incompatible.copyWith(attributes: {
              ...incompatible.attributes,
              'version': 3,
            }),
            replace: true));
    expect(
        ServiceAssemblyPlan.resolve(revision)
            .messages
            .single
            .contract
            .wireMessage,
        'protocol.measure:3:measure');
  });
}
