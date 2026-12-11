import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

Future<BlueprintDocument?> editContainerDeployment(
  BuildContext context,
  BlueprintDocument blueprint,
  ServiceAssemblyPlan assembly, {
  String? resourceId,
}) => showDialog<BlueprintDocument>(
  context: context,
  builder: (context) => _ContainerEditor(blueprint, assembly, resourceId),
);

class _ContainerEditor extends StatefulWidget {
  const _ContainerEditor(this.blueprint, this.assembly, this.resourceId);
  final BlueprintDocument blueprint;
  final ServiceAssemblyPlan assembly;
  final String? resourceId;

  @override
  State<_ContainerEditor> createState() => _ContainerEditorState();
}

class _ContainerEditorState extends State<_ContainerEditor> {
  late final ServiceContainerSettings _initial;
  late final Set<String> _selectedProcesses;
  late final Set<String> _selectedResources;
  late final Map<String, LocalContainerProvider> _resources;
  late final Map<String, ContainerIngress> _ingress;
  late final Map<String, String> _hostPorts;
  final _fields = <String, Map<String, String>>{};
  String? _error;

  @override
  void initState() {
    super.initState();
    try {
      _initial = ServiceContainerSettings.read(widget.blueprint);
    } on FormatException catch (failure) {
      _initial = ServiceContainerSettings();
      _error = failure.message;
    }
    _selectedProcesses = {..._initial.processes};
    _selectedResources = {..._initial.resources.keys};
    _ingress = ServiceContainerSettings.publishable(widget.assembly);
    _hostPorts = {
      for (final entry in _initial.hostIngress.entries)
        entry.key: '${entry.value}',
    };
    _resources = {
      ...ServiceContainerSettings.available(widget.assembly),
      for (final entry in _initial.resources.entries)
        entry.key: entry.value.provider,
    };
  }

  @override
  Widget build(BuildContext context) {
    final roles = {
      for (final object in widget.blueprint.architecture.components)
        object.id: object.name,
    };
    return AlertDialog(
      title: Text(widget.resourceId == null ? '容器产物' : '配置资源部署'),
      content: SizedBox(
        width: 720,
        height: 550,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                children: [
                  if (widget.resourceId == null) ...[
                    Text(
                      '应用进程的 Dockerfile',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    for (final process in widget.assembly.processes.values)
                      CheckboxListTile(
                        key: ValueKey('container-process:${process.id}'),
                        title: Text(process.name),
                        subtitle: Text(
                          '${process.id} · Java 21 · 就绪检查 · SIGTERM 排空',
                        ),
                        value: _selectedProcesses.contains(process.id),
                        onChanged: (checked) =>
                            _toggle(_selectedProcesses, process.id, checked!),
                      ),
                    for (final id in _selectedProcesses.difference(
                      widget.assembly.processes.keys.toSet(),
                    ))
                      CheckboxListTile(
                        title: Text('已经移除的进程 $id'),
                        value: true,
                        onChanged: (_) =>
                            _toggle(_selectedProcesses, id, false),
                      ),
                    if (_ingress.values.any(
                      (item) => _selectedProcesses.contains(item.process),
                    )) ...[
                      const Divider(),
                      Text(
                        '发布应用入口',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const Text('按需发布到主机 127.0.0.1。留空时可在容器内使用原有监听。'),
                      for (final entry in _ingress.entries)
                        if (_selectedProcesses.contains(entry.value.process))
                          TextFormField(
                            key: ValueKey('container-ingress:${entry.key}'),
                            initialValue: _hostPorts[entry.key],
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: '${entry.value.name} · 主机端口',
                              helperText:
                                  '${entry.value.process} · ${entry.value.transport} TLS · 容器端口 ${entry.value.port}',
                            ),
                            onChanged: (value) => setState(() {
                              _hostPorts[entry.key] = value.trim();
                              _error = null;
                            }),
                          ),
                    ],
                    const Divider(),
                    Text(
                      '中间件资源',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                  for (final entry in _resources.entries)
                    if (widget.resourceId == null ||
                        widget.resourceId == entry.key)
                      _resource(
                        entry.key,
                        roles[entry.key] ?? entry.key,
                        entry.value,
                      ),
                  if (widget.resourceId != null &&
                      !_resources.containsKey(widget.resourceId))
                    const Text('请先将此节点绑定到实际使用它的关系或模块，并填写公开地址。'),
                ],
              ),
            ),
            if (_error case final error?)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _save, child: const Text('保存容器选项')),
      ],
    );
  }

  Widget _resource(String id, String name, LocalContainerProvider provider) {
    final selected = _selectedResources.contains(id);
    final values = _fields.putIfAbsent(id, () => _defaults(id, provider));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('$name · $id', style: Theme.of(context).textTheme.titleSmall),
          DropdownButtonFormField<bool>(
            key: ValueKey('container-mode:$id'),
            initialValue: selected,
            decoration: const InputDecoration(labelText: '资源接入方式'),
            items: const [
              DropdownMenuItem(value: false, child: Text('连接已有服务')),
              DropdownMenuItem(value: true, child: Text('生成本地 Compose')),
            ],
            onChanged: (value) => _toggle(_selectedResources, id, value!),
          ),
          if (selected) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _field(id, 'port', '主机起始端口', values),
                _field(id, 'nodes', switch (provider) {
                  LocalContainerProvider.kafka => 'Broker 数',
                  LocalContainerProvider.nacos => 'Nacos 节点数',
                  LocalContainerProvider.redis => 'Redis 分片数',
                }, values),
                if (provider == LocalContainerProvider.kafka) ...[
                  _field(id, 'partitions', '固定主题分区数', values),
                  _field(id, 'replicationFactor', '副本因子', values),
                  _field(id, 'minInSyncReplicas', '最小同步副本数', values),
                ],
                if (provider == LocalContainerProvider.redis)
                  _field(id, 'replicasPerShard', '每分片副本数', values),
              ],
            ),
            const SizedBox(height: 6),
            Text(switch (provider) {
              LocalContainerProvider.kafka =>
                '生成固定版本镜像、有名卷、SASL_SSL 材料入口和固定主题初始化。Broker 数可选 1、3、5。',
              LocalContainerProvider.nacos =>
                '生成单节点或 3、5 节点 Derby/Raft，以及发现和配置各自的材料说明。gRPC 主机端口加 1000。',
              LocalContainerProvider.redis =>
                '单节点发布回环端口。Cluster 使用 3–6 个分片，在 Compose 网络内使用 DNS 和 0 号库。',
            }),
            if (_previewResource(id, provider) case final spec?)
              Text(
                '容器连接 ${spec.containerAddress(id)}${spec.redisCluster ? '' : ' · 主机 ${spec.hostAddress()}'}',
              ),
          ],
        ],
      ),
    );
  }

  Widget _field(
    String id,
    String field,
    String label,
    Map<String, String> values,
  ) => SizedBox(
    width: 180,
    child: TextFormField(
      key: ValueKey('container-field:$id:$field'),
      initialValue: values[field],
      keyboardType: TextInputType.number,
      decoration: InputDecoration(labelText: label),
      onChanged: (value) => setState(() {
        values[field] = value;
        _error = null;
      }),
    ),
  );

  void _toggle(Set<String> selected, String id, bool value) => setState(() {
    if (value) {
      selected.add(id);
    } else {
      selected.remove(id);
    }
    _error = null;
  });

  Map<String, String> _defaults(String id, LocalContainerProvider provider) {
    final resource = _initial.resources[id];
    final selected = widget.assembly;
    final address = switch (provider) {
      LocalContainerProvider.kafka =>
        selected.kafkaBrokers.values
            .where((entry) => entry.id == id)
            .firstOrNull
            ?.bootstrap,
      LocalContainerProvider.nacos =>
        selected.nacosPublications.values
                .where((entry) => entry.nodeRef == id)
                .firstOrNull
                ?.target
                .serverAddr ??
            selected.nacosDirectDirectories.values
                .where((entry) => entry.id == id)
                .firstOrNull
                ?.target
                .serverAddr ??
            selected.csvConfigModules
                .map((module) => module.nacosSource)
                .nonNulls
                .where((source) => source.backend.id == id)
                .map((source) => Uri.parse(source.selection.endpoint).authority)
                .firstOrNull,
      LocalContainerProvider.redis =>
        selected.redisCacheModules
            .where((entry) => entry.backend.id == id)
            .firstOrNull
            ?.endpoint,
    };
    final first = address?.split(',').first;
    final port = first == null ? null : int.tryParse(first.split(':').last);
    return {
      'port': '${resource?.port ?? port ?? provider.defaultPort}',
      'nodes': '${resource?.nodes ?? 1}',
      'partitions': '${resource?.partitions ?? 1}',
      'replicationFactor': '${resource?.replicationFactor ?? 1}',
      'minInSyncReplicas': '${resource?.minInSyncReplicas ?? 1}',
      'replicasPerShard': '${resource?.replicasPerShard ?? 0}',
    };
  }

  LocalContainerResource _parseResource(
    String id,
    LocalContainerProvider provider,
  ) {
    final values = _fields.putIfAbsent(id, () => _defaults(id, provider));
    int parse(String key) =>
        int.tryParse(values[key] ?? '') ??
        (throw FormatException('资源 $id 的参数需要整数。'));
    return LocalContainerResource(
      provider,
      port: parse('port'),
      nodes: parse('nodes'),
      partitions: parse('partitions'),
      replicationFactor: parse('replicationFactor'),
      minInSyncReplicas: parse('minInSyncReplicas'),
      replicasPerShard: parse('replicasPerShard'),
    );
  }

  LocalContainerResource? _previewResource(
    String id,
    LocalContainerProvider provider,
  ) {
    try {
      return _parseResource(id, provider);
    } on FormatException {
      return null;
    }
  }

  void _save() {
    try {
      final chosen = ServiceContainerSettings(
        processes: _selectedProcesses,
        resources: {
          for (final id in _selectedResources)
            id: _parseResource(id, _resources[id]!),
        },
        hostIngress: {
          for (final entry in _hostPorts.entries)
            if (entry.value.isNotEmpty &&
                (widget.resourceId != null ||
                    _selectedProcesses.contains(_ingress[entry.key]?.process)))
              entry.key:
                  int.tryParse(entry.value) ??
                  (throw FormatException('应用入口 ${entry.key} 的主机端口需要整数。')),
        },
      );
      final next = chosen.install(widget.blueprint);
      final failure = ServiceContainerSettings.validate(next, widget.assembly);
      if (failure != null) throw FormatException(failure.explanation);
      Navigator.pop(context, next);
    } on FormatException catch (failure) {
      setState(() => _error = failure.message);
    }
  }
}
