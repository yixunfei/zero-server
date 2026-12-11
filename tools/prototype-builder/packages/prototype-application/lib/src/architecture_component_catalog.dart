/// 通用服务器组件目录。
///
/// 组件是架构设计对象，不是已开通的中间件。`runtime` 区分自托管、托管和
/// 外部 provider；`deploymentRef` 只对自托管组件生效。组件目录不保存真实
/// 密码、连接串或证书，敏感值必须留在配置仓库或密钥系统。
library;

/// 一个可放置的通用组件定义。
class ArchitectureComponent {
  /// 稳定组件 ID，例如 `component.postgres`。
  final String id;

  /// 用户可读名称。
  final String label;

  /// 组件类别：data / messaging / edge / config / observability / integration。
  final String category;

  /// 运行方式：selfHosted / managed / external。
  final String runtime;

  /// 一句话职责。
  final String summary;

  /// 默认端口；0 表示无固定端口。
  final int defaultPort;

  /// 默认部署键；空字符串表示外部托管，不归属项目内服务器。
  final String defaultDeploymentKey;

  /// 健康检查说明。
  final String health;

  /// 访问安全说明。
  final String security;

  /// 依赖的组件 ID；依赖必须同时存在或由生成器报缺口。
  final List<String> dependencies;

  /// 给用户看的代价/运维提示。
  final String operationalCost;

  const ArchitectureComponent({
    required this.id,
    required this.label,
    required this.category,
    required this.runtime,
    required this.summary,
    this.defaultPort = 0,
    this.defaultDeploymentKey = '',
    required this.health,
    required this.security,
    this.dependencies = const [],
    required this.operationalCost,
  });

  /// 是否需要项目内服务器承载。
  bool get requiresDeployment => runtime == 'selfHosted';
}

/// 组件类别顺序；界面按此顺序分组。
const componentCategories = <String>[
  'data',
  'messaging',
  'edge',
  'config',
  'observability',
  'integration',
];

/// 组件类别显示名。
const componentCategoryLabels = <String, String>{
  'data': '数据与存储',
  'messaging': '消息与事件',
  'edge': '边缘与入口',
  'config': '配置与协调',
  'observability': '观测与告警',
  'integration': '外部集成',
};

/// 当前可选的通用组件。
const architectureComponents = <ArchitectureComponent>[
  ArchitectureComponent(
    id: 'component.postgres',
    label: 'PostgreSQL',
    category: 'data',
    runtime: 'selfHosted',
    summary: '关系型事实来源：账号、订单、配置和需要事务的业务数据。',
    defaultPort: 5432,
    defaultDeploymentKey: 'game',
    health: 'pg_isready',
    security: 'TLS + 凭据引用',
    operationalCost: '需要备份、PITR、连接池和主备/只读副本策略。',
  ),
  ArchitectureComponent(
    id: 'component.mysql',
    label: 'MySQL',
    category: 'data',
    runtime: 'selfHosted',
    summary: '关系型事实来源；适合已有 MySQL 运维体系的工程。',
    defaultPort: 3306,
    defaultDeploymentKey: 'game',
    health: 'mysqladmin ping',
    security: 'TLS + 凭据引用',
    operationalCost: '需要备份、主从、连接池和 schema 迁移策略。',
  ),
  ArchitectureComponent(
    id: 'component.mongodb',
    label: 'MongoDB',
    category: 'data',
    runtime: 'selfHosted',
    summary: '文档型业务主数据：玩家档案、房间快照和柔性结构。',
    defaultPort: 27017,
    defaultDeploymentKey: 'game',
    health: 'db.adminCommand({ping:1})',
    security: 'TLS + 凭据引用',
    operationalCost: '需要副本集、备份和索引/文档体积治理。',
  ),
  ArchitectureComponent(
    id: 'component.redis',
    label: 'Redis',
    category: 'data',
    runtime: 'selfHosted',
    summary: '缓存、短期状态、排行和租约；不是唯一事实来源。',
    defaultPort: 6379,
    defaultDeploymentKey: 'game',
    health: 'PING',
    security: 'TLS/ACL + 凭据引用',
    operationalCost: '需要淘汰、热 key、击穿保护和持久化边界。',
  ),
  ArchitectureComponent(
    id: 'component.objectStore',
    label: '对象存储',
    category: 'data',
    runtime: 'managed',
    summary: '回放、日志归档、冷备份和大对象；通过外部 endpoint 访问。',
    defaultPort: 443,
    health: 'HEAD /health',
    security: 'TLS + 最小权限凭据',
    operationalCost: '需要生命周期、版本、跨区复制和出口费用。',
  ),
  ArchitectureComponent(
    id: 'component.kafka',
    label: 'Kafka',
    category: 'messaging',
    runtime: 'selfHosted',
    summary: '异步事件、outbox 投递、消费组、死信和重放。',
    defaultPort: 9092,
    defaultDeploymentKey: 'game',
    health: 'broker API version',
    security: 'TLS + SASL/ACL',
    operationalCost: '需要分区、保留、消费组、DLQ 和重放运维。',
  ),
  ArchitectureComponent(
    id: 'component.configCenter',
    label: '配置中心',
    category: 'config',
    runtime: 'selfHosted',
    summary: '集中配置、版本发布、灰度、监听和回滚。',
    defaultPort: 8848,
    defaultDeploymentKey: 'game',
    health: '/actuator/health',
    security: 'TLS + 服务身份',
    operationalCost: '需要配置版本、审计、灰度与故障回退。',
  ),
  ArchitectureComponent(
    id: 'component.apiGateway',
    label: 'API 网关',
    category: 'edge',
    runtime: 'selfHosted',
    summary: '公网入口、TLS 终止、路由、限流、鉴权和灰度流量。',
    defaultPort: 443,
    defaultDeploymentKey: 'gateway',
    health: '/healthz',
    security: 'TLS + WAF/访问控制',
    dependencies: ['component.configCenter'],
    operationalCost: '需要证书、WAF、连接池、超时和路由变更审计。',
  ),
  ArchitectureComponent(
    id: 'component.metrics',
    label: 'Prometheus',
    category: 'observability',
    runtime: 'selfHosted',
    summary: '指标采集、存储、查询和告警规则。',
    defaultPort: 9090,
    defaultDeploymentKey: 'observability',
    health: '/-/healthy',
    security: '网络隔离 + 查询鉴权',
    operationalCost: '需要 scrape 配置、保留、远程写和高基数治理。',
  ),
  ArchitectureComponent(
    id: 'component.logging',
    label: '日志后端',
    category: 'observability',
    runtime: 'selfHosted',
    summary: '结构化日志采集、索引、保留和检索。',
    defaultPort: 3100,
    defaultDeploymentKey: 'observability',
    health: '/ready',
    security: '网络隔离 + 查询鉴权',
    operationalCost: '需要采集器、索引、保留和敏感字段脱敏。',
  ),
  ArchitectureComponent(
    id: 'component.tracing',
    label: '追踪后端',
    category: 'observability',
    runtime: 'selfHosted',
    summary: 'OTLP 追踪、跨 RPC/DB/MQ 关联和采样。',
    defaultPort: 4317,
    defaultDeploymentKey: 'observability',
    health: '/ready',
    security: '网络隔离 + OTLP TLS',
    operationalCost: '需要采样、存储、trace 查询和跨服务上下文传播。',
  ),
  ArchitectureComponent(
    id: 'component.paymentGateway',
    label: '支付网关',
    category: 'integration',
    runtime: 'external',
    summary: '商店下单、支付回调、查询、对账和退款的外部 provider。',
    defaultPort: 443,
    health: 'provider status / 回调验签',
    security: 'TLS + 签名 + 密钥引用',
    operationalCost: '需要商户资质、回调验签、幂等、对账和退款流程。',
  ),
];

/// 按 ID 查找组件；未知 ID 返回 null，由调用方保留为 gap。
ArchitectureComponent? architectureComponentById(String id) {
  for (final component in architectureComponents) {
    if (component.id == id) return component;
  }
  return null;
}

/// 组件类别对应的组件列表；保持目录顺序。
List<ArchitectureComponent> architectureComponentsByCategory(String category) =>
    [
      for (final component in architectureComponents)
        if (component.category == category) component,
    ];
