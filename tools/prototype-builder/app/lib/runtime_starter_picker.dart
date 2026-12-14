import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'local_cache_capacity_editor.dart';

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
      <RuntimeStarter, ({BlueprintDocument draft, String name})>{};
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
  final _capacity = GlobalKey<LocalCacheCapacityEditorState>();
  RuntimeStarter? _starter;
  BlueprintDocument? _draft;
  String? _error;
  bool _leaving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _preview(RuntimeStarter starter) {
    if (_starter == starter) return;
    setState(() {
      _error = null;
      if (_starter case final current?) {
        _previews[current] = (draft: _draft!, name: _name.text);
        if (current == RuntimeStarter.localCaches) {
          _capacityInput = _capacity.currentState?.input;
        }
      }
      _starter = starter;
      final previous = _previews[starter];
      _draft = previous?.draft ?? starter.create(widget.source);
      _name.text = previous?.name ?? _draft!.architecture.roles.first.name;
    });
  }

  Future<void> _apply({bool replace = false}) async {
    if (_leaving) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请输入服务显示名。');
      return;
    }
    _leaving = true;
    try {
      final capacity = _capacity.currentState;
      if (capacity != null && !await capacity.confirmLeave()) return;
      if (!mounted || _draft == null) return;
      final draft = _draft!;
      final role = draft.architecture.roles.first;
      final candidate = role.name == name
          ? draft
          : const ServiceDesignEditing().save(
              draft,
              ServiceDesign.read(role.copyWith(name: name))!,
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
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final example in _featured) _choice(example)],
            ),
            if (draft != null && starter != null) _previewPanel(starter, draft),
            ExpansionTile(
              key: const PageStorageKey('other-runtime-starters'),
              title: const Text('其他可运行起点'),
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
          Text(starter.description),
          const Text('示例预览'),
          if (starter.userData) const Text('参考用户数据使用 v1 蓝图，暂不支持 v2 模块实例。'),
          Text(
            '结构 · ${roles.map((role) => role.name).join(' → ')}'
            ' · ${starter.transports.isEmpty ? '本地执行' : starter.transports.map((value) => value.toUpperCase()).join(' / ')}',
          ),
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
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('example-service-name'),
            controller: _name,
            decoration: InputDecoration(
              labelText: '服务显示名',
              helperText: '采用前可先修改此名称。',
              errorText: _error,
              suffixIcon: IconButton(
                tooltip: '恢复默认服务显示名',
                onPressed: () => setState(() {
                  _name.text = roles.first.name;
                  _error = null;
                }),
                icon: const Icon(Icons.restore),
              ),
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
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
}
