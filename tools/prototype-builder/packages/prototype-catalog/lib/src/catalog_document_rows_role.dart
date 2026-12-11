import 'catalog_document_row.dart';

const documentedCatalogRowsRole = <String, CatalogDocRow>{
  "ROLE.CORE": CatalogDocRow(
      relation: "`M/P`",
      candidates:
          "单逻辑、网关、认证、区服目录、中心协调、大厅、玩家、匹配、房间、场景、世界、副本、社交、公会、经济、排行、调度、GM、BI、回放、聊天、推送、邮件、任务、成就、支付",
      scenarios: "可同时选择多个逻辑职责；每个职责仍需定义状态 owner、入口、生命周期、容量和数据域",
      configPaths: [
        "roles[].kind",
        "roles[].authorityMode",
        "roles[].stateDomainRefs[]",
        "roles[].ownership",
        "roles[].placement",
        "roles[].routingPolicyRef",
        "roles[].replication",
        "deployments[].roleRefs[]",
        "deployments[].replicas",
        "deployments[].runtimeBudget"
      ],
      policyIds: const []),
  "ROLE.TOPOLOGY": CatalogDocRow(
      relation: "`S/P`",
      candidates: "单进程合并、网关+逻辑、中心+实例、按业务拆分、Actor 分区、无状态 API、状态实例水平扩展、混合",
      scenarios: "项目选一种主要职责拓扑；合并矩阵、边界、路由和扩缩容仍需分别确认",
      configPaths: [
        "roles[].kind",
        "roles[].authorityMode",
        "roles[].stateDomainRefs[]",
        "roles[].ownership",
        "roles[].placement",
        "roles[].routingPolicyRef",
        "roles[].replication",
        "deployments[].roleRefs[]",
        "deployments[].replicas",
        "deployments[].runtimeBudget"
      ],
      policyIds: const []),
  "ROLE.OWNER": CatalogDocRow(
      relation: "`S/DA`",
      candidates: "单 owner、租约 owner、分片 owner、房间 owner、玩家 owner、共享不可变快照、无状态",
      scenarios: "owner key、epoch/fencing、迁移、激活/卸载",
      configPaths: [
        "roles[].kind",
        "roles[].authorityMode",
        "roles[].stateDomainRefs[]",
        "roles[].ownership",
        "roles[].placement",
        "roles[].routingPolicyRef",
        "roles[].replication",
        "deployments[].roleRefs[]",
        "deployments[].replicas",
        "deployments[].runtimeBudget"
      ],
      policyIds: const []),
  "ROLE.SCALE": CatalogDocRow(
      relation: "`S/RO`",
      candidates: "静态实例、手动扩容、自动扩容",
      scenarios: "每个逻辑职责选一种扩缩容策略；按区服、房间、热点和队伍亲和扩容在“扩缩容维度”中多选。容量、权重、排空、再均衡仍需定义",
      configPaths: [
        "roles[].kind",
        "roles[].authorityMode",
        "roles[].stateDomainRefs[]",
        "roles[].ownership",
        "roles[].placement",
        "roles[].routingPolicyRef",
        "roles[].replication",
        "deployments[].roleRefs[]",
        "deployments[].replicas",
        "deployments[].runtimeBudget"
      ],
      policyIds: const []),
  "ROLE.SCALE.DIMENSION": CatalogDocRow(
      relation: "`M/RO`",
      candidates: "按区服、按房间、按热点、按队伍亲和",
      scenarios: "扩容维度可以组合；需要定义权重、排空、再均衡和容量上限",
      configPaths: [
        "roles[].kind",
        "roles[].authorityMode",
        "roles[].stateDomainRefs[]",
        "roles[].ownership",
        "roles[].placement",
        "roles[].routingPolicyRef",
        "roles[].replication",
        "deployments[].roleRefs[]",
        "deployments[].replicas",
        "deployments[].runtimeBudget"
      ],
      policyIds: const []),
  "ROLE.COORDINATION": CatalogDocRow(
      relation: "`S/RO`",
      candidates: "无中心、单 leader、选主、外部协调、中心只维护目录、中心分配任务、事件协调",
      scenarios: "选主、租约、失联语义、恢复",
      configPaths: [
        "roles[].kind",
        "roles[].authorityMode",
        "roles[].stateDomainRefs[]",
        "roles[].ownership",
        "roles[].placement",
        "roles[].routingPolicyRef",
        "roles[].replication",
        "deployments[].roleRefs[]",
        "deployments[].replicas",
        "deployments[].runtimeBudget"
      ],
      policyIds: const []),
  "ROLE.DEPLOYMENT": CatalogDocRow(
      relation: "`R(M)/DU`",
      candidates: "同 JVM 多职责、每角色进程、每实例独立工程、sidecar/代理、外部托管",
      scenarios: "端口、资源、关闭顺序、制品",
      configPaths: [
        "roles[].kind",
        "roles[].authorityMode",
        "roles[].stateDomainRefs[]",
        "roles[].ownership",
        "roles[].placement",
        "roles[].routingPolicyRef",
        "roles[].replication",
        "deployments[].roleRefs[]",
        "deployments[].replicas",
        "deployments[].runtimeBudget"
      ],
      policyIds: const []),
  "ROLE.CAPABILITY": CatalogDocRow(
      relation: "`M/P`",
      candidates: "全局用户 Actor、匹配队列、房间分配、房间状态、实例注册表、租约、"
          "容量分配、区服目录、区服状态上报、排行读模型、世界 Boss、管理账号运营、"
          "发行渠道适配、会话签发、审计写入、玩家档案、背包与物品、货币账本、邮件、"
          "聊天、好友与公会、任务与成就、商店结算",
      scenarios: "功能决定职责：选择业务结果后派生角色、放置、执行域、数据 owner、消息和验收；"
          "中心/登录只是部署位置，不携带固定职责",
      configPaths: [
        "roles[].capabilities[]",
        "roles[].archetype",
        "roles[].stateOwnerFor[]",
        "roles[].ownership",
        "placements[].roleRef",
        "placements[].deploymentRef",
        "placements[].stateOwnerMode",
        "deployments[].roleRefs[]"
      ],
      policyIds: const []),
  "ROLE.PLACEMENT": CatalogDocRow(
      relation: "`S/PL`",
      candidates: "游戏服、中心、独立核心节点、边缘节点、管理面、按区域分片",
      scenarios: "同一角色可以放在不同部署/区域；放置声明副本、主备、租约、epoch 和故障域，"
          "放置位置变化不改变业务契约",
      configPaths: [
        "placements[].deploymentRef",
        "placements[].scopeRef",
        "placements[].replicas",
        "placements[].stateOwnerMode",
        "placements[].epoch",
        "placements[].active"
      ],
      policyIds: const []),
  "COMPONENT.CATALOG": CatalogDocRow(
      relation: "`M/P`",
      candidates: "PostgreSQL、MySQL、MongoDB、Redis、对象存储、Kafka、配置中心、"
          "API 网关、Prometheus、日志后端、追踪后端、支付网关",
      scenarios: "组件是设计对象，不是已部署 provider；自托管组件必须归属服务器、"
          "声明健康检查/端口/资源，外部组件声明 provider 与出口",
      configPaths: [
        "components[].category",
        "components[].runtime",
        "components[].deploymentRef",
        "components[].port",
        "components[].security",
        "components[].health",
        "components[].dependencies[]",
        "components[].operationalCost"
      ],
      policyIds: const []),
};
