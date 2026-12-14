import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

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

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('从文字预览架构提议'),
    content: SizedBox(
      width: 610,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('填写明确的结构声明，每行一条。其他文字保留为待确认项。'),
            const SizedBox(height: 8),
            const Text(_example),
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
              for (final change in proposal.changes) ...[
                Text(
                  '第 ${change.line} 行 · ${_label(change.kind)} · ${change.objectId}',
                ),
                if (change.suggestion case final statement?)
                  Text('工具建议 · $statement'),
              ],
              for (final assumption in proposal.assumptions)
                Text('第 ${assumption.line} 行默认值 · ${assumption.explanation}'),
              for (final question in proposal.questions)
                Text('第 ${question.line} 行待确认 · ${question.explanation}'),
              for (final issue in proposal.diagnostics.where(
                (item) => item.blocking,
              ))
                Text('${issue.path} · ${issue.explanation}'),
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
