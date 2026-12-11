import 'package:flutter/material.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'blueprint_editing.dart';
import 'data_http_boundary_editor.dart';
import 'workbench_appearance.dart';

/// 数据域的“区域数据 / 全局数据”选择与区域覆盖。
///
/// 区域作用域原来只能通过对象属性 JSON 手写，判定又分散在校验器里；这里把
/// 三个必须一起看的事实放到同一张卡片上：作用域、覆盖区域、写区域（全局
/// 数据才有），以及这条数据的写 owner 和所属服务器。控件只写入声明值，真
/// 正判定仍由校验器给出（`REGION-01`..`REGION-03`）：写区域不在覆盖区域、
/// 区域未覆盖全部区域、全局数据没有复制策略都会照常报告。
class DataRegionEditor extends StatelessWidget {
  final ArchitectureBlueprint architecture;
  final ValueChanged<ArchitectureBlueprint> onChanged;

  const DataRegionEditor({
    super.key,
    required this.architecture,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final domains = architecture.dataDomains;
    if (domains.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DataHttpBoundaryEditor(architecture: architecture, onChanged: onChanged),
          Text(
            '数据域区域作用域 · ${domains.length} 个',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          Padding(
            padding: EdgeInsets.only(top: 3, bottom: 6),
            child: Text(
              '区域数据每区自写；全局数据只有一个写区域，其余区域只读副本。'
              '覆盖区域是这份数据出现的区域，写区域必须是其中之一。',
              style: TextStyle(
                fontSize: 10,
                color: context.workbenchColors.onSurfaceVariant,
              ),
            ),
          ),
          for (final domain in domains) _card(context, domain),
        ],
      ),
    );
  }

  Widget _card(BuildContext context, BlueprintObject domain) {
    final scope = domain.attributes['regionScope']?.toString() ?? 'global';
    final global = scope != 'regional';
    final covered = _coveredRegions(domain);
    final known = [for (final region in architecture.regions) region.id];
    final unknown = [
      for (final id in covered)
        if (!known.contains(id)) id,
    ];
    final writeRegion = domain.attributes['writeRegion']?.toString();
    final writeOptions = [
      for (final id in covered)
        if (known.contains(id)) id,
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: context.workbenchColors.surfaceContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      domain.name,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      domain.id,
                      style: TextStyle(
                        fontSize: 9.5,
                        color: context.workbenchColors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 196,
                child: DropdownButtonFormField<String>(
                  initialValue: global ? 'global' : 'regional',
                  isDense: true,
                  decoration: const InputDecoration(
                    labelText: '区域作用域',
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'regional', child: Text('区域数据')),
                    DropdownMenuItem(value: 'global', child: Text('全局数据')),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    _setScope(domain, value);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (known.isEmpty && unknown.isEmpty)
            Text(
              '蓝图里还没有区域对象；先添加区域（realm）再声明覆盖。',
              style: TextStyle(fontSize: 10, color: context.workbenchWarning),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '覆盖区域',
                  style: TextStyle(
                    fontSize: 10,
                    color: context.workbenchColors.onSurfaceVariant,
                  ),
                ),
                for (final id in known)
                  FilterChip(
                    label: Text(id, style: const TextStyle(fontSize: 10)),
                    selected: covered.contains(id),
                    visualDensity: VisualDensity.compact,
                    onSelected: (selected) =>
                        _toggleRegion(domain, id, selected),
                  ),
                for (final id in unknown)
                  FilterChip(
                    label: Text(
                      '$id（未知）',
                      style: const TextStyle(fontSize: 10),
                    ),
                    selected: true,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => _toggleRegion(domain, id, false),
                  ),
              ],
            ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: global
                    ? SizedBox(
                        width: 200,
                        child: DropdownButtonFormField<String>(
                          initialValue: writeOptions.contains(writeRegion)
                              ? writeRegion
                              : null,
                          isDense: true,
                          decoration: const InputDecoration(
                            labelText: '写区域',
                            isDense: true,
                            helperText: '全局数据只有一个写区域',
                          ),
                          hint: const Text(
                            '未选择（REGION-01 会阻断）',
                            style: TextStyle(fontSize: 10),
                          ),
                          items: [
                            for (final id in writeOptions)
                              DropdownMenuItem(
                                value: id,
                                child: Text(
                                  id,
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                          ],
                          onChanged: writeOptions.isEmpty
                              ? null
                              : (value) {
                                  if (value == null) return;
                                  _write(domain, {'writeRegion': value});
                                },
                        ),
                      )
                    : Padding(
                        padding: EdgeInsets.only(top: 10),
                        child: Text(
                          '写区域：每区自写（per-region）',
                          style: TextStyle(
                            fontSize: 10,
                            color: context.workbenchColors.onSurfaceVariant,
                          ),
                        ),
                      ),
              ),
              if (global)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: _InlineTextField(
                      value: domain.attributes['replication']?.toString() ?? '',
                      label: '复制/读取策略',
                      hint: '例如：主区写入+只读副本',
                      onSubmitted: (text) => _write(domain, {
                        'replication': text.trim().isEmpty ? null : text.trim(),
                      }),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _facts(domain),
            style: TextStyle(
              fontSize: 9.5,
              color: context.workbenchColors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  /// 只陈述对象里已有的事实，不推断部署。
  String _facts(BlueprintObject domain) {
    final owner = domain.attributes['ownerRef']?.toString();
    final deployment = domain.attributes['deploymentRef']?.toString();
    final parts = [
      '写 owner：${owner == null || owner.isEmpty ? '未声明' : owner}',
      '所属服务器：${deployment == null || deployment.isEmpty ? '未声明' : deployment}',
    ];
    return parts.join(' · ');
  }

  List<String> _coveredRegions(BlueprintObject domain) {
    final raw = domain.attributes['regions'];
    if (raw is! List) return const [];
    return [for (final value in raw) value.toString()];
  }

  /// 切换作用域：全局数据必须有真实写区域，缺失就留空交给 REGION-01，
  /// 不在这里替用户默认一个写区域；区域数据用 `per-region` 表示每区自写。
  void _setScope(BlueprintObject domain, String scope) {
    final covered = _coveredRegions(domain);
    final known = [for (final region in architecture.regions) region.id];
    final regions = covered.isNotEmpty ? covered : [for (final id in known) id];
    final writeRegion = domain.attributes['writeRegion']?.toString();
    final changes = <String, dynamic>{
      'regionScope': scope,
      'regions': regions,
      if (scope == 'regional')
        'writeRegion': 'per-region'
      else if (writeRegion == null || !known.contains(writeRegion))
        'writeRegion': null,
    };
    _write(domain, changes);
  }

  void _toggleRegion(BlueprintObject domain, String id, bool selected) {
    final covered = _coveredRegions(domain);
    final next = selected
        ? [...covered, if (!covered.contains(id)) id]
        : [
            for (final value in covered)
              if (value != id) value,
          ];
    _write(domain, {'regions': next});
  }

  /// 写入属性：`null` 表示删除该键，其余覆盖原值。
  void _write(BlueprintObject domain, Map<String, dynamic> changes) {
    final attributes = <String, dynamic>{...domain.attributes};
    for (final entry in changes.entries) {
      if (entry.value == null) {
        attributes.remove(entry.key);
      } else {
        attributes[entry.key] = entry.value;
      }
    }
    final updated = [
      for (final item in architecture.dataDomains)
        if (item.id == domain.id)
          item.copyWith(attributes: attributes)
        else
          item,
    ];
    onChanged(
      BlueprintEditing.replaceObjects(
        architecture,
        ArchitectureCollection.dataDomains,
        updated,
      ),
    );
  }
}

/// 只在提交时写回的单行文本：内部保留 controller，外部值变化时同步显示。
class _InlineTextField extends StatefulWidget {
  final String value;
  final String label;
  final String hint;
  final ValueChanged<String> onSubmitted;

  const _InlineTextField({
    required this.value,
    required this.label,
    required this.hint,
    required this.onSubmitted,
  });

  @override
  State<_InlineTextField> createState() => _InlineTextFieldState();
}

class _InlineTextFieldState extends State<_InlineTextField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value,
  );

  @override
  void didUpdateWidget(_InlineTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _controller.text) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    style: const TextStyle(fontSize: 11),
    decoration: InputDecoration(
      labelText: widget.label,
      hintText: widget.hint,
      isDense: true,
      helperText: '回车提交；留空表示未声明',
    ),
    onSubmitted: widget.onSubmitted,
  );
}
