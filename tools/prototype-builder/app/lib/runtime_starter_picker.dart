import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'local_cache_capacity_editor.dart';
import 'workbench_input.dart';

/// 从首页预览可运行的架构样例，可在采用前修改常用项。
class RuntimeStarterPicker extends StatefulWidget {
  final BlueprintDocument source;
  final bool hasExistingDesign;
  final void Function(BlueprintDocument draft, {required bool replace}) onApply;

  const RuntimeStarterPicker({
    super.key,
    required this.source,
    required this.hasExistingDesign,
    required this.onApply,
  });

  @override
  State<RuntimeStarterPicker> createState() => _RuntimeStarterPickerState();
}

class _RuntimeStarterPickerState extends State<RuntimeStarterPicker> {
  static const _featured = [
    RuntimeStarter.local,
    RuntimeStarter.custom,
    RuntimeStarter.localCaches,
  ];
  final _previews =
      <
        RuntimeStarter,
        ({
          BlueprintDocument draft,
          String name,
          String worker,
          Set<String> listeners,
        })
      >{};
  String? _capacityInput;
  String? _filter;
  static const _filters = [
    '单进程',
    '多进程',
    'TCP',
    'WebSocket',
    'Kafka',
    'PostgreSQL',
  ];
  bool _matches(RuntimeStarter starter) => switch (_filter) {
    '单进程' => !starter.kafka,
    '多进程' || 'Kafka' => starter.kafka,
    'PostgreSQL' => starter.persistent,
    'TCP' => starter.transports.contains('tcp'),
    'WebSocket' => starter.transports.contains('websocket'),
    _ => true,
  };
  final _name = TextEditingController();
  final _worker = TextEditingController();
  Set<String> _listeners = const {};
  final _capacity = GlobalKey<LocalCacheCapacityEditorState>();
  final _previewHeading = GlobalKey();
  final _entryField = GlobalKey();
  final _workerField = GlobalKey();
  final _transportChoices = GlobalKey();
  RuntimeStarter? _starter;
  BlueprintDocument? _draft;
  String? _error;
  bool _leaving = false;

  @override
  void dispose() {
    _name.dispose();
    _worker.dispose();
    super.dispose();
  }

  void _preview(RuntimeStarter starter) {
    if (_starter == starter) return;
    setState(() {
      _error = null;
      if (_starter case final current?) {
        _previews[current] = (
          draft: _draft!,
          name: _name.text,
          worker: _worker.text,
          listeners: _listeners,
        );
        if (current == RuntimeStarter.localCaches) {
          _capacityInput = _capacity.currentState?.input;
        }
      }
      _starter = starter;
      final previous = _previews[starter];
      _draft = previous?.draft ?? starter.create(widget.source);
      _name.text = previous?.name ?? _draft!.architecture.roles.first.name;
      _worker.text = previous?.worker ?? starter.worker ?? '';
      _listeners = previous?.listeners ?? starter.transports.toSet();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final heading = _previewHeading.currentContext;
      if (heading == null || _starter != starter) return;
      Scrollable.ensureVisible(
        heading,
        duration: const Duration(milliseconds: 170),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    });
  }

  void _showMissing(GlobalKey field, String message) {
    setState(() => _error = message);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = field.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          alignment: .3,
          duration: const Duration(milliseconds: 180),
        );
      }
    });
  }

  Future<void> _apply({bool replace = false}) async {
    if (_leaving) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      _showMissing(_entryField, '请输入服务显示名。');
      return;
    }
    final starter = _starter!;
    if (starter.worker != null && _worker.text.trim().isEmpty) {
      _showMissing(_workerField, '请填写第二个服务的显示名。');
      return;
    }
    if (starter.transports.isNotEmpty && _listeners.isEmpty) {
      _showMissing(_transportChoices, '请至少选择一个入口，或选择本地执行示例。');
      return;
    }
    _leaving = true;
    try {
      final capacity = _capacity.currentState;
      if (capacity != null && !await capacity.confirmLeave()) return;
      if (!mounted || _draft == null) return;
      final candidate = starter.customize(
        _draft!,
        entryName: name,
        workerName: _worker.text,
        listeners: _listeners,
      );
      widget.onApply(candidate, replace: replace);
    } on ProjectGenerationException catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      _leaving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final draft = _draft;
    final starter = _starter;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('快速开局', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              '选一个起点，先调整服务和接入方式，再到画板继续编辑。',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final example in _featured) _choice(example)],
            ),
            if (draft != null && starter != null) _previewPanel(starter, draft),
            ExpansionTile(
              key: const PageStorageKey('other-runtime-starters'),
              title: const Text('其他可运行起点'),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              childrenPadding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                Wrap(
                  spacing: 6,
                  children: [
                    for (final filter in _filters)
                      FilterChip(
                        label: Text(filter),
                        selected: _filter == filter,
                        onSelected: (active) =>
                            setState(() => _filter = active ? filter : null),
                      ),
                  ],
                ),
                for (final group in RuntimeStarterGroup.values)
                  if (RuntimeStarter.values.any(
                    (s) =>
                        s.group == group &&
                        !_featured.contains(s) &&
                        _matches(s),
                  ))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(group.label, style: theme.textTheme.labelLarge),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (final example in RuntimeStarter.values)
                                if (example.group == group &&
                                    !_featured.contains(example) &&
                                    _matches(example))
                                  _choice(example),
                            ],
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _choice(RuntimeStarter example) => ChoiceChip(
    key: ValueKey('runtime-example:${example.name}'),
    label: Text(
      example == RuntimeStarter.custom ? '自定义在线服务（单进程 TCP）' : example.label,
    ),
    selected: _starter == example,
    onSelected: (_) => _preview(example),
  );

  Widget _previewPanel(RuntimeStarter starter, BlueprintDocument draft) {
    final roles = draft.architecture.roles;
    final external = [
      if (starter.kafka) 'Kafka',
      if (starter.persistent) 'PostgreSQL',
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '示例预览',
            key: _previewHeading,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            '当前起点 · ${starter.label}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Text('默认方案 · ${starter.description}'),
          if (starter.userData) const Text('参考用户数据使用 v1 蓝图，暂不支持 v2 模块实例。'),
          _topology(context, starter),
          Text(
            '启动依赖 · ${external.isEmpty ? 'Java 21 / Maven' : 'Java 21 / Maven、${external.join('、')}'}',
          ),
          Text(
            starter.transports.isEmpty
                ? starter == RuntimeStarter.localCaches
                      ? '独立自检 · 运行 LocalCacheProbe 验证容量、隔离与关闭。'
                      : '运行入口 · 完成本地装配，输出 LOCAL_COMPLETE 并关闭。'
                : '运行入口 · 准备外部身份文件，启动后核对 SERVICE_READY 和监听端口。',
          ),
          const SizedBox(height: 18),
          KeyedSubtree(
            key: _entryField,
            child: TextField(
              key: const ValueKey('example-service-name'),
              controller: _name,
              decoration: pendingInput(
                context,
                InputDecoration(
                  labelText: '服务显示名',
                  helperText: starter.worker == null
                      ? '采用前可先修改此名称。'
                      : '负责客户端接入。',
                  suffixIcon: IconButton(
                    tooltip: '恢复默认服务显示名',
                    onPressed: () => setState(() {
                      _name.text = roles.first.name;
                      _error = null;
                    }),
                    icon: const Icon(Icons.restore),
                  ),
                ),
                pending: _name.text.trim().isEmpty,
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
          ),
          if (starter.worker != null) ...[
            const SizedBox(height: 14),
            KeyedSubtree(
              key: _workerField,
              child: TextField(
                key: const ValueKey('example-worker-name'),
                controller: _worker,
                decoration: pendingInput(
                  context,
                  InputDecoration(
                    labelText: '接收服务显示名',
                    suffixIcon: IconButton(
                      tooltip: '恢复默认接收服务显示名',
                      onPressed: () => setState(() {
                        _worker.text = starter.worker!;
                        _error = null;
                      }),
                      icon: const Icon(Icons.restore),
                    ),
                  ),
                  pending: _worker.text.trim().isEmpty,
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
            ),
          ],
          if (starter.transports.isNotEmpty)
            Wrap(
              key: _transportChoices,
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('接入方式'),
                for (final transport in const ['tcp', 'websocket'])
                  FilterChip(
                    key: ValueKey('example-transport:$transport'),
                    label: Text(transport == 'tcp' ? 'TCP' : 'WebSocket'),
                    selected: _listeners.contains(transport),
                    onSelected: (value) => setState(() {
                      _error = null;
                      if (value) {
                        _listeners.add(transport);
                      } else {
                        _listeners.remove(transport);
                      }
                    }),
                  ),
              ],
            ),
          if (_error != null)
            WorkbenchNotice(
              _error!,
              key: const ValueKey('example-error'),
              error: true,
            )
          else if (starter.transports.isNotEmpty && _listeners.isEmpty)
            const WorkbenchNotice('请选择至少一种接入方式。'),
          if (starter == RuntimeStarter.localCaches) ...[
            const SizedBox(height: 12),
            const Text('快速缓存 · 可调容量   /   参考缓存 · 2048 条'),
            LocalCacheCapacityEditor(
              key: _capacity,
              initialInput: _capacityInput,
              blueprint: draft,
              moduleId: RuntimeStarter.fastCacheId,
              exampleDefault: RuntimeStarter.fastCacheDefaultCapacity,
              onChanged: (next) => setState(() => _draft = next),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                key: const ValueKey('use-runtime-example'),
                onPressed: _apply,
                icon: const Icon(Icons.account_tree_outlined),
                label: Text(widget.hasExistingDesign ? '在新草稿中使用示例' : '使用示例'),
              ),
              if (widget.hasExistingDesign)
                TextButton(
                  onPressed: () => _apply(replace: true),
                  child: const Text('替换当前设计'),
                ),
              TextButton(
                onPressed: () => setState(() {
                  _previews.remove(starter);
                  if (starter == RuntimeStarter.localCaches) {
                    _capacityInput = null;
                  }
                  _starter = null;
                  _draft = null;
                  _error = null;
                }),
                child: const Text('取消预览'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _topology(BuildContext context, RuntimeStarter starter) {
    final theme = Theme.of(context);
    final chain = [
      if (starter.transports.isNotEmpty)
        _listeners.isEmpty
            ? '待选入口'
            : [
                if (_listeners.contains('tcp')) 'TCP',
                if (_listeners.contains('websocket')) 'WebSocket',
              ].join(' / '),
      _name.text.trim().isEmpty ? '待填名称' : _name.text.trim(),
      if (starter.kafka) 'Kafka',
      if (starter.worker != null)
        _worker.text.trim().isEmpty ? '待填名称' : _worker.text.trim(),
      if (starter.persistent) 'PostgreSQL',
    ];
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '结构 · ${chain.join(' → ')}',
        key: const ValueKey('example-topology'),
        style: theme.textTheme.titleSmall,
      ),
    );
  }
}
