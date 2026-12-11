import 'package:flutter/material.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'blueprint_editing.dart';

/// 工作台阶段；主导航按用户任务推进，目录编辑器仅作为按需详情。
enum WorkflowPhase {
  requirements('需求', '说明要验证的功能'),
  architecture('架构', '决定系统如何组成'),
  runtime('运行', '配置数据与执行'),
  delivery('交付', '支撑、观测与工程'),
  review('审查', '确认能生成什么');

  final String label;
  final String hint;

  const WorkflowPhase(this.label, this.hint);
}

enum StepKind { requirements, reference, catalog, review }

/// 工作台步骤的唯一声明式定义。
///
/// 目录主题、架构对象和界面文案都从这里读取；不再使用按位置索引的
/// `workflowCatalogNumbers` 数组。
class WorkflowStep {
  final String id;
  final String title;
  final String purpose;
  final String guidance;
  final List<String> decisions;
  final IconData icon;
  final WorkflowPhase phase;
  final StepKind kind;
  final List<String> topicNumbers;
  final List<ArchitectureCollectionSpec> collections;

  /// 本阶段可展开的编辑器 ID；详情只复用原编辑器，不拥有另一套准入规则。
  final List<String> detailIds;

  const WorkflowStep({
    required this.id,
    required this.title,
    required this.purpose,
    required this.guidance,
    required this.icon,
    required this.phase,
    required this.kind,
    this.decisions = const [],
    this.topicNumbers = const [],
    this.collections = const [],
    this.detailIds = const [],
  });
}

const workflowDetails = <WorkflowStep>[
  WorkflowStep(
    id: 'requirements',
    title: '项目与需求',
    purpose: '把要验证的玩法、状态和验收说清楚',
    guidance:
        '先用你自己的话描述功能和规则，再为每条功能指定状态负责人和验收场景。'
        '这一步不需要先选择任何技术选项，也不受场景模板限制。',
    decisions: [
      '每个功能做什么、在什么条件下成功或失败。',
      '可变状态由谁拥有，跨状态操作如何发生。',
      '验收覆盖正常、非法输入、重复请求、恢复和结果未知。',
    ],
    icon: Icons.description_outlined,
    phase: WorkflowPhase.requirements,
    kind: StepKind.requirements,
  ),
  WorkflowStep(
    id: 'reference',
    title: '场景参考',
    purpose: '用标准流程检查边界，而不是限制需求',
    guidance:
        '这里只是参考视角：可以把场景模板保存为待审阅建议，也可以完全跳过。'
        '参考不会写入技术选项，也不会替代你在上一页描述的需求。',
    decisions: ['这个玩法最接近哪类标准流程，有哪些常见失败点。', '哪些恢复、结算或幂等视角需要补进验收。'],
    icon: Icons.tune_outlined,
    phase: WorkflowPhase.requirements,
    kind: StepKind.reference,
  ),
  WorkflowStep(
    id: 'identity',
    title: '身份与登录',
    purpose: '决定玩家如何验证身份并进入游戏',
    guidance:
        '身份来源、登录服务、会话存储和接入网关是四个独立问题，可以组合使用；'
        '同一项目也可以同时支持多种身份来源。',
    decisions: [
      '玩家用什么方式验证身份，以及允许多少种身份来源并存。',
      '账号采用单身份还是多身份结构，需要支持哪些账号操作。',
      '会话存在哪里、多久过期、如何撤销。',
      '登录在哪个服务完成，是否需要网关和接入凭据。',
      '同一身份重复登录时保留哪一端。',
    ],
    icon: Icons.badge_outlined,
    phase: WorkflowPhase.architecture,
    kind: StepKind.catalog,
    topicNumbers: ['01'],
  ),
  WorkflowStep(
    id: 'realm',
    title: '区服与区域',
    purpose: '决定世界如何划分、数据如何隔离',
    guidance: '分区不是单一的“大区/小区”选择：世界模型、区域、玩家分线、对局分配和数据隔离可以同时存在。',
    decisions: [
      '世界如何划分：单区、大区、分线、副本或按局分配。',
      '数据在区服之间如何隔离、迁移和合并。',
      '路由、目录与生命周期如何配合。',
    ],
    icon: Icons.public_outlined,
    phase: WorkflowPhase.architecture,
    kind: StepKind.catalog,
    topicNumbers: ['02'],
    collections: [
      ArchitectureCollectionSpec(
        ArchitectureCollection.regions,
        '区服与区域',
        ScopeKind.realm,
      ),
    ],
  ),
  WorkflowStep(
    id: 'roles',
    title: '服务器职责',
    purpose: '决定有哪些逻辑职责，以及谁拥有状态',
    guidance: '职责是可重复的逻辑角色，部署是独立对象。不要把“单进程、Actor、分布式”做成互斥单选。',
    decisions: [
      '需要哪些逻辑职责：网关、认证、玩家、房间、场景等。',
      '每种可变状态由谁拥有，跨职责如何通信。',
      '职责如何组合成进程或服务，如何扩容和协调。',
    ],
    icon: Icons.account_tree_outlined,
    phase: WorkflowPhase.architecture,
    kind: StepKind.catalog,
    topicNumbers: ['03'],
    collections: [
      ArchitectureCollectionSpec(
        ArchitectureCollection.roles,
        '逻辑职责与状态负责人',
        ScopeKind.role,
      ),
    ],
  ),
  WorkflowStep(
    id: 'deployment',
    title: '部署与资源',
    purpose: '把职责落到进程、实例和资源预算',
    guidance: '运行进程承载服务。部署单元描述放置和资源，实例组描述同类副本，运行环境提供预算上限及配置覆盖。',
    decisions: ['有哪些部署单元、实例组和运行环境。', '每个单元的资源预算，以及环境上限。', '哪些默认参数需要覆盖，覆盖是否允许。'],
    icon: Icons.dns_outlined,
    phase: WorkflowPhase.architecture,
    kind: StepKind.catalog,
    topicNumbers: ['21'],
    collections: [
      ArchitectureCollectionSpec(
        ArchitectureCollection.deployments,
        '部署单元',
        ScopeKind.deployment,
      ),
      ArchitectureCollectionSpec(
        ArchitectureCollection.instanceGroups,
        '实例组',
        ScopeKind.instanceGroup,
      ),
      ArchitectureCollectionSpec(
        ArchitectureCollection.environments,
        '运行环境',
        ScopeKind.environment,
      ),
      ArchitectureCollectionSpec(
        ArchitectureCollection.components,
        '通用组件',
        ScopeKind.component,
      ),
    ],
  ),
  WorkflowStep(
    id: 'communication',
    title: '服务器间通信',
    purpose: '决定服务之间如何调用和传递事件',
    guidance: '每条链路可以有不同的调用语义和治理策略；先建立链路对象，再为链路选择实现。',
    decisions: ['使用同步调用、事件、流，还是组合使用。', '每条链路的超时、重试、幂等和失败处理。', '服务发现、治理和服务间安全。'],
    icon: Icons.swap_horiz_outlined,
    phase: WorkflowPhase.architecture,
    kind: StepKind.catalog,
    topicNumbers: ['04'],
    collections: [
      ArchitectureCollectionSpec(
        ArchitectureCollection.links,
        '通信链路',
        ScopeKind.link,
      ),
    ],
  ),
  WorkflowStep(
    id: 'endpoints',
    title: '端点与连接',
    purpose: '决定客户端如何接入，以及连接如何维持',
    guidance: '传输、框架、IO 模型、连接形态和心跳是不同层次的问题，可以分别选择。',
    decisions: ['传输方式、网络框架与 IO 模型。', '连接形态、绑定关系、心跳与重连。', '流量控制、异常连接处理和传输安全。'],
    icon: Icons.lan_outlined,
    phase: WorkflowPhase.architecture,
    kind: StepKind.catalog,
    topicNumbers: ['05', '06'],
    collections: [
      ArchitectureCollectionSpec(
        ArchitectureCollection.endpoints,
        '监听端点',
        ScopeKind.endpoint,
      ),
    ],
  ),
  WorkflowStep(
    id: 'protocol',
    title: '协议与同步',
    purpose: '决定消息格式、同步语义和兼容策略',
    guidance: '编码格式不能替代同步语义：先决定客户端和服务端如何对齐状态，再选择序列化。',
    decisions: ['序列化格式与消息类型。', '同步方式：请求响应、快照、增量或帧同步。', '版本兼容、错误结构和代码生成。'],
    icon: Icons.forum_outlined,
    phase: WorkflowPhase.architecture,
    kind: StepKind.catalog,
    topicNumbers: ['07'],
    collections: [
      ArchitectureCollectionSpec(
        ArchitectureCollection.protocols,
        '协议消息族',
        ScopeKind.link,
      ),
    ],
  ),
  WorkflowStep(
    id: 'configuration',
    title: '配置与热更',
    purpose: '决定配置从哪来、如何发布和回滚',
    guidance: '配置来源、表格式、发布方式和热更范围分开选择；支持热更不代表所有代码都能热更。',
    decisions: ['配置来源、表格式和类型映射。', '加载、变更发现、发布和缓存。', '热更范围、手段、生效时机和失败处理。'],
    icon: Icons.settings_suggest_outlined,
    phase: WorkflowPhase.runtime,
    kind: StepKind.catalog,
    topicNumbers: ['08', '09', '18'],
    collections: [
      ArchitectureCollectionSpec(
        ArchitectureCollection.configSets,
        '配置集',
        ScopeKind.configSet,
      ),
    ],
  ),
  WorkflowStep(
    id: 'data',
    title: '数据与持久化',
    purpose: '决定数据的来源、写入与恢复',
    guidance: '每个数据域可以有自己的存储和一致性方案；先写清事实来源，再讨论缓存。',
    decisions: ['有哪些数据域，各自的事实来源是什么。', '存储、访问方式、分布和缓存。', '写入、一致性、故障处理和恢复。'],
    icon: Icons.storage_outlined,
    phase: WorkflowPhase.runtime,
    kind: StepKind.catalog,
    topicNumbers: ['10'],
    collections: [
      ArchitectureCollectionSpec(
        ArchitectureCollection.dataDomains,
        '数据域与事实来源',
        ScopeKind.dataDomain,
      ),
    ],
  ),
  WorkflowStep(
    id: 'execution',
    title: '执行与任务',
    purpose: '决定代码在哪个线程或执行域运行',
    guidance: '执行域、状态绑定和线程池必须一起看：状态只能在所属执行域内修改，异步结果要回到明确的 owner。',
    decisions: ['执行模型和执行域如何划分。', '玩家、房间、场景等状态绑定到哪里。', '线程池、队列、预算和定时任务如何管理。'],
    icon: Icons.schedule_outlined,
    phase: WorkflowPhase.runtime,
    kind: StepKind.catalog,
    topicNumbers: ['11', '12'],
    collections: [
      ArchitectureCollectionSpec(
        ArchitectureCollection.executionDomains,
        '执行域',
        ScopeKind.executionDomain,
      ),
      ArchitectureCollectionSpec(
        ArchitectureCollection.pools,
        '线程池与资源池',
        ScopeKind.executionDomain,
      ),
      ArchitectureCollectionSpec(
        ArchitectureCollection.tasks,
        '计划任务',
        ScopeKind.task,
      ),
    ],
  ),
  WorkflowStep(
    id: 'business',
    title: '业务支撑',
    purpose: '确认玩法需要的通用业务功能',
    guidance:
        '这些功能按需启用；选择某种玩法不会自动带入所有常见业务功能。'
        '任务对象与执行页共用同一列表。',
    decisions: ['身份、保护、断线恢复需要哪些支撑。', '角色、匹配、经济与玩法状态如何衔接。'],
    icon: Icons.extension_outlined,
    phase: WorkflowPhase.delivery,
    kind: StepKind.catalog,
    topicNumbers: ['13'],
    collections: [
      ArchitectureCollectionSpec(
        ArchitectureCollection.tasks,
        '业务任务与状态流程',
        ScopeKind.task,
      ),
    ],
  ),
  WorkflowStep(
    id: 'observability',
    title: '异常与观测',
    purpose: '决定错误如何表示、记录和告警',
    guidance: '错误分类、日志、指标和健康检查一起构成可观察性；不要用日志替代错误处理。',
    decisions: ['错误如何分类、表示、暴露和编码。', '日志事件、出口、可靠性和保留。', '指标、追踪、健康、告警和诊断。'],
    icon: Icons.monitor_heart_outlined,
    phase: WorkflowPhase.delivery,
    kind: StepKind.catalog,
    topicNumbers: ['14', '15', '16'],
  ),
  WorkflowStep(
    id: 'thirdParty',
    title: '第三方接口',
    purpose: '决定与外部系统交换什么、如何保护',
    guidance: '外部接口涉及凭据、重试和审计，默认应显式声明；未选择时不生成相关接入。',
    decisions: [
      '需要 GM、BI、支付、平台或 Webhook 中的哪些接口。',
      '密钥与证书从哪里来，如何轮换。',
      '重复请求和未知结果如何处理。',
    ],
    icon: Icons.hub_outlined,
    phase: WorkflowPhase.delivery,
    kind: StepKind.catalog,
    topicNumbers: ['17'],
    collections: [
      ArchitectureCollectionSpec(
        ArchitectureCollection.integrations,
        '第三方集成',
        ScopeKind.link,
      ),
    ],
  ),
  WorkflowStep(
    id: 'build',
    title: '构建与来源',
    purpose: '决定工程结构、依赖来源和文件所有权',
    guidance: '构建工具、模块结构、依赖来源和生成文件所有权共同决定工程能否独立构建和继续开发。',
    decisions: [
      '构建工具、模块结构、进程入口与容器。',
      '依赖来源、锁定摘要、许可证和制品。',
      '哪些文件由生成器管理，哪些留给用户。',
    ],
    icon: Icons.inventory_2_outlined,
    phase: WorkflowPhase.delivery,
    kind: StepKind.catalog,
    topicNumbers: ['19'],
    collections: [
      ArchitectureCollectionSpec(
        ArchitectureCollection.environments,
        '构建目标环境',
        ScopeKind.environment,
      ),
    ],
  ),
  WorkflowStep(
    id: 'testing',
    title: '测试与验证',
    purpose: '决定如何验证系统行为符合需求',
    guidance: '测试层级、驱动客户端和故障注入要围绕需求验收组织，而不是只追求覆盖率数字。',
    decisions: ['测试层级、驱动客户端和测试替身。', '故障注入、性能和确定性验证。', '交付前的 smoke、自检和复现材料。'],
    icon: Icons.fact_check_outlined,
    phase: WorkflowPhase.delivery,
    kind: StepKind.catalog,
    topicNumbers: ['20'],
  ),
  WorkflowStep(
    id: 'review',
    title: '组合审查',
    purpose: '看清阻断、缺口和生成结果',
    guidance: '先看还缺什么，再看能生成什么。运行工程只覆盖已确认的功能；其余需求会作为缺口保留，不会被静默删除。',
    decisions: ['哪些阻断必须先处理，哪些缺口可以留到后续批次。', '导出审阅资料包，还是生成可运行的受限工程。'],
    icon: Icons.rule_folder_outlined,
    phase: WorkflowPhase.review,
    kind: StepKind.review,
  ),
];

/// 唯一主路径。细项保留稳定 ID，旧诊断可定位到新阶段内的编辑器。
const workflowSteps = <WorkflowStep>[
  WorkflowStep(
    id: 'requirements',
    title: '需求与运行边界',
    purpose: '选定框架运行方式，让业务代码专注玩法和状态规则',
    guidance: '从可运行起点或空白画板开始。框架按需装配接入、执行、存储和通信，并提供默认配置与业务扩展入口。',
    decisions: ['运行在本地、一个进程还是多个进程。', '哪些服务需要网络入口，哪些数据需要持久化。'],
    icon: Icons.description_outlined,
    phase: WorkflowPhase.requirements,
    kind: StepKind.requirements,
  ),
  WorkflowStep(
    id: 'roles',
    title: '服务职责与状态归属',
    purpose: '说明每个服务做什么、负责哪些状态，以及在哪里运行',
    guidance: '先建立服务及数据负责人；需要拆分进程、多个实例或区域时，再展开部署详情。简单项目不必先设计集群。',
    decisions: ['每项状态只有明确的写入负责人。', '服务职责与进程部署分开描述，单进程可以承载多个职责。'],
    icon: Icons.account_tree_outlined,
    phase: WorkflowPhase.architecture,
    kind: StepKind.catalog,
    topicNumbers: ['02', '03', '10', '21'],
    detailIds: ['roles', 'data', 'deployment', 'realm'],
  ),
  WorkflowStep(
    id: 'capabilities',
    title: '能力与连接',
    purpose: '按需选择功能，并连接客户端和服务之间的调用',
    guidance: '选择需要的能力后再查看身份、端点和通信细节。聊天频道、连接会话、订阅主题和游戏房间是不同对象。',
    decisions: ['哪些在线能力需要独立启用，哪些能力不需要。', '连接通向哪个服务，消息由谁处理，失败后由谁查询结果。'],
    icon: Icons.hub_outlined,
    phase: WorkflowPhase.runtime,
    kind: StepKind.catalog,
    topicNumbers: ['01', '04', '05', '06', '07', '13', '17'],
    detailIds: [
      'business',
      'identity',
      'endpoints',
      'protocol',
      'communication',
      'thirdParty',
      'reference',
    ],
  ),
  WorkflowStep(
    id: 'configuration',
    title: '配置与策略',
    purpose: '审查默认值、必要覆盖和失败行为，再确认来源与验证方式',
    guidance: '普通用法保留合理默认；只为已选能力配置预算和策略。高级执行、观测、来源及测试说明按需展开。',
    decisions: ['最终配置应用到哪个服务或数据域，默认值和覆盖从哪里来。', '资源有界，未知结果可查询；所选策略必须有真实实现。'],
    icon: Icons.settings_suggest_outlined,
    phase: WorkflowPhase.delivery,
    kind: StepKind.catalog,
    topicNumbers: ['08', '09', '11', '12', '14', '15', '16', '18', '19', '20'],
    detailIds: [
      'configuration',
      'execution',
      'observability',
      'build',
      'testing',
    ],
  ),
  WorkflowStep(
    id: 'review',
    title: '审查与生成',
    purpose: '处理剩余问题并确认实际生成、运行和扩展的边界',
    guidance: '根据同一蓝图重新计算准入与计划。可定位问题、返回修改和再审查；资料包、源码生成和实际运行验收分别说明。',
    decisions: ['还有哪些问题需要修正，哪些功能已经接通。', '生成后的资源、来源、用户扩展和再生成保护是否完整。'],
    icon: Icons.rule_folder_outlined,
    phase: WorkflowPhase.review,
    kind: StepKind.review,
  ),
];

WorkflowStep? workflowDetailOrNull(String id) {
  for (final detail in workflowDetails) {
    if (detail.id == id) return detail;
  }
  return null;
}

WorkflowStep? workflowStepOrNull(String id) {
  for (final step in workflowSteps) {
    if (step.id == id) return step;
  }
  return workflowDetailOrNull(id);
}

WorkflowStep workflowStepById(String id) =>
    workflowStepOrNull(id) ?? workflowSteps.first;

int workflowStepIndex(String id) => workflowSteps.indexWhere(
  (step) => step.id == id || step.detailIds.contains(id),
);

/// 主题编号到步骤的映射；用于检查目录是否可达。
Map<String, List<String>> topicToStepIds() {
  final result = <String, List<String>>{};
  for (final step in workflowSteps) {
    for (final number in step.topicNumbers) {
      result.putIfAbsent(number, () => <String>[]).add(step.id);
    }
  }
  return result;
}

/// 主题所属的详情；诊断可打开具体编辑器，导航仍只显示五个阶段。
String? stepIdForTopic(String number) {
  for (final step in workflowDetails) {
    if (step.topicNumbers.contains(number)) return step.id;
  }
  return null;
}
