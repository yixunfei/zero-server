import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'runtime_parameter_editor.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 参数目录和最终值使用共享解析器；这里只编辑既有 ConfigValue。
class ServiceConfigurationEditor extends StatefulWidget {
  final BlueprintDocument blueprint;
  final Diagnostic? focusedIssue;
  final ValueChanged<BlueprintDocument> onChanged;
  final String? serviceId;
  final String? parameterPrefix;
  const ServiceConfigurationEditor({
    super.key,
    required this.blueprint,
    this.focusedIssue,
    this.serviceId,
    this.parameterPrefix,
    required this.onChanged,
  });

  @override
  State<ServiceConfigurationEditor> createState() =>
      _ServiceConfigurationEditorState();
}

class _ServiceConfigurationEditorState
    extends State<ServiceConfigurationEditor> {
  String? _serviceId;
  String _query = '';
  bool _changedOnly = false;

  @override
  Widget build(BuildContext context) {
    final services = <BlueprintObject>[];
    final serviceDesigns = <String, ServiceDesign>{};
    final rpcIds = rpcRuntimeServiceIds(widget.blueprint);
    final discoveryIds = discoveryRuntimeServiceIds(widget.blueprint);
    final invalid = <String>[];
    for (final role in widget.blueprint.architecture.roles) {
      if (widget.serviceId != null && role.id != widget.serviceId) continue;
      try {
        final service = ServiceDesign.read(role);
        if (service != null) {
          services.add(role);
          serviceDesigns[role.id] = service;
        } else if (rpcIds.contains(role.id) || discoveryIds.contains(role.id)) {
          services.add(role);
        }
      } on FormatException {
        invalid.add('“${role.name}”的职责设置不完整，请先在服务职责中修正。');
      }
    }
    final requested = widget.blueprint.architecture.roles
        .where((s) => widget.focusedIssue?.relatedIds.contains(s.id) ?? false)
        .toList();
    final focusedService =
        requested.length == 1 &&
            services.any((s) => s.id == requested.single.id)
        ? requested.single.id
        : null;
    final selected =
        services.where((s) => s.id == _serviceId).firstOrNull ??
        services.where((s) => s.id == focusedService).firstOrNull ??
        services.firstOrNull;
    StartupConfiguration? configuration;
    if (selected != null) {
      final service = serviceDesigns[selected.id];
      if (service != null) {
        final resolved = const ServiceConfigurationResolver().resolve(
          widget.blueprint,
          service,
          offerCallTracing: true,
        );
        configuration = StartupConfiguration({
          for (final entry in resolved.values.entries)
            entry.key: EffectiveRuntimeParameter(
              entry.value.parameter,
              entry.value.value,
              entry.value.source,
              entry.value.sourceChain,
            ),
        }, resolved.diagnostics);
      } else if (discoveryIds.contains(selected.id)) {
        configuration = DiscoveryRuntimeConfiguration.resolve(
          widget.blueprint,
          selected.id,
        ).configuration;
      } else {
        configuration = RpcRuntimeConfiguration.resolve(
          widget.blueprint,
          selected.id,
        ).configuration;
      }
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('服务参数', style: TextStyle(fontSize: 18)),
            const SizedBox(height: 8),
            const Text('默认值可直接使用。展开需要调整的参数，选择整个项目的默认值或当前服务的覆盖值。'),
            const Text('这里只计算设计中的最终值；实际运行是否接通仍需审查与验收。'),
            if (widget.focusedIssue != null && focusedService == null)
              const Text('问题涉及多个服务或服务已失效，无法唯一定位；请先选择并核对服务，原输入保留。'),
            if (widget.focusedIssue != null &&
                focusedService != null &&
                !configuration!.values.keys.any(
                  (p) => widget.focusedIssue!.path == 'configuration.$p',
                ))
              const Text('目标参数已失效或不适用于当前服务，请核对配置字段与来源；原输入保留。'),
            for (final message in invalid)
              Text(
                message,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (selected == null)
              const Text('请先添加服务或本地模块，并选择它负责的功能。')
            else ...[
              const SizedBox(height: 12),
              if (widget.serviceId == null)
                DropdownButtonFormField<String>(
                  key: ValueKey('configuration-service:${selected.id}'),
                  initialValue: selected.id,
                  decoration: const InputDecoration(labelText: '这组参数应用到哪个服务'),
                  items: [
                    for (final service in services)
                      DropdownMenuItem(
                        value: service.id,
                        child: Text(service.name),
                      ),
                  ],
                  onChanged: (value) => setState(() => _serviceId = value),
                ),
              if (configuration!.values.isNotEmpty) ...[
                TextField(
                  key: const ValueKey('service-parameter-search'),
                  decoration: const InputDecoration(
                    labelText: '搜索参数名称或路径',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (value) =>
                      setState(() => _query = value.trim().toLowerCase()),
                ),
                FilterChip(
                  label: const Text('只看已改项'),
                  selected: _changedOnly,
                  onSelected: (v) => setState(() => _changedOnly = v),
                ),
              ],
              for (final diagnostic in configuration.diagnostics)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    diagnostic.explanation,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (configuration.values.values.where(_matches).isEmpty)
                Text(
                  _query.isNotEmpty || _changedOnly
                      ? '没有匹配的参数。'
                      : '当前职责没有这类运行参数。',
                ),
              for (final effective in configuration.values.values.where(
                (p) =>
                    _matches(p) &&
                    (!p.parameter.advanced ||
                        widget.parameterPrefix != null ||
                        _query.isNotEmpty ||
                        _changedOnly),
              ))
                _editor(effective, selected.id, configuration),
              if (widget.parameterPrefix == null &&
                  _query.isEmpty &&
                  !_changedOnly &&
                  configuration.values.values.any((p) => p.parameter.advanced))
                ExpansionTile(
                  key: ValueKey('advanced-runtime:${selected.id}'),
                  title: const Text('连接与资源细节'),
                  subtitle: const Text('默认即可使用；需要调整连接、启动或发布预算时再展开。'),
                  initiallyExpanded:
                      configuration.values.values.any(
                        (p) =>
                            p.parameter.advanced &&
                            focusedService == selected.id &&
                            widget.focusedIssue?.path ==
                                'configuration.${p.parameter.path}',
                      ) ||
                      configuration.diagnostics.any(
                        (d) => configuration!.values.values.any(
                          (p) =>
                              p.parameter.advanced &&
                              d.path == 'configuration.${p.parameter.path}',
                        ),
                      ),
                  children: [
                    for (final effective in configuration.values.values.where(
                      (p) => p.parameter.advanced,
                    ))
                      _editor(effective, selected.id, configuration),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }

  bool _matches(EffectiveRuntimeParameter effective) =>
      (widget.parameterPrefix == null ||
          effective.parameter.path.startsWith(widget.parameterPrefix!)) &&
      (widget.focusedIssue?.path ==
              'configuration.${effective.parameter.path}' ||
          ((!_changedOnly || effective.source != 'catalog.default') &&
              (effective.parameter.label.toLowerCase().contains(_query) ||
                  effective.parameter.path.toLowerCase().contains(_query))));

  Widget _editor(
    EffectiveRuntimeParameter effective,
    String serviceId,
    StartupConfiguration configuration,
  ) => RuntimeParameterEditor(
    key: ValueKey('$serviceId:${effective.parameter.path}'),
    blueprint: widget.blueprint,
    serviceId: serviceId,
    effective: effective,
    reveal:
        widget.focusedIssue?.path ==
            'configuration.${effective.parameter.path}' &&
        widget.blueprint.architecture.roles
                .where((r) => widget.focusedIssue!.relatedIds.contains(r.id))
                .length ==
            1 &&
        widget.focusedIssue!.relatedIds.contains(serviceId),
    inactiveReason:
        effective.parameter.activationPath != null &&
            configuration.values[effective.parameter.activationPath]?.value !=
                true
        ? '仅在“${configuration.values[effective.parameter.activationPath]?.parameter.label ?? '相关能力'}”启用后使用，当前不创建对应资源。'
        : null,
    invalid: configuration.diagnostics.any(
      (d) => d.path == 'configuration.${effective.parameter.path}',
    ),
    onChanged: widget.onChanged,
  );
}
