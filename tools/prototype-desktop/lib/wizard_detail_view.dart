import 'package:flutter/material.dart';

/// Stateless schema detail shared by options and the plan.
class WizardDetailView extends StatelessWidget {
  final Map<String, dynamic>? detail;
  final String? gap;
  const WizardDetailView(this.detail, {this.gap, super.key});
  @override
  Widget build(BuildContext context) =>
      _DetailRenderer(context)._detailView(detail, gap: gap);
}

class _DetailRenderer {
  final BuildContext context;
  _DetailRenderer(this.context);
  Widget _detailView(Map<String, dynamic>? detail, {String? gap}) {
    if (detail == null && (gap == null || gap.isEmpty)) {
      return const SizedBox.shrink();
    }
    final data = detail ?? const <String, dynamic>{};
    final configuration =
        (data['configuration'] as List<dynamic>? ?? const []).cast<String>();
    final dependencies =
        (data['dependencies'] as List<dynamic>? ?? const []).cast<String>();
    final external =
        (data['externalServices'] as List<dynamic>? ?? const []).cast<String>();
    final notes = (data['notes'] as List<dynamic>? ?? const []).cast<String>();
    final specs = (data['configurationSpecs'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    final dependencySpecs =
        (data['dependencySpecs'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>();
    final variants = (data['variants'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if ((data['implementation'] as String? ?? '').isNotEmpty)
        Text(data['implementation'] as String),
      if (gap != null && gap.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('缺口：$gap',
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
      if (configuration.isNotEmpty && specs.isEmpty)
        _detailList('配置键', configuration),
      if (dependencies.isNotEmpty && dependencySpecs.isEmpty)
        _detailList('依赖模块', dependencies),
      if (external.isNotEmpty) _detailList('外部服务', external),
      if (notes.isNotEmpty) _detailList('实现边界', notes),
      if (variants.isNotEmpty) _variantTable(variants),
      if (specs.isNotEmpty) _configurationDraft(specs),
      if (dependencySpecs.isNotEmpty) _dependencyTable(dependencySpecs),
    ]);
  }

  Widget _configurationDraft(List<Map<String, dynamic>> specs) => _flatSection(
        '按需配置草案',
        Column(children: specs.map(_configurationField).toList()),
      );

  Widget _configurationField(Map<String, dynamic> spec) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
            border: Border(
                bottom: BorderSide(color: Theme.of(context).dividerColor))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(spec['label'] as String? ?? '',
              style: const TextStyle(fontWeight: FontWeight.w600)),
          SelectableText(spec['key'] as String? ?? '',
              style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.primary)),
          const SizedBox(height: 6),
          Text(
              '${spec['type'] ?? ''} · ${spec['required'] == true ? '必填' : '可选'}'
              '${spec['sensitive'] == true ? ' · 敏感' : ''} · 默认：${_value(spec, 'defaultValue')}',
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 10),
          LayoutBuilder(builder: (context, bounds) {
            final width = bounds.maxWidth >= 600
                ? (bounds.maxWidth - 16) / 2
                : bounds.maxWidth;
            return Wrap(spacing: 16, runSpacing: 8, children: [
              _environmentValue(
                  '开发环境', _value(spec, 'developmentValue'), width),
              _environmentValue('生产环境', _value(spec, 'productionValue'), width),
            ]);
          }),
          const SizedBox(height: 8),
          Text('${spec['scope'] ?? ''} · ${spec['description'] ?? ''}',
              style: Theme.of(context).textTheme.bodySmall),
        ]),
      );

  Widget _environmentValue(String label, String value, double width) =>
      SizedBox(
        width: width,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: Theme.of(context).textTheme.labelSmall),
          SelectableText(value, style: const TextStyle(fontSize: 13)),
        ]),
      );

  String _value(Map<String, dynamic> spec, String key) {
    final value = spec[key] as String? ?? '';
    if (value.isEmpty) return '未设置';
    if (spec['sensitive'] == true && !value.startsWith(r'${')) {
      return '••••（敏感）';
    }
    return value;
  }

  Widget _dependencyTable(List<Map<String, dynamic>> specs) => _flatSection(
        '相关依赖',
        Column(
            children: specs
                .map((spec) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                          spec['required'] == true
                              ? Icons.link
                              : Icons.link_outlined,
                          size: 18),
                      title: Text(spec['label'] as String? ??
                          spec['id'] as String? ??
                          ''),
                      subtitle: Text(
                          '${spec['kind'] ?? ''} · ${spec['required'] == true ? '必需' : '可选'}\n${(spec['configurationKeys'] as List<dynamic>? ?? const []).join(', ')}\n${spec['description'] ?? ''}'),
                    ))
                .toList()),
      );

  Widget _variantTable(List<Map<String, dynamic>> variants) => _flatSection(
        '实现范围与方式',
        Column(
            children: variants
                .map((variant) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: wizardStatusBadge(
                          variant['status'] as String? ?? 'UNKNOWN'),
                      title: Text(
                          '${variant['label'] ?? variant['id']} · ${variant['scope'] ?? ''}'),
                      subtitle: Text(
                          '${variant['implementation'] ?? ''}\n${variant['gap'] ?? ''}'),
                    ))
                .toList()),
      );

  Widget _flatSection(String title, Widget child) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          child,
        ]),
      );

  Widget _detailList(String label, List<String> values) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            Text('$label：',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            ...values.map((value) => Chip(label: Text(value))),
          ],
        ),
      );
}

Widget wizardStatusBadge(String value) {
  final (label, color) = switch (value) {
    'IMPLEMENTED' => ('已实现', const Color(0xff237866)),
    'LIMITED' => ('有限支持', const Color(0xff8b6626)),
    'PROTOTYPE' => ('原型', const Color(0xff386ba2)),
    'PLANNED' => ('待实现', const Color(0xff9b5260)),
    'UNAVAILABLE' => ('不可生成', const Color(0xffa43e48)),
    _ => (value, const Color(0xff657181)),
  };
  return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      color: color.withValues(alpha: .09),
      child: Text(label,
          style: TextStyle(
              color: color, fontSize: 11, fontWeight: FontWeight.w600)));
}
