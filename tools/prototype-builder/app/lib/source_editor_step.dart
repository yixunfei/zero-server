import 'package:flutter/material.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'terminology.dart';
import 'workbench_appearance.dart';

class SourceEditor extends StatelessWidget {
  final List<ArtifactSource> artifacts;
  final List<RepositorySpec> repositories;
  final ValueChanged<List<ArtifactSource>> onArtifactsChanged;
  final ValueChanged<List<RepositorySpec>> onRepositoriesChanged;

  const SourceEditor({
    super.key,
    required this.artifacts,
    required this.repositories,
    required this.onArtifactsChanged,
    required this.onRepositoriesChanged,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [..._artifactSection(context), ..._repositorySection(context)],
  );

  List<Widget> _artifactSection(BuildContext context) => [
    const Divider(height: 32),
    Row(
      children: [
        const Expanded(
          child: Text(
            '模块与制品来源',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
          ),
        ),
        OutlinedButton.icon(
          onPressed: () => _editArtifact(context),
          icon: const Icon(Icons.add, size: 17),
          label: const Text('添加来源'),
        ),
      ],
    ),
    const SizedBox(height: 6),
    Text(
      '来源描述版本、地址、摘要、许可证和凭据引用；工具不会下载、发布或保存凭据值。'
      '摘要和 ref 用于核对依赖来源并重复解析。',
      style: TextStyle(
        color: context.workbenchColors.onSurfaceVariant,
        fontSize: 12,
        height: 1.45,
      ),
    ),
    const SizedBox(height: 12),
    if (artifacts.isEmpty)
      Text(
        '还没有声明模块或制品来源。',
        style: TextStyle(
          color: context.workbenchColors.onSurfaceVariant,
          fontSize: 11,
        ),
      ),
    for (var index = 0; index < artifacts.length; index++)
      _artifactTile(context, index, artifacts[index]),
  ];

  List<Widget> _repositorySection(BuildContext context) => [
    const Divider(height: 30),
    Row(
      children: [
        const Expanded(
          child: Text(
            'Maven 仓库',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        IconButton(
          tooltip: '添加 Maven 仓库',
          onPressed: () => _editRepository(context),
          icon: const Icon(Icons.add_circle_outline),
        ),
      ],
    ),
    if (repositories.isEmpty)
      Text(
        '还没有配置 Maven 仓库；未声明时只使用输出工程自己的默认仓库。',
        style: TextStyle(
          color: context.workbenchColors.onSurfaceVariant,
          fontSize: 11,
        ),
      ),
    for (var index = 0; index < repositories.length; index++)
      _repositoryTile(index, repositories[index]),
  ];

  Widget _artifactTile(
    BuildContext context,
    int index,
    ArtifactSource source,
  ) => Container(
    margin: const EdgeInsets.only(bottom: 7),
    decoration: BoxDecoration(
      color: context.workbenchColors.surfaceContainer,
      borderRadius: BorderRadius.circular(5),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: ListTile(
        dense: true,
        title: Text(source.id),
        subtitle: Text(
          '${sourceKindLabel(source.kind)} · ${source.version} · '
          '${source.digest.isEmpty ? '摘要待补' : source.digest} · ${source.license}',
          style: const TextStyle(fontSize: 10),
        ),
        trailing: Wrap(
          children: [
            IconButton(
              tooltip: '编辑来源',
              onPressed: () =>
                  _editArtifact(context, index: index, initial: source),
              icon: const Icon(Icons.edit_outlined, size: 17),
            ),
            IconButton(
              tooltip: '删除来源',
              onPressed: () {
                final next = [...artifacts]..removeAt(index);
                onArtifactsChanged(next);
              },
              icon: const Icon(Icons.delete_outline, size: 17),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _repositoryTile(int index, RepositorySpec repository) => ListTile(
    dense: true,
    title: Text(repository.id),
    subtitle: Text(repository.url, style: const TextStyle(fontSize: 11)),
    trailing: IconButton(
      tooltip: '删除仓库',
      onPressed: () {
        final next = [...repositories]..removeAt(index);
        onRepositoriesChanged(next);
      },
      icon: const Icon(Icons.delete_outline, size: 17),
    ),
  );

  Future<void> _editArtifact(
    BuildContext context, {
    int? index,
    ArtifactSource? initial,
  }) async {
    final source = await showDialog<ArtifactSource>(
      context: context,
      builder: (_) => _ArtifactDialog(initial: initial),
    );
    if (source == null) return;
    final next = [...artifacts];
    if (index == null) {
      next.add(source);
    } else {
      next[index] = source;
    }
    next.sort((a, b) => a.id.compareTo(b.id));
    onArtifactsChanged(next);
  }

  Future<void> _editRepository(BuildContext context) async {
    final repository = await showDialog<RepositorySpec>(
      context: context,
      builder: (_) => const _RepositoryDialog(),
    );
    if (repository == null) return;
    onRepositoriesChanged(
      [...repositories, repository]..sort((a, b) => a.id.compareTo(b.id)),
    );
  }
}

class _ArtifactDialog extends StatefulWidget {
  final ArtifactSource? initial;

  const _ArtifactDialog({required this.initial});

  @override
  State<_ArtifactDialog> createState() => _ArtifactDialogState();
}

class _ArtifactDialogState extends State<_ArtifactDialog> {
  late final TextEditingController _id;
  late final TextEditingController _version;
  late final TextEditingController _digest;
  late final TextEditingController _license;
  late final TextEditingController _relativeRoot;
  late final TextEditingController _url;
  late final TextEditingController _ref;
  late final TextEditingController _repository;
  late final TextEditingController _credentialRef;
  late SourceKind _kind;
  String? _error;

  @override
  void initState() {
    super.initState();
    final source = widget.initial;
    _id = TextEditingController(text: source?.id ?? '');
    _version = TextEditingController(text: source?.version ?? '');
    _digest = TextEditingController(text: source?.digest ?? '');
    _license = TextEditingController(text: source?.license ?? 'unknown');
    _relativeRoot = TextEditingController(text: source?.relativeRoot ?? '');
    _url = TextEditingController(text: source?.url ?? '');
    _ref = TextEditingController(text: source?.ref ?? '');
    _repository = TextEditingController(text: source?.repositoryId ?? '');
    _credentialRef = TextEditingController(text: source?.credentialRef ?? '');
    _kind = source?.kind ?? SourceKind.local;
  }

  @override
  void dispose() {
    _id.dispose();
    _version.dispose();
    _digest.dispose();
    _license.dispose();
    _relativeRoot.dispose();
    _url.dispose();
    _ref.dispose();
    _repository.dispose();
    _credentialRef.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.initial == null
          ? '添加 artifact/module 来源'
          : '编辑 artifact/module 来源',
    ),
    content: SizedBox(
      width: 540,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ..._identityFields(),
            ..._sourceSpecificFields(),
            if (_error != null) _errorMessage(),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _save, child: const Text('保存来源')),
    ],
  );

  List<Widget> _identityFields() => [
    DropdownButtonFormField<SourceKind>(
      initialValue: _kind,
      decoration: const InputDecoration(labelText: '来源类型'),
      items: SourceKind.values
          .map(
            (value) => DropdownMenuItem(
              value: value,
              child: Text(sourceKindLabel(value)),
            ),
          )
          .toList(),
      onChanged: (value) => setState(() => _kind = value ?? _kind),
    ),
    TextField(
      controller: _id,
      decoration: const InputDecoration(labelText: '制品或模块 ID'),
    ),
    TextField(
      controller: _version,
      decoration: const InputDecoration(
        labelText: '版本、tag 或 commit',
        helperText: '必须是可复现的固定版本；不要填写 latest。',
      ),
    ),
    TextField(
      controller: _digest,
      decoration: const InputDecoration(
        labelText: '内容摘要',
        helperText: '例如 sha256:…；缺少摘要会被判为不可复现。',
      ),
    ),
    TextField(
      controller: _license,
      decoration: const InputDecoration(labelText: '许可证'),
    ),
  ];

  List<Widget> _sourceSpecificFields() => [
    if (_kind == SourceKind.local)
      TextField(
        controller: _relativeRoot,
        decoration: const InputDecoration(
          labelText: '仓库内相对根目录',
          helperText: '必须使用相对路径；本机绝对路径会被拒绝。',
        ),
      ),
    if (_kind == SourceKind.github) ...[
      TextField(
        controller: _url,
        decoration: const InputDecoration(labelText: 'GitHub 仓库 HTTPS URL'),
      ),
      TextField(
        controller: _ref,
        decoration: const InputDecoration(labelText: 'commit SHA 或受控 ref'),
      ),
    ],
    if (_kind == SourceKind.maven) ...[
      TextField(
        controller: _repository,
        decoration: const InputDecoration(labelText: 'Maven 仓库 ID'),
      ),
      TextField(
        controller: _credentialRef,
        decoration: const InputDecoration(
          labelText: '凭据引用（可选）',
          helperText: '只填写引用名，不填写密钥本身。',
        ),
      ),
    ],
  ];

  Widget _errorMessage() => Align(
    alignment: Alignment.centerLeft,
    child: Text(_error!, style: TextStyle(color: context.workbenchWarning)),
  );

  void _save() {
    final id = _id.text.trim();
    final version = _version.text.trim();
    if (id.isEmpty || version.isEmpty) {
      setState(() => _error = '来源 ID 和版本为必填项。');
      return;
    }
    final relativeRoot = _relativeRoot.text.trim();
    if (_kind == SourceKind.local && _isAbsolutePath(relativeRoot)) {
      setState(() => _error = 'local 来源必须使用仓库内相对路径。');
      return;
    }
    final url = _url.text.trim();
    if (_kind == SourceKind.github && !url.startsWith('https://github.com/')) {
      setState(() => _error = 'GitHub 来源必须使用 github.com HTTPS 地址。');
      return;
    }
    Navigator.pop(
      context,
      ArtifactSource(
        kind: _kind,
        id: id,
        version: version,
        digest: _digest.text.trim(),
        license: _license.text.trim().isEmpty
            ? 'unknown'
            : _license.text.trim(),
        relativeRoot: _kind == SourceKind.local ? relativeRoot : null,
        url: _kind == SourceKind.github ? url : null,
        ref: _kind == SourceKind.github ? _ref.text.trim() : null,
        repositoryId: _kind == SourceKind.maven
            ? _repository.text.trim()
            : null,
        credentialRef:
            _kind == SourceKind.maven && _credentialRef.text.trim().isNotEmpty
            ? _credentialRef.text.trim()
            : null,
      ),
    );
  }

  bool _isAbsolutePath(String value) =>
      RegExp(r'^(?:[A-Za-z]:[\\/]|[\\/])').hasMatch(value);
}

class _RepositoryDialog extends StatefulWidget {
  const _RepositoryDialog();

  @override
  State<_RepositoryDialog> createState() => _RepositoryDialogState();
}

class _RepositoryDialogState extends State<_RepositoryDialog> {
  final _id = TextEditingController();
  final _url = TextEditingController();
  final _credentialRef = TextEditingController();
  final _scopes = TextEditingController(text: 'compile,runtime');
  bool _snapshots = false;
  String? _error;

  @override
  void dispose() {
    _id.dispose();
    _url.dispose();
    _credentialRef.dispose();
    _scopes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('添加 Maven 仓库'),
    content: SizedBox(
      width: 480,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _id,
            decoration: const InputDecoration(labelText: '仓库 ID'),
          ),
          TextField(
            controller: _url,
            decoration: const InputDecoration(labelText: 'HTTPS URL'),
          ),
          TextField(
            controller: _credentialRef,
            decoration: const InputDecoration(labelText: '凭据引用（可选）'),
          ),
          TextField(
            controller: _scopes,
            decoration: const InputDecoration(labelText: '允许 scope（逗号分隔）'),
          ),
          SwitchListTile(
            value: _snapshots,
            onChanged: (value) => setState(() => _snapshots = value),
            title: const Text('允许 snapshots'),
          ),
          if (_error != null)
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _error!,
                style: TextStyle(color: context.workbenchWarning),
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
      FilledButton(onPressed: _save, child: const Text('保存仓库')),
    ],
  );

  void _save() {
    final id = _id.text.trim();
    final url = _url.text.trim();
    if (id.isEmpty || !url.startsWith('https://')) {
      setState(() => _error = 'repository ID 必填，仓库地址必须是 HTTPS。');
      return;
    }
    Navigator.pop(
      context,
      RepositorySpec(
        id: id,
        url: url,
        snapshots: _snapshots,
        credentialRef: _credentialRef.text.trim().isEmpty
            ? null
            : _credentialRef.text.trim(),
        allowedScopes: _scopes.text
            .split(',')
            .map((value) => value.trim())
            .where((value) => value.isNotEmpty)
            .toList(),
      ),
    );
  }
}
