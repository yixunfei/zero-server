import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'architecture_board_model.dart';

class ArchitectureBoardDescription extends StatefulWidget {
  const ArchitectureBoardDescription({
    super.key,
    required this.blueprint,
    this.providerForPort = LoopbackArchitectureDescriptionProvider.new,
  });

  final BlueprintDocument blueprint;
  final ArchitectureDescriptionProvider Function(int) providerForPort;

  @override
  State<ArchitectureBoardDescription> createState() =>
      _ArchitectureBoardDescriptionState();
}

class _ArchitectureBoardDescriptionState
    extends State<ArchitectureBoardDescription> {
  static const _example =
      'runtime online singleProcess\n'
      'service role.entry server 接入服务\n'
      'place role.entry process.main\n'
      'listen role.entry tcp plaintext 0';
  static const _planning = StructuredArchitectureDescription();
  final _input = TextEditingController();
  final _port = TextEditingController();
  ArchitectureDescriptionRequest? _pending;
  ArchitectureDraftProposal? _proposal;
  String? _error;

  @override
  void didUpdateWidget(ArchitectureBoardDescription oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.blueprint, widget.blueprint)) _clear();
  }

  @override
  void dispose() {
    _clear();
    _input.dispose();
    _port.dispose();
    super.dispose();
  }

  void _clear() {
    final pending = _pending;
    _pending = null;
    pending?.cancel();
    _proposal = null;
    _error = null;
  }

  void _preview() {
    setState(() {
      _clear();
      try {
        _proposal = _planning.preview(widget.blueprint, _input.text);
      } on FormatException catch (failure) {
        _error = failure.message;
      }
    });
  }

  Future<void> _assist() async {
    final base = widget.blueprint;
    final source = _input.text;
    setState(_clear);
    ArchitectureDescriptionRequest? request;
    try {
      _planning.validateAssistedInput(base, source);
      final raw = _port.text;
      final port = RegExp(r'^[0-9]{1,5}$').hasMatch(raw)
          ? int.tryParse(raw)
          : null;
      if (port == null || port < 1 || port > 65535) {
        throw const FormatException('本机辅助端口需要 1 至 65535。');
      }
      request = widget.providerForPort(port).submit(source);
      setState(() => _pending = request);
      final response = await request.response;
      if (!mounted || !identical(_pending, request)) return;
      final proposal = _planning.previewSuggested(base, source, response);
      setState(() {
        _pending = null;
        _proposal = proposal;
      });
    } on FormatException catch (failure) {
      _assistFailure(request, failure.message);
    } on Object {
      _assistFailure(request, '本机辅助服务不可用，请核对端口或使用离线预览。');
    }
  }

  void _assistFailure(ArchitectureDescriptionRequest? request, String message) {
    if (!mounted || !identical(_pending, request)) return;
    setState(() {
      _pending = null;
      _error = message;
    });
  }

  String _label(String kind) => switch (kind) {
    'runtime' => '运行边界',
    'service' => '职责',
    'processPlacement' => '进程放置',
    'endpoint' => '监听',
    'call' => '调用',
    'dependency' => '外部资源',
    'operationContract' => '操作契约',
    'messageContract' => '消息契约',
    'port' => '端口',
    'portLink' => '端口关系',
    'requestBinding' => '请求绑定',
    'messageBinding' => '消息绑定',
    _ => kind,
  };

  Widget _changes(BuildContext context, ArchitectureDraftProposal proposal) {
    final next = proposal.previewArchitecture;
    final previous = widget.blueprint.architecture;
    final graph = BoardGraph.project(
      next,
      proposal.diagnostics,
      const BoardLayout.empty(),
    );
    final blocked = proposal.diagnostics
        .where((issue) => issue.blocking)
        .toList();
    final theme = Theme.of(context);
    Widget section(String title, List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
        const SizedBox(height: 6),
        ...children,
      ],
    );
    final sections = [
      section('识别出的对象', [
        if (proposal.changes.isEmpty) const Text('暂未识别。可以插入结构示例，再替换服务名称和端口。'),
        for (final change in proposal.changes) ...[
          Text(
            '第 ${change.line} 行 · ${_label(change.kind)} · ${change.objectId}',
          ),
          if (change.suggestion case final statement?)
            Text('工具建议 · $statement'),
        ],
      ]),
      section('需要确认', [
        if (proposal.questions.isEmpty && blocked.isEmpty)
          const Text('当前没有待确认的问题。'),
        for (final question in proposal.questions)
          Text('第 ${question.line} 行待确认 · ${question.explanation}'),
        for (final issue in blocked)
          Tooltip(
            message: issue.path,
            child: Text(
              issue.explanation,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        for (final assumption in proposal.assumptions)
          Text('第 ${assumption.line} 行默认值 · ${assumption.explanation}'),
      ]),
      section('接受后的架构', [
        Text(
          '服务 ${previous.roles.length} → ${next.roles.length}　进程 ${previous.deployments.length} → ${next.deployments.length}',
        ),
        Text(
          '端口 ${previous.ports.length} → ${next.ports.length}　关系 ${previous.links.length} → ${next.links.length}',
        ),
        for (final node in graph.nodes.take(6))
          Text('${node.name} · ${node.contextLabel}'),
        for (final link in graph.relationships.values.take(6))
          Text(link.direction),
        if (graph.nodes.length > 6 || graph.relationships.length > 6)
          const Text('更多对象可在画板中查看。'),
        if (proposal.questions.isNotEmpty)
          const Text('待确认的原文会保留在需求描述中，不会自动创建对应对象。'),
      ]),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 720) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final section in sections)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: section,
                ),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final section in sections)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: section,
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('从文字预览架构提议'),
    content: SizedBox(
      width: 850,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('填写明确的结构声明，每行一条。其他文字保留为待确认项。'),
            const SizedBox(height: 8),
            const Text(_example),
            const Text(
              '离线模式也支持 runtime offline 和 service role.local local 本地模块。每个设计只选择一个运行边界。',
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.playlist_add),
                onPressed: () => setState(() {
                  _clear();
                  _input.text = [
                    if (_input.text.isNotEmpty) _input.text,
                    _example,
                  ].join('\n');
                }),
                label: const Text('插入结构示例'),
              ),
            ),
            TextField(
              key: const ValueKey('board-description-source'),
              controller: _input,
              minLines: 4,
              maxLines: 8,
              decoration: const InputDecoration(labelText: '架构描述原文'),
              onChanged: (_) => setState(_clear),
            ),
            ExpansionTile(
              title: const Text('本机文字辅助（可选）'),
              children: [
                const Text('只向所选的本机端口发送此处的架构描述。'),
                TextField(
                  key: const ValueKey('board-description-provider-port'),
                  controller: _port,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '本机辅助端口'),
                  onChanged: (_) => setState(_clear),
                ),
                if (_pending == null)
                  OutlinedButton(
                    onPressed: _assist,
                    child: const Text('请求辅助提议'),
                  )
                else
                  TextButton(
                    onPressed: () => setState(_clear),
                    child: const Text('取消辅助请求'),
                  ),
              ],
            ),
            if (_error case final error?) Text(error),
            if (_proposal case final proposal?) ...[
              const SizedBox(height: 10),
              Text(
                '可接受 ${proposal.changes.length} 条结构 · '
                '待确认 ${proposal.questions.length} 行',
              ),
              const SizedBox(height: 12),
              _changes(context, proposal),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      OutlinedButton(onPressed: _preview, child: const Text('预览结构')),
      FilledButton(
        onPressed: _proposal?.canAccept == true
            ? () => Navigator.pop(context, _proposal)
            : null,
        child: const Text('接受结构提议'),
      ),
    ],
  );
}
