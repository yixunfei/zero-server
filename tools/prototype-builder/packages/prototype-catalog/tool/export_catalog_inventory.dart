import 'dart:io';

import 'package:prototype_catalog/prototype_catalog.dart';

const _verticalSummaries = <String, String>{
  '01': '身份提供者、认证步骤、账号映射、会话、接入网关、票据与准入控制。',
  '02': '大区、逻辑服、频道、世界分片、对局实例、路由、目录、生命周期和迁服合服。',
  '03': '逻辑职责、拓扑组合、状态 owner、协调、扩缩容、部署边界。',
  '04': '服务间调用、事件、同步语义、服务发现、超时治理和服务身份。',
  '05': '每个监听端点独立选择传输、框架、IO 后端、网络面、安全和帧编码。',
  '06': '连接形态、认证绑定、心跳、重连、粘性路由、队列与异常连接处理。',
  '07': '序列化、消息族、同步语义、版本兼容、跨语言生成和错误 envelope。',
  '08': '变更对象、应用时机、分发、失败回滚、审批和审计。',
  '09': '游戏配置来源、表格格式、类型映射、加载、发现、原子发布和读取缓存。',
  '10': '按数据域决定事实来源、存储、访问、分布、缓存、写策略、一致性和恢复。',
  '11': '时钟、任务调度、持久化、分布式执行、并发重叠和失败重试。',
  '12': '执行模型、执行域、key 绑定、线程池、异步回 owner 和资源预算。',
  '13': '身份绑定、防护、玩家生命周期、匹配、经济、玩法状态机和重连。',
  '14': '异常分类、跨边界表达、失败动作、公开信息和稳定错误码。',
  '15': '日志门面、业务/审计事件、上下文、采集出口、可靠性和保留期限。',
  '16': '指标、追踪、健康探针、告警、诊断信息和服务目标。',
  '17': 'GM、BI、支付、平台、Webhook、秘密引用和外部副作用幂等。',
  '18': '默认值、类型/单位、继承来源、覆盖权限、环境作用域和总预算。',
  '19': 'Java 工程容器、构建系统、模块依赖、进程入口、质量门禁和文件所有权。',
  '20': '协议客户端、测试级别、依赖替身、故障注入、性能/确定性和交付证据。',
  '21': '工具项目元数据、资源目录、ID/秘密、部署/恢复和生成生命周期等补充维度。',
  '22': '保留给未来经用户命名的主题；不放置默认候选或占位 provider。',
};

const _references = <String>[
  'docs/prototype/options/catalog-complete.zh-CN.md',
  'docs/prototype/options/composition-rules.zh-CN.md',
  'docs/prototype/options/configuration-dictionary.zh-CN.md',
  'docs/prototype/options/policy-decisions.zh-CN.md',
  'docs/prototype/options/solution-recipes.zh-CN.md',
  'docs/prototype/options/scenarios.zh-CN.md',
  'docs/prototype/options/defaults.zh-CN.md',
  'docs/prototype/options/tool-contracts.zh-CN.md',
];

Future<void> main(List<String> arguments) async {
  if (arguments.length != 1) {
    stderr.writeln('Usage: dart run tool/export_catalog_inventory.dart <path>');
    exitCode = 64;
    return;
  }
  final catalog = builtInCatalog();
  final diagnostics = const CatalogValidator().validate(catalog);
  if (diagnostics.any((diagnostic) => diagnostic.blocking)) {
    throw StateError('Built-in catalog validation failed: $diagnostics');
  }
  final document = _renderInventory(catalog);
  final output = File(arguments.single);
  await output.parent.create(recursive: true);
  await output.writeAsString('$document\n');
}

String _renderInventory(CatalogSnapshot catalog) {
  final buffer = StringBuffer()
    ..writeln('# 服务端原型工具：垂直能力、场景与候选清单')
    ..writeln()
    ..writeln('目录版本：`${catalog.version}`。此清单描述可讨论、可编辑的候选，不代表目标实现已绑定或已经验证。')
    ..writeln()
    ..writeln(
        '全量范围：${catalog.categories.length - 1} 个主题（01–21）+ 第 22 项未命名扩展槽；${catalog.options.length} 个能力选项族；${catalog.recipes.length} 个场景配方；${catalog.scenarios.length} 个核心流程场景；${catalog.verticalCapabilities.length} 项垂直能力；${catalog.configurationFields.length} 个配置字段；${catalog.policies.length} 条策略记录。')
    ..writeln()
    ..writeln(
        '场景配方只写入带目录版本来源的待确认建议。它不会自动选定协议、线程模型、数据库、provider、容量或安全策略。当前引导工具负责保存设计与显示缺口。')
    ..writeln()
    ..writeln('## 选择关系和作用域')
    ..writeln()
    ..writeln('- `S`：同一对象/作用域单选；`M`：同一对象/作用域多选。')
    ..writeln('- `R(S)` / `R(M)`：选项对象可重复创建，每个对象内部单选/多选。')
    ..writeln('- `G`：有序流程或策略图；`V`：类型化值/字段；`D`：由其他决策派生的值。')
    ..writeln(
        '- 作用域缩写沿用来源目录：`P` 项目、`RL` 区服、`RO` 逻辑职责、`DU` 部署、`EP` 端点、`LK` 链路、`DA` 数据域、`TK` 任务、`ENV` 环境。')
    ..writeln('- 组合标签中的实现名称是候选，不构成许可、版本、兼容性或 provider 完成证据。')
    ..writeln()
    ..writeln('## 场景配方（RECIPE-01–22）')
    ..writeln()
    ..writeln('| 配方 | 玩法/运行场景 | 架构候选 | 主要失败、恢复与边界 |')
    ..writeln('| --- | --- | --- | --- |');
  for (final recipe in _sortedRecipes(catalog)) {
    buffer.writeln(
      '| `${recipe.id}` | ${_cell(recipe.scenario)} | ${_cell(recipe.architecture)} | ${_cell(recipe.failureFocus)} |',
    );
  }
  buffer
    ..writeln()
    ..writeln(
        '同一项目可组合多个配方，例如常驻世界 + 回合副本 + 全球区域接入；每个配方只是来源明确的建议。完整逐项组合样例和场景覆盖矩阵见 [`solution-recipes.zh-CN.md`](../../../docs/prototype/options/solution-recipes.zh-CN.md) 与 [`catalog-complete.zh-CN.md`](../../../docs/prototype/options/catalog-complete.zh-CN.md)。')
    ..writeln()
    ..writeln('## 核心流程场景（可组合）')
    ..writeln();
  for (final scenario in _sortedScenarios(catalog)) {
    buffer
      ..writeln('### `${scenario.id}` ${scenario.title}')
      ..writeln()
      ..writeln(scenario.summary)
      ..writeln()
      ..writeln('- **典型流程：** ${scenario.flow.join(' → ')}')
      ..writeln('- **垂直能力：** ${_list(scenario.capabilityIds)}')
      ..writeln('- **配方：** ${_list(scenario.recipeIds)}')
      ..writeln(
          '- **技术主题：** ${scenario.topicNumbers.map((number) => '`$number`').join('、')}')
      ..writeln('- **失败场景：** ${scenario.failureCases.join('；')}')
      ..writeln('- **恢复场景：** ${scenario.recoveryCases.join('；')}')
      ..writeln('- **验收关注：** ${scenario.acceptanceCases.join('；')}')
      ..writeln('- **来源：** `${scenario.source}`')
      ..writeln(
          '- **四维状态：** 设计=`${scenario.status.decision.name}`；工具=`${scenario.status.tool.name}`；实现=`${scenario.status.implementation.name}`；生成验收=`${scenario.status.verification.name}`')
      ..writeln();
  }
  buffer
    ..writeln('## 游戏垂直能力清单')
    ..writeln();
  for (final capability in _sortedCapabilities(catalog)) {
    buffer
      ..writeln('### `${capability.id}` ${capability.title}')
      ..writeln()
      ..writeln(capability.summary)
      ..writeln()
      ..writeln('- **关联配方：** ${_list(capability.recipeIds)}')
      ..writeln(
          '- **覆盖主题：** ${capability.topicNumbers.map((number) => '`$number`').join('、')}')
      ..writeln('- **正常场景：** ${capability.normalCases.join('；')}')
      ..writeln('- **失败场景：** ${capability.failureCases.join('；')}')
      ..writeln('- **恢复场景：** ${capability.recoveryCases.join('；')}')
      ..writeln('- **验收关注：** ${capability.acceptanceCases.join('；')}')
      ..writeln('- **来源：** `${capability.source}`')
      ..writeln(
          '- **四维状态：** 设计=`${capability.status.decision.name}`；工具=`${capability.status.tool.name}`；实现=`${capability.status.implementation.name}`；生成验收=`${capability.status.verification.name}`')
      ..writeln();
  }
  buffer
    ..writeln('## 01–22 垂直能力域与选项族')
    ..writeln();
  for (final category in _sortedCategories(catalog)) {
    buffer
      ..writeln('### ${category.number} ${category.title}')
      ..writeln()
      ..writeln('**垂直能力：** ${_verticalSummaries[category.number]}')
      ..writeln()
      ..writeln(
          '**能力选项族：** ${category.optionIds.length} 个；此主题来自完整设计目录，未实现项继续保留。')
      ..writeln();
    if (category.extensionSlot) {
      buffer
        ..writeln('此项保持未命名和空白，直到用户明确增加主题；不生成空功能模块。')
        ..writeln();
      continue;
    }
    for (final option in _categoryOptions(category, catalog)) {
      _writeOption(buffer, option);
    }
  }
  buffer
    ..writeln('## 四个完整组合样例')
    ..writeln()
    ..writeln(
        '来源文档还给出四套按 01–21 每项逐行对照的方案：离线成长 API、回合房间、实时权威对局、常驻世界 + 副本。逐项映射保留在 [`solution-recipes.zh-CN.md`](../../../docs/prototype/options/solution-recipes.zh-CN.md#四个可审查的完整组合)，未把这四套样例扩展为新的默认配方。')
    ..writeln()
    ..writeln('## 设计资料和规则来源')
    ..writeln();
  for (final reference in _references) {
    buffer.writeln('- [`$reference`](../../../$reference)');
  }
  return buffer.toString().trimRight();
}

void _writeOption(StringBuffer buffer, CatalogOption option) {
  final relation = option.relationSpecification.isEmpty
      ? option.relation.name
      : option.relationSpecification;
  buffer
    ..writeln('#### `${option.id}` · $relation')
    ..writeln()
    ..writeln(
        '- **候选语义：** ${catalogCandidateKindTitle(option.candidateKind)}（`${option.candidateKind.name}`）')
    ..writeln('- **候选选项：** ${option.candidates.map(_cell).join('；')}')
    ..writeln(
        '- **目录原文：** ${_cell(option.candidateSpecification ?? '未声明候选说明')}')
    ..writeln('- **适用场景/限制：** ${_cell(option.scenarioSpecification ?? '待补充')}')
    ..writeln(
        '- **配置字段族：** ${option.configPaths.map((path) => '`$path`').join('、')}')
    ..writeln('- **策略引用：** ${option.policyIds.map((id) => '`$id`').join('、')}')
    ..writeln(
        '- **组合关系：** requires=${_list(option.requires)}；excludes=${_list(option.excludes)}；implies=${_list(option.implies)}')
    ..writeln(
        '- **来源：** `${option.source}`；作用域=`${option.scope.name}`；目标实现=`${option.status.implementation.name}`；生成验收=`${option.status.verification.name}`')
    ..writeln();
}

String _list(List<String> values) =>
    values.isEmpty ? '无目录内显式关系' : values.map((value) => '`$value`').join('、');

String _cell(String value) => value
    .replaceAll('|', r'\|')
    .replaceAll('\r\n', '<br>')
    .replaceAll('\n', '<br>');

List<CatalogCategory> _sortedCategories(CatalogSnapshot catalog) =>
    [...catalog.categories]..sort((a, b) => a.number.compareTo(b.number));

List<CatalogRecipe> _sortedRecipes(CatalogSnapshot catalog) =>
    [...catalog.recipes]..sort((a, b) => a.id.compareTo(b.id));

List<CatalogScenario> _sortedScenarios(CatalogSnapshot catalog) =>
    [...catalog.scenarios]..sort((a, b) => a.id.compareTo(b.id));

List<CatalogVerticalCapability> _sortedCapabilities(CatalogSnapshot catalog) =>
    [...catalog.verticalCapabilities]..sort((a, b) => a.id.compareTo(b.id));

List<CatalogOption> _categoryOptions(
  CatalogCategory category,
  CatalogSnapshot catalog,
) =>
    [
      for (final id in category.optionIds)
        if (catalog.option(id) case final option?) option,
    ];
