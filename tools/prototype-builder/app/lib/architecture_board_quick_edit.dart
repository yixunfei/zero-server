import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'workbench_input.dart';
import 'connection_options.dart';
import 'preset_input.dart';

/// 快改只触及服务名称与已有监听的地址、端口。取消或任一字段失败都不提交。
Future<BlueprintDocument?> quickEditService(
  BuildContext context,
  BlueprintDocument blueprint,
  ServiceDesign service,
) {
  final form = GlobalKey<FormState>();
  var name = service.name;
  String? error;
  final endpoints = blueprint.architecture.endpoints.where(
    (e) => e.attributes['ownerRef'] == service.id,
  );
  final bindings = <_ListenerEdit>[
    for (final endpoint in endpoints)
      if (_ListenerEdit.supported(endpoint)) _ListenerEdit(endpoint),
  ];
  return showDialog<BlueprintDocument>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        void save() {
          if (!form.currentState!.validate()) return;
          const editing = ServiceDesignEditing();
          try {
            var next = blueprint;
            if (name.trim() != service.name) {
              next = editing.save(
                next,
                ServiceDesign.read(service.role.copyWith(name: name.trim()))!,
              );
            }
            for (final binding in bindings) {
              next = binding.apply(next, service.id);
            }
            Navigator.pop(context, next);
          } on ProjectGenerationException catch (e) {
            update(() => error = e.message);
          } on FormatException catch (e) {
            update(() => error = e.message);
          }
        }

        return AlertDialog(
          title: const Text('快速编辑服务'),
          content: SizedBox(
            width: 440,
            child: WorkbenchDialogBody(
              error: error,
              child: Form(
                key: form,
                onChanged: () {
                  if (error != null) update(() => error = null);
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      service.id,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    requiredTextInput(
                      key: ValueKey('board-quick-name:${service.id}'),
                      autofocus: true,
                      initial: name,
                      label: '服务显示名',
                      validator: (v) =>
                          v == null || v.trim().isEmpty ? '请填写服务显示名' : null,
                      onChanged: (v) => name = v,
                      onFieldSubmitted: (_) => save(),
                    ),
                    if (bindings.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text('监听端口填 0 时由系统分配。'),
                      for (final binding in bindings) binding.fields(context),
                    ],
                    if (service.remote &&
                        (bindings.isEmpty ||
                            endpoints.length != bindings.length))
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: Text('如需添加入口或调整其他监听，请打开“接入与进程”。'),
                      ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              key: const ValueKey('board-quick-save'),
              onPressed: save,
              child: const Text('应用修改'),
            ),
          ],
        );
      },
    ),
  );
}

class _ListenerEdit {
  final BlueprintObject endpoint;
  final String transport;
  final Map bind;
  late String host = bind['address']?.toString() ?? '';
  late String port = bind['port']?.toString() ?? '';

  _ListenerEdit(this.endpoint)
    : transport = endpoint.attributes['transport'] as String,
      bind = endpoint.attributes['bind'] as Map;

  // 包含自定义绑定或控制/数据双端口的监听留在完整表单，避免折叠未知字段。
  static bool supported(BlueprintObject object) {
    final transport = object.attributes['transport'];
    final binding = object.attributes['bind'];
    return const {'tcp', 'websocket', 'http'}.contains(transport) &&
        binding is Map &&
        binding.keys.every(const {'address', 'port', 'transport'}.contains) &&
        (binding['transport'] == null || binding['transport'] == transport);
  }

  Widget fields(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${transport == 'websocket' ? 'WebSocket' : transport.toUpperCase()} · ${endpoint.id}',
          style: Theme.of(context).textTheme.labelMedium,
        ),
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: PresetInput(
                id: 'board-quick-host:${endpoint.id}',
                initial: host,
                options: listenAddresses,
                requiredValue: true,
                decoration: const InputDecoration(labelText: '监听地址'),
                onChanged: (v) => host = v,
                validator: (v) =>
                    v == null || v.trim().isEmpty ? '请填写监听地址' : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: PresetInput(
                id: 'board-quick-port:${endpoint.id}',
                initial: port,
                keyboardType: TextInputType.number,
                options: listenerPorts,
                requiredValue: true,
                decoration: const InputDecoration(labelText: '端口'),
                onChanged: (v) => port = v,
                validator: (v) {
                  final number = int.tryParse(v?.trim() ?? '', radix: 10);
                  return number == null || number < 0 || number > 65535
                      ? '请填 0–65535'
                      : null;
                },
              ),
            ),
          ],
        ),
      ],
    ),
  );

  BlueprintDocument apply(BlueprintDocument source, String role) {
    final value = int.parse(port.trim(), radix: 10);
    if (host.trim() == bind['address'] && value == bind['port']) return source;
    return const ServiceDesignEditing().configureEndpoint(
      source,
      roleId: role,
      transport: transport,
      enabled: true,
      endpointId: endpoint.id,
      host: host.trim(),
      port: value,
    );
  }
}
