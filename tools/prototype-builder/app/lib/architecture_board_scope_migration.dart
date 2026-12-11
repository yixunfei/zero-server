import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';

class ArchitectureBoardScopeMigration extends StatefulWidget {
  const ArchitectureBoardScopeMigration({super.key, required this.plans});

  final List<ScopeMigrationPlan> plans;

  @override
  State<ArchitectureBoardScopeMigration> createState() =>
      _ArchitectureBoardScopeMigrationState();
}

class _ArchitectureBoardScopeMigrationState
    extends State<ArchitectureBoardScopeMigration> {
  final _input = TextEditingController();
  late var _selected = widget.plans.first;
  ScopeMigrationPreview? _preview;
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _check() {
    setState(() {
      _preview = null;
      _error = null;
      try {
        final evidence = ScopeMigrationEvidence.parse(_input.text);
        _preview = _selected.preview(evidence);
      } on FormatException catch (failure) {
        _error = failure.message;
      }
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('作用域迁移预览'),
    content: SizedBox(
      width: 560,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<ScopeMigrationPlan>(
              initialValue: _selected,
              decoration: const InputDecoration(labelText: '迁移意图'),
              items: [
                for (final plan in widget.plans)
                  DropdownMenuItem(value: plan, child: Text(plan.spec.id)),
              ],
              onChanged: (plan) {
                if (plan == null) return;
                setState(() {
                  _selected = plan;
                  _preview = null;
                  _error = null;
                });
              },
            ),
            const SizedBox(height: 8),
            Text(
              '${_selected.source.scope.namespace} → ${_selected.target.scope.namespace}'
              ' · 目标路由 ${_selected.spec.targetRoutingEpoch} → '
              '${_selected.spec.nextTargetRoutingEpoch}',
            ),
            const Text('预览只核对提供的元数据。真实状态和路由不受影响。'),
            TextField(
              key: const ValueKey('scope-migration-checkpoint'),
              controller: _input,
              minLines: 3,
              maxLines: 7,
              decoration: const InputDecoration(labelText: '检查点证据 JSON'),
              onChanged: (_) => setState(() {
                _preview = null;
                _error = null;
              }),
            ),
            if (_error case final error?) Text(error),
            if (_preview case final preview?) ...[
              const SizedBox(height: 10),
              Text(preview.readyForReview ? '可供审查' : '预览阻断'),
              for (final issue in preview.issues)
                Text('${issue.code} · ${issue.path}'),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('关闭'),
      ),
      FilledButton(onPressed: _check, child: const Text('核对检查点')),
    ],
  );
}
