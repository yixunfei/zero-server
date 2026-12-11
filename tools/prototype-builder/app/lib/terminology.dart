import 'package:prototype_domain/prototype_domain.dart';

/// 界面统一术语。
///
/// 规则只在这一处把领域枚举翻译成用户语言；页面不再直接显示
/// `single`、`project`、`absent` 这类内部标识。

String serviceModuleLabels(BlueprintDocument blueprint, String ownerId) =>
    blueprint.architecture.moduleInstances
        .where((module) => module.ownerRef == ownerId)
        .map(
          (module) => module.isPlanningOnly ? '${module.name}（规划）' : module.name,
        )
        .join('、');

String relationLabel(SelectionRelation relation) => switch (relation) {
  SelectionRelation.single => '单选',
  SelectionRelation.multi => '多选',
  SelectionRelation.repeatSingle => '按对象单选',
  SelectionRelation.repeatMulti => '按对象多选',
  SelectionRelation.graph => '流程 / 策略关系',
  SelectionRelation.value => '数值或引用',
  SelectionRelation.derived => '派生值',
};

String relationHint(SelectionRelation relation) => switch (relation) {
  SelectionRelation.single => '同一作用域只能选一个候选。',
  SelectionRelation.multi => '可以同时选择多个候选。',
  SelectionRelation.repeatSingle => '每个作用对象各选一个候选。',
  SelectionRelation.repeatMulti => '每个作用对象可以选多个候选。',
  SelectionRelation.graph => '按顺序、分支、依赖或策略关系表达，不是无约束多选。',
  SelectionRelation.value => '填写数值、文本或引用，而不是选择实现。',
  SelectionRelation.derived => '由其他选择推导，通常只查看或有限覆盖。',
};

String scopeLabel(ScopeKind scope) => switch (scope) {
  ScopeKind.project => '整个项目',
  ScopeKind.realm => '区服',
  ScopeKind.role => '逻辑职责',
  ScopeKind.deployment => '部署单元',
  ScopeKind.instanceGroup => '实例组',
  ScopeKind.endpoint => '端点',
  ScopeKind.link => '通信链路',
  ScopeKind.dataDomain => '数据域',
  ScopeKind.configSet => '配置集',
  ScopeKind.executionDomain => '执行域',
  ScopeKind.task => '任务',
  ScopeKind.environment => '运行环境',
  ScopeKind.placement => '角色放置',
  ScopeKind.message => '消息契约',
  ScopeKind.component => '通用组件',
};

String scopeObjectLabel(ScopeKind scope) => switch (scope) {
  ScopeKind.project => '项目',
  ScopeKind.realm => '区服或区域',
  ScopeKind.role => '逻辑职责',
  ScopeKind.deployment => '部署单元',
  ScopeKind.instanceGroup => '实例组',
  ScopeKind.endpoint => '监听端点',
  ScopeKind.link => '通信链路',
  ScopeKind.dataDomain => '数据域',
  ScopeKind.configSet => '配置集',
  ScopeKind.executionDomain => '执行域',
  ScopeKind.task => '任务',
  ScopeKind.environment => '运行环境',
  ScopeKind.placement => '角色放置',
  ScopeKind.message => '消息契约',
  ScopeKind.component => '通用组件',
};

/// 目录选项作用域对应的编辑步骤。
String stepIdForScope(ScopeKind scope) => switch (scope) {
  ScopeKind.project => 'requirements',
  ScopeKind.realm => 'realm',
  ScopeKind.role => 'roles',
  ScopeKind.deployment => 'deployment',
  ScopeKind.instanceGroup => 'deployment',
  ScopeKind.endpoint => 'endpoints',
  ScopeKind.link => 'communication',
  ScopeKind.dataDomain => 'data',
  ScopeKind.configSet => 'configuration',
  ScopeKind.executionDomain => 'execution',
  ScopeKind.task => 'execution',
  ScopeKind.environment => 'deployment',
  ScopeKind.placement => 'roles',
  ScopeKind.message => 'communication',
  ScopeKind.component => 'deployment',
};

String decisionLabel(DecisionState state) => switch (state) {
  DecisionState.pending => '待确认',
  DecisionState.confirmed => '已确认',
  DecisionState.deferred => '暂缓',
  DecisionState.excluded => '不采用',
};

String toolCapabilityLabel(ToolCapabilityState state) => switch (state) {
  ToolCapabilityState.browsable => '可浏览',
  ToolCapabilityState.editable => '可编辑',
  ToolCapabilityState.validatable => '可校验',
  ToolCapabilityState.savable => '可保存',
  ToolCapabilityState.plannable => '可进入计划',
};

String implementationLabel(ImplementationState state) => switch (state) {
  ImplementationState.absent => '尚无实现',
  ImplementationState.contractExists => '已有业务契约',
  ImplementationState.providerBound => '已绑定 provider',
  ImplementationState.outputImplemented => '已生成实现',
};

String verificationLabel(VerificationState state) => switch (state) {
  VerificationState.generatable => '可生成',
  VerificationState.built => '可构建',
  VerificationState.started => '可启动',
  VerificationState.scenarioPassed => '场景通过',
  VerificationState.requirementsPassed => '需求验收通过',
};

String severityLabel(DiagnosticSeverity severity) => switch (severity) {
  DiagnosticSeverity.error => '错误',
  DiagnosticSeverity.warning => '警告',
  DiagnosticSeverity.gap => '缺口',
  DiagnosticSeverity.question => '待确认',
  DiagnosticSeverity.info => '提示',
};

String sourceKindLabel(SourceKind kind) => switch (kind) {
  SourceKind.local => '仓库内本地模块',
  SourceKind.github => 'GitHub 仓库',
  SourceKind.maven => 'Maven 制品',
  SourceKind.inline => '内联来源',
  SourceKind.generated => '生成产物',
};

String fileOwnerLabel(FileOwner owner) => switch (owner) {
  FileOwner.generated => '生成器管理',
  FileOwner.user => '用户维护',
  FileOwner.shared => '共享区域',
};

String conflictPolicyLabel(String policy) => switch (policy) {
  'fail' => '冲突时停止',
  'preserve' => '保留用户文件',
  'merge' => '合并生成区域',
  'overwrite' => '覆盖（需审阅）',
  _ => policy,
};

String acceptanceKindLabel(String kind) => switch (kind) {
  'positive' => '正常流程',
  'invalid' => '非法输入',
  'duplicate' => '重复请求',
  'timeout' => '超时',
  'overload' => '过载',
  'recovery' => '恢复',
  'unknownResult' => '结果未知',
  _ => kind,
};

String configTypeLabel(String type) => switch (type) {
  'string' => '文本',
  'enum' => '枚举',
  'int' => '整数',
  'double' => '小数',
  'bool' => '开关',
  'duration' => '时长',
  'bytes' => '字节数',
  'list' => '列表',
  'map' => '映射',
  _ => type,
};

String changeModeLabel(String mode) => switch (mode) {
  'readonly' => '不可修改',
  'startup' => '启动时生效',
  'hot' => '热更生效',
  'nextRound' => '下一局生效',
  'restart' => '重启生效',
  'migration' => '迁移生效',
  _ => mode,
};

/// 诊断码的短标题；详细原因仍由组合器给出。
String diagnosticTitle(String code) => switch (code) {
  ServiceCallLink.diagnosticCode => ServiceCallLink.diagnosticLabel,
  'RULE-01' => '引用或 ID 冲突',
  'RULE-02' => '端点占用冲突',
  'RULE-03' => '缺少状态 owner',
  'RULE-04' => '功能缺少实现绑定',
  'RULE-13' => '来源无法复现',
  'RULE-16' => '流程或依赖成环',
  'RULE-18' => '契约或资源预算不完整',
  'CAT-05' => '目录主题编号重复',
  'CAT-06' => '目录引用缺失',
  'CAT-14' => '目录主题不完整',
  'CAT-15' => '选项未归入主题',
  'CAT-18' => '目录映射到了保留主题',
  _ => code,
};

/// 诊断路径对应的编辑步骤；无法定位时返回 null。
String? stepIdForDiagnosticPath(String path) {
  if (path.startsWith('extensions.runtimeBoundary')) return 'requirements';
  if (path.startsWith('requirements')) return 'requirements';
  if (path.startsWith('architecture.regions')) return 'realm';
  if (path.startsWith('architecture.roles')) return 'roles';
  if (path.startsWith('architecture.placements')) return 'roles';
  if (path.startsWith('architecture.messageContracts')) return 'communication';
  if (path.startsWith('architecture.deployments')) return 'deployment';
  if (path.startsWith('architecture.instanceGroups')) return 'deployment';
  if (path.startsWith('architecture.environments')) return 'deployment';
  if (path.startsWith('architecture.links')) return 'communication';
  if (path.startsWith('architecture.endpoints')) return 'endpoints';
  if (path.startsWith('architecture.protocols')) return 'protocol';
  if (path.startsWith('architecture.configSets')) return 'configuration';
  if (path.startsWith('architecture.dataDomains')) return 'data';
  if (path.startsWith('architecture.executionDomains')) return 'execution';
  if (path.startsWith('architecture.pools')) return 'execution';
  if (path.startsWith('architecture.tasks')) return 'execution';
  if (path.startsWith('architecture.integrations')) return 'thirdParty';
  if (path.startsWith('configuration')) return 'configuration';
  if (path.startsWith('selections')) return 'requirements';
  if (path.startsWith('artifacts')) return 'build';
  if (path.startsWith('repositories')) return 'build';
  if (path.startsWith('bindings')) return 'build';
  if (path.startsWith('resources')) return 'deployment';
  if (path.startsWith('dependencies')) return 'review';
  if (path.startsWith('lifecycle')) return 'review';
  return null;
}

/// 组合报告里的技术字段说明。
const glossaryEntries = <String, String>{
  '业务契约': '一条需求对外承诺的输入、输出、状态归属和失败行为；由组合器生成，不代表已有实现。',
  '装配端口': '业务契约在运行结构中的输入输出位置；通信链路只有绑定端口后才进入装配图。',
  '实现缺口': '需求已保留，但当前目录没有对应 provider 或模块；生成资料包时会继续列出。',
  '状态负责人': '拥有某项可变状态的逻辑职责；跨负责人修改必须通过消息，而不是直接引用。',
  '生成方案': '根据当前需求、能力、配置与来源确定的工程输出；可生成范围以共享审查结果为准，不能从名称推断已经构建或运行通过。',
  '计划资料包': '包含需求、蓝图、契约、缺口和文件计划的审阅资料，不包含可运行的 Java 服务端源码。',
};
