import 'dart:convert';
import 'dart:io';

import 'package:prototype_catalog/prototype_catalog.dart';

/// 目录编号到优先审查模块的线索；不是已经实现或可生成的声明。
const moduleHints = <String, List<String>>{
  '01': ['zero-security', 'zero-player'],
  '02': ['zero-world', 'zero-ownership', 'zero-discovery'],
  '03': ['zero-runtime', 'zero-logic', 'zero-actor', 'zero-room'],
  '04': ['zero-rpc', 'zero-rpc-kafka', 'zero-rpc-discovery'],
  '05': ['zero-net', 'zero-net-kcp', 'zero-runtime-net'],
  '06': ['zero-net', 'zero-security', 'zero-player'],
  '07': ['zero-protocol', 'zero-protocol-json', 'zero-codegen'],
  '08': ['zero-hot-update'],
  '09': ['zero-core', 'zero-hot-update'],
  '10': [
    'zero-data',
    'zero-cache',
    'zero-data-postgresql',
    'zero-data-mongo',
    'zero-data-redis'
  ],
  '11': ['zero-core', 'zero-npc', 'zero-frame-sync'],
  '12': ['zero-core', 'zero-actor', 'zero-runtime-actor'],
  '13': [
    'zero-game',
    'zero-player',
    'zero-room',
    'zero-ranking',
    'zero-scene',
    'zero-aoi',
    'zero-state-sync'
  ],
  '14': ['zero-core'],
  '15': ['zero-log', 'zero-runtime-log'],
  '16': ['zero-monitor', 'zero-runtime-monitor'],
  '17': ['zero-gm', 'zero-gm-rest', 'zero-security'],
  '18': ['zero-core', 'zero-runtime'],
  '19': ['zero-parent', 'zero-bom', 'zero-runtime-bootstrap'],
  '20': ['zero-codegen', 'zero-benchmarks'],
  '21': ['zero-ownership', 'zero-runtime', 'zero-security'],
};

/// 导出候选级待办，保留目录原始 ID 和语义；不修改目录支持状态。
Future<void> main(List<String> arguments) async {
  if (arguments.length != 1) throw ArgumentError('请提供仓库根目录。');
  final root = Directory(arguments.single);
  if (!await File('${root.path}/pom.xml').exists()) {
    throw ArgumentError('目录不是当前仓库根。');
  }
  final catalog = builtInCatalog();
  final rows = <Map<String, Object>>[];
  final summary = StringBuffer('# 仓库实现接入台账\n\n'
      '由 Dart catalog 导出；候选级明细见 `repository-implementation-backlog.json`。'
      '模块仅是待审查线索，存在源码不表示满足契约或已接入。'
      '本轮已建立房间源码闭包；逐项配置、更多 provider 与业务能力继续按批次推进。\n\n'
      '| 编号 | 主题 | 选项族 | 候选数 | 优先审查模块 |\n| --- | --- | --- | --- | --- |\n');
  for (final category in catalog.categories) {
    final options =
        catalog.options.where((option) => option.categoryId == category.id);
    final hints =
        moduleHints[category.number.padLeft(2, '0')] ?? const <String>[];
    final existing = <String>[];
    for (final module in hints) {
      if (await File('${root.path}/$module/pom.xml').exists())
        existing.add(module);
    }
    var count = 0;
    for (final option in options) {
      for (final candidate in option.candidates) {
        count++;
        rows.add({
          'optionId': option.id,
          'candidate': candidate,
          'topicNumber': category.number,
          'title': option.title,
          'candidateKind': option.candidateKind.name,
          'scope': option.scope.name,
          'moduleReviewHints': existing,
          'configurationPaths': option.configPaths,
          'policyIds': option.policyIds,
          'status': 'pending-contract-and-implementation-review',
          'requiredEvidence': [
            'contract',
            'source-binding',
            'effective-configuration',
            'generated-files',
            'isolated-build',
            'positive-and-failure-scenarios'
          ],
        });
      }
    }
    summary.writeln(
        '| ${category.number} | ${category.title} | ${options.length} | $count | ${existing.join('、')} |');
  }
  rows.sort((a, b) => '${a['optionId']}:${a['candidate']}'
      .compareTo('${b['optionId']}:${b['candidate']}'));
  final json = const JsonEncoder.withIndent('  ').convert({
    'schema': 'zero.prototype.repository-implementation-backlog',
    'schemaVersion': '1.0.0',
    'catalogVersion': catalog.version,
    'optionCount': catalog.options.length,
    'candidateCount': rows.length,
    'entries': rows,
  });
  await Directory('${root.path}/docs/planning').create(recursive: true);
  await File(
          '${root.path}/docs/planning/repository-implementation-backlog.json')
      .writeAsString('$json\n');
  await File(
          '${root.path}/docs/planning/repository-implementation-backlog.zh-CN.md')
      .writeAsString(summary.toString());
  stdout.writeln(
      'Exported ${catalog.options.length} options, ${rows.length} candidates.');
}
