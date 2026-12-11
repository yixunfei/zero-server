import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_port_editing.dart';

/// 解码 CLI 或文字提议使用的同一端口编辑命令。调用方负责修订及操作范围。
PortEdit? decodePortEdit(Map<dynamic, dynamic> step, String id) {
  const base = {'op', 'baseRevision', 'id'};
  final op = step['op'];
  switch (op) {
    case 'addOperationContract' || 'configureOperationContract':
      const attributes = {
        'version',
        'operation',
        'semantics',
        'request',
        'response',
        'errors',
      };
      if (step['name'] is! String ||
          !step.keys.every({...base, 'name', ...attributes}.contains)) {
        throw const FormatException('操作契约命令需要名称、版本、操作、语义、字段和错误声明。');
      }
      return SaveOperationContract(
        BlueprintObject(
          id: id,
          name: step['name'] as String,
          kind: 'protocol',
          scope: ScopeKind.project,
          attributes: {
            'kind': OperationContract.kind,
            for (final key in attributes) key: step[key],
          },
          status: const ObjectStatus(tool: ToolCapabilityState.plannable),
        ),
        replace: op == 'configureOperationContract',
      );
    case 'addMessagePayloadContract' || 'configureMessagePayloadContract':
      const attributes = {'version', 'message', 'payload'};
      if (step['name'] is! String ||
          !step.keys.every({...base, 'name', ...attributes}.contains)) {
        throw const FormatException('消息载荷命令需要名称、版本、消息标识和载荷字段。');
      }
      return SaveMessagePayloadContract(
        BlueprintObject(
          id: id,
          name: step['name'] as String,
          kind: 'protocol',
          scope: ScopeKind.project,
          attributes: {
            'kind': MessagePayloadContract.kind,
            for (final key in attributes) key: step[key],
          },
          status: const ObjectStatus(tool: ToolCapabilityState.plannable),
        ),
        replace: op == 'configureMessagePayloadContract',
      );
    case 'configurePortRequest' ||
        'configurePortResource' ||
        'configurePortMessage' ||
        'configurePortIngress' ||
        'configurePortObservation' ||
        'configurePortLogExport' ||
        'configurePortLogCollection' ||
        'configurePortLogStorage' || 'configurePortLogArchive' || 'configurePortLogQuery':
      if (!step.containsKey('binding') ||
          !step.keys.every(
            {
              ...base,
              'binding',
              if (op == 'configurePortMessage') 'viaRef',
            }.contains,
          )) {
        throw const FormatException('关系命令需要绑定对象，显式清除使用 null。');
      }
      final binding = step['binding'];
      if (op == 'configurePortResource') {
        final selection =
            binding == null ? null : PortResourceBinding.readSelection(binding);
        return ConfigurePortResource(
          id,
          selection?.binding,
          postgresqlTable: selection?.postgresqlTable,
          clickHouseView: selection?.clickHouseView,
          nacosCsvSnapshot: selection?.nacosCsvSnapshot,
        );
      }
      if (op == 'configurePortIngress') {
        final selection =
            binding == null ? null : PortIngressBinding.readSelection(binding);
        return ConfigurePortIngress(
          id,
          selection?.binding,
          http: selection?.http,
        );
      }
      if (op == 'configurePortObservation') {
        return ConfigurePortObservation(
          id,
          binding == null ? null : PortObservationBinding.fromJson(binding),
        );
      }
      if (op == 'configurePortLogExport') {
        return ConfigurePortLogExport(
          id,
          binding == null ? null : PortLogExportBinding.fromJson(binding),
        );
      }
      if (op == 'configurePortLogCollection') {
        return ConfigurePortLogCollection(id,
          binding == null ? null : PortLogCollectionBinding.fromJson(binding));
      }
      if (op == 'configurePortLogStorage') {
        return ConfigurePortLogStorage(id,
          binding == null ? null : PortLogStorageBinding.fromJson(binding));
      }
      if (op == 'configurePortLogArchive') {
        return ConfigurePortLogArchive(id,
          binding == null ? null : PortLogArchiveBinding.fromJson(binding));
      }
      if (op == 'configurePortLogQuery') {
        return ConfigurePortLogQuery(id,
          binding == null ? null : PortLogQueryBinding.fromJson(binding));
      }
      if (op == 'configurePortMessage') {
        final via = step['viaRef'];
        if (step.containsKey('viaRef') && via is! String) {
          throw const FormatException('消息关系中介需要有效的组件 ID。');
        }
        return ConfigurePortMessage(
          id,
          binding == null ? null : PortMessageBinding.fromJson(binding),
          viaRef: via as String?,
        );
      }
      return ConfigurePortRequest(
        id,
        binding == null ? null : PortRequestBinding.fromJson(binding),
      );
    case 'addPort' || 'configurePort':
      final port = ArchitecturePort.fromJson({
        for (final entry in step.entries)
          if (entry.key != 'op' && entry.key != 'baseRevision')
            entry.key: entry.value,
      });
      return op == 'addPort'
          ? AddArchitecturePort(port)
          : ConfigureArchitecturePort(port);
    case 'removePort' ||
        'removePortLink' ||
        'removeOperationContract' ||
        'removeMessagePayloadContract':
      if (!step.keys.every(base.contains)) {
        throw const FormatException('移除命令存在未知字段。');
      }
      return switch (op) {
        'removePort' => RemoveArchitecturePort(id),
        'removePortLink' => RemoveArchitecturePortLink(id),
        'removeMessagePayloadContract' => RemoveMessagePayloadContract(id),
        _ => RemoveOperationContract(id),
      };
    case 'addPortLink' || 'configurePortLink':
      final fields = {
        ...base,
        'name',
        'sourcePortRef',
        'targetPortRef',
        'interaction',
        'viaRef',
      };
      final via = step['viaRef'];
      final interaction = PortInteraction.values
          .where((item) => item.name == step['interaction'])
          .firstOrNull;
      if (step
          case {
            'name': final String name,
            'sourcePortRef': final String source,
            'targetPortRef': final String target,
            'interaction': final String _,
          }
          when step.keys.every(fields.contains) &&
              (!step.containsKey('viaRef') || via is String) &&
              interaction != null) {
        return SaveArchitecturePortLink(
          id,
          name: name,
          sourcePortRef: source,
          targetPortRef: target,
          interaction: interaction,
          viaRef: via as String?,
          replace: op == 'configurePortLink',
        );
      }
      throw const FormatException('端口关系命令需要名称、起点、终点和明确的交互。');
    default:
      return null;
  }
}
