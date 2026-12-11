import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

class ArchitectureBoardReference extends StatefulWidget {
  const ArchitectureBoardReference({super.key, required this.blueprint});

  final BlueprintDocument blueprint;

  @override
  State<ArchitectureBoardReference> createState() =>
      _ArchitectureBoardReferenceState();
}

class _ArchitectureBoardReferenceState
    extends State<ArchitectureBoardReference> {
  final _source = TextEditingController();
  final _mapping = TextEditingController();
  ArchitectureReferenceSource? _parsed;
  ArchitectureReferenceProposal? _proposal;
  String? _error;
  int _revision = 0;
  late final _savedExternalArrows = _readSavedExternalArrows();

  Map<String, ReferenceExternalArrow> _readSavedExternalArrows() {
    final stored = widget.blueprint.extensions[ReferenceMappingProvenance.extensionKey];
    if (stored == null) return const {};
    try {
      return ReferenceMappingProvenance.fromJson(stored).externalArrows;
    } on FormatException {
      return const {};
    }
  }

  @override
  void dispose() {
    _source.dispose();
    _mapping.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final revision = _revision;
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(label: 'Excalidraw', extensions: ['excalidraw', 'json']),
        ],
      );
      if (file == null) return;
      final parsed = await ArchitectureReferenceSource.read(file.path);
      if (!mounted || revision != _revision) return;
      _source.clear();
      _revision++;
      setState(() {
        _parsed = parsed;
        _proposal = null;
        _error = null;
      });
    } on FormatException catch (failure) {
      if (mounted && revision == _revision) {
        setState(() => _error = failure.message);
      }
    } on Object {
      if (mounted && revision == _revision) {
        setState(() => _error = '无法读取所选参考图，请核对文件格式和大小。');
      }
    }
  }

  void _inspect(String text) {
    setState(() {
      _proposal = null;
      _parsed = null;
      _error = null;
      try {
        _parsed = ArchitectureReferenceSource.parse(text);
      } on FormatException catch (failure) {
        _error = failure.message;
      }
    });
  }

  void _preview() {
    final source = _parsed;
    if (source == null) return;
    setState(() {
      _proposal = null;
      _error = null;
      try {
        _proposal = const ArchitectureReferencePlanning().preview(
          widget.blueprint,
          source.reference,
          ReferenceMappingSelection.parse(_mapping.text),
          sourceSha256: source.sha256Digest,
        );
      } on FormatException catch (failure) {
        _error = failure.message;
      }
    });
  }

  Widget _reference(ArchitectureReferenceSource source) {
    final reference = source.reference;
    final bound = reference.arrows.values
        .where(reference.hasExactEndpoints)
        .length;
    final rows = [
      for (final element in reference.elements.values.where(
        (item) => item.canMap,
      ))
        '${element.id} · ${element.type}${element.label == null ? '' : ' · ${element.label}'}',
      for (final arrow in reference.arrows.values)
        '${arrow.id} · ${arrow.startId ?? '未绑定'} → ${arrow.endId ?? '未绑定'}',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '元素 ${reference.elements.length} · 双端绑定 $bound · '
          '待确认 ${reference.arrows.length - bound}',
        ),
        ExpansionTile(
          title: const Text('原始元素与绑定'),
          children: [
            SizedBox(
              height: 190,
              child: ListView.builder(
                itemCount: rows.length,
                itemBuilder: (context, index) => SelectableText(rows[index]),
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('参考图显式映射'),
    content: SizedBox(
      width: 650,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('选择或粘贴 Excalidraw 导出，再将原始 ID 对应到现有对象。'),
            if (_savedExternalArrows.isNotEmpty)
              _externalArrows(_savedExternalArrows, saved: true),
            Row(
              children: [
                TextButton(onPressed: _open, child: const Text('选择参考图文件')),
                TextButton(
                  onPressed: () => _inspect(_source.text),
                  child: const Text('读取元素'),
                ),
              ],
            ),
            TextField(
              key: const ValueKey('board-reference-source'),
              controller: _source,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Excalidraw JSON'),
              onChanged: (_) => setState(() {
                _revision++;
                _parsed = null;
                _proposal = null;
                _error = null;
              }),
            ),
            if (_parsed case final source?) _reference(source),
            TextField(
              key: const ValueKey('board-reference-mapping'),
              controller: _mapping,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: '显式映射 JSON',
                hintText: '{"objects":{"图形ID":"设计对象ID"},"arrows":{}}',
                helperText: '登记已有关系可用 "existingLinkId": "关系ID"。'
                    '两段中介路径可用 "routes"。'
                    '职责外框可用 "roleContainers" 引用已映射的职责图形。'
                    '新建监听关系可用 "ingress": {"kind":"listener"}。'
                    '无连线绑定的图例可用 "legendElements" 登记。'
                    '外部客户端之间的箭头可用 "externalArrows" 登记。',
                helperMaxLines: 5,
              ),
              onChanged: (_) => setState(() {
                _proposal = null;
                _error = null;
              }),
            ),
            if (_error case final error?) Text(error),
            if (_proposal case final proposal?) ...[
              Text(
                '新增 ${proposal.addedObjects.length + proposal.addedRoleContainers.length} 个对象映射 · '
                '${proposal.links.length} 条关系',
              ),
              Text('保留 ${proposal.remainingObjects.length} 个待映射对象'),
              Text('保留 ${proposal.remainingArrows.length} 条待映射箭头'),
              if (proposal.addedExternalArrows.isNotEmpty)
                _externalArrows(proposal.addedExternalArrows, saved: false),
              if (proposal.addedLegendElements.isNotEmpty)
                ExpansionTile(
                  title: Text('登记 ${proposal.addedLegendElements.length} 个图例元素'),
                  children: [
                    for (final id in proposal.addedLegendElements)
                      ListTile(
                        key: ValueKey('board-reference-legend:$id'),
                        title: Text(id),
                      ),
                  ],
                ),
              if (proposal.routeLinks.isNotEmpty)
                ExpansionTile(
                  title: Text('登记 ${proposal.routeLinks.length} 条中介路径'),
                  children: [
                    for (final entry in proposal.routeLinks.entries)
                      ListTile(
                        key: ValueKey('board-reference-route:${entry.key}'),
                        title: Text(entry.key),
                        subtitle: Text(
                          '${proposal.provenance.routes[entry.key]!.join(' → ')}\n'
                          '${entry.value.sourcePortRef} → ${entry.value.viaRef}'
                          ' → ${entry.value.targetPortRef}',
                        ),
                      ),
                  ],
                ),
              ExpansionTile(
                title: const Text('将写入的对象和关系'),
                children: [
                  for (final entry in proposal.addedObjects.entries)
                    Text('${entry.key} → ${entry.value}'),
                  for (final entry in proposal.addedRoleContainers.entries)
                    ListTile(
                      key: ValueKey('board-reference-role-container:${entry.key}'),
                      title: Text('职责外框 ${entry.key}'),
                      subtitle: Text('${entry.value} → ${proposal.provenance.objects[entry.value]}'),
                    ),
                  for (final entry in proposal.links.entries)
                    ListTile(
                      key: ValueKey('board-reference-arrow:${entry.key}'),
                      title: Text('${entry.key} → ${entry.value.object.id}'),
                        subtitle: Text(
                        '${entry.value.sourcePortRef} → '
                        '${entry.value.targetPortRef} · '
                        '${entry.value.interaction.label}'
                        '${proposal.reusedArrows.contains(entry.key) ? ' · 仅登记已有关系' : ''}'
                        '${entry.value.observationBinding == null ? '' : ' · Prometheus HTTP'}'
                        '${entry.value.logExportBinding == null ? '' : ' · ${entry.value.logExportBinding!.label}'}'
                        '${entry.value.logCollectionBinding == null ? '' : ' · ${entry.value.logCollectionBinding!.label}'}'
                        '${entry.value.logStorageBinding == null ? '' : ' · ${entry.value.logStorageBinding!.label}'}'
                        '${entry.value.logArchiveBinding == null ? '' : ' · ${entry.value.logArchiveBinding!.label}'}'
                        '${entry.value.logQueryBinding == null ? '' : ' · ${entry.value.logQueryBinding!.label}'}'
                        '${entry.value.ingressBinding == null ? '' : ' · ${entry.value.ingressBinding!.label}'}'
                        '${entry.value.resourceBinding == null ? '' : ' · ${entry.value.resourceBinding!.label}'}'
                          '${entry.value.postgresqlTable == null ? '' : ' · 表 ${entry.value.postgresqlTable}'}'
                          '${_clickHouseViewPreview(entry.value.clickHouseView)}'
                          '${_nacosCsvPreview(entry.value.nacosCsvSnapshot)}',
                      ),
                    ),
                ],
              ),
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
      OutlinedButton(
        onPressed: _parsed == null ? null : _preview,
        child: const Text('预览参考映射'),
      ),
      FilledButton(
        onPressed: _proposal == null
            ? null
            : () => Navigator.pop(context, _proposal),
        child: const Text('接受参考映射'),
      ),
    ],
  );

  Widget _externalArrows(Map<String, ReferenceExternalArrow> arrows, {required bool saved}) =>
      ExpansionTile(
        title: Text('${saved ? '已登记' : '登记'} ${arrows.length} 条外部关系'),
        children: [
          for (final entry in arrows.entries)
            ListTile(
              key: ValueKey('board-reference-external:${entry.key}'),
              title: Text(entry.key),
              subtitle: Text('${entry.value.sourceRef} '
                  '${entry.value.bidirectional ? '↔' : '→'} ${entry.value.targetRef}'),
            ),
        ],
      );
}

String _clickHouseViewPreview(ClickHouseViewSelection? view) {
  if (view == null) return '';
  return '\n${view.endpoint} · ${view.database}.${view.name}'
      '\n投影 ${view.columns.join('、')} · 等值匹配 ${view.keyColumn} (${view.keyType})'
      '\n至多 ${view.rowLimit} 行 · ${view.timeoutMillis} 毫秒 · ${view.maxInFlight} 个在途查询';
}

String _nacosCsvPreview(NacosCsvSnapshotSelection? config) {
  if (config == null) return '';
  return '\n${config.endpoint} · ${config.namespaceId}/${config.groupName}/${config.dataId}'
      '\n读取期限 ${config.timeoutMillis} 毫秒';
}
