import 'catalog_document_row.dart';

const documentedCatalogRowsExt = <String, CatalogDocRow>{
  "EXT.GM": CatalogDocRow(
      relation: "`R(M)/EP`",
      candidates: "独立 GM、同进程管理端点、内部 RPC、CLI",
      scenarios: "每个管理入口选一种通道；审批流、dry-run、RBAC 和 IP 白名单在“GM 访问控制”中单独选择",
      configPaths: [
        "integrations[].direction",
        "integrations[].contractRef",
        "integrations[].credentials",
        "integrations[].authorization",
        "integrations[].quota",
        "integrations[].requestBudget",
        "integrations[].webhookValidation",
        "payments.orderLifecycle",
        "integrations[].delivery"
      ],
      policyIds: const []),
  "EXT.GM.CONTROL": CatalogDocRow(
      relation: "`M/EP`",
      candidates: "审批流、dry-run、RBAC、IP 白名单",
      scenarios: "这些控制适用于所有 GM 入口；高风险操作需要审批和审计，dry-run 不能替代真实权限校验",
      configPaths: [
        "integrations[].direction",
        "integrations[].contractRef",
        "integrations[].credentials",
        "integrations[].authorization",
        "integrations[].quota",
        "integrations[].requestBudget",
        "integrations[].webhookValidation",
        "payments.orderLifecycle",
        "integrations[].delivery"
      ],
      policyIds: const []),
  "ADMIN.ACCOUNT.CAPABILITY": CatalogDocRow(
      relation: "`M/P`",
      candidates: "游客升级、账号找回、账号合并、家庭组、组织成员、封禁、申诉、账号注销、数据导出",
      scenarios:
          "选择 GM 后台需要提供的账号管理功能，可同时启用多项。逐项确认操作条件、账号归属核验、审批、审计和数据保留规则；共享组和团队成员还需明确管理员、人数上限和共享权益。关闭的功能不生成相关参数。",
      configPaths: [
        "integrations[].authorization",
        "integrations[].credentials",
        "integrations[].delivery",
        "auth.accounts.linkPolicyRef",
        "protection.rules[]",
        "audit.commitPolicyRef"
      ],
      policyIds: const []),
  "EXT.BI": CatalogDocRow(
      relation: "`R(S)/LK`",
      candidates: "事件流、HTTP、批文件、数据仓库、对象存储、实时分析、离线分析",
      scenarios: "",
      configPaths: [
        "integrations[].direction",
        "integrations[].contractRef",
        "integrations[].credentials",
        "integrations[].authorization",
        "integrations[].quota",
        "integrations[].requestBudget",
        "integrations[].webhookValidation",
        "payments.orderLifecycle",
        "integrations[].delivery"
      ],
      policyIds: const []),
  "EXT.PAY": CatalogDocRow(
      relation: "`R(M)/LK`",
      candidates: "渠道回调、主动查询、补单、对账、退款、订单状态机",
      scenarios: "同一个支付渠道可以同时启用回调、查询、补单、对账和退款；订单状态机是共同契约",
      configPaths: [
        "integrations[].direction",
        "integrations[].contractRef",
        "integrations[].credentials",
        "integrations[].authorization",
        "integrations[].quota",
        "integrations[].requestBudget",
        "integrations[].webhookValidation",
        "payments.orderLifecycle",
        "integrations[].delivery"
      ],
      policyIds: const []),
  "EXT.PLATFORM": CatalogDocRow(
      relation: "`R(M)/LK`",
      candidates: "登录、成就、排行榜、社交、推送、应用商店、主机服务",
      scenarios: "同一个平台可以同时提供多种功能；每项功能仍需单独的凭证、授权和失败边界",
      configPaths: [
        "integrations[].direction",
        "integrations[].contractRef",
        "integrations[].credentials",
        "integrations[].authorization",
        "integrations[].quota",
        "integrations[].requestBudget",
        "integrations[].webhookValidation",
        "payments.orderLifecycle",
        "integrations[].delivery"
      ],
      policyIds: const []),
  "EXT.WEBHOOK": CatalogDocRow(
      relation: "`R(S)/LK`",
      candidates: "入站订阅、出站通知",
      scenarios: "每个 Webhook 端点选一个方向；签名、时间窗、重试和死信在“Webhook 校验与投递”中单独选择",
      configPaths: [
        "integrations[].direction",
        "integrations[].contractRef",
        "integrations[].credentials",
        "integrations[].authorization",
        "integrations[].quota",
        "integrations[].requestBudget",
        "integrations[].webhookValidation",
        "payments.orderLifecycle",
        "integrations[].delivery"
      ],
      policyIds: const []),
  "EXT.WEBHOOK.DELIVERY": CatalogDocRow(
      relation: "`M/LK`",
      candidates: "签名、时间窗、重试、死信",
      scenarios: "入站和出站可以配置不同的校验与投递策略；死信需要人工重放入口和保留期",
      configPaths: [
        "integrations[].direction",
        "integrations[].contractRef",
        "integrations[].credentials",
        "integrations[].authorization",
        "integrations[].quota",
        "integrations[].requestBudget",
        "integrations[].webhookValidation",
        "payments.orderLifecycle",
        "integrations[].delivery"
      ],
      policyIds: const []),
  "EXT.SECRET": CatalogDocRow(
      relation: "`R(S)/ENV`",
      candidates: "环境变量、文件引用、密钥服务、证书文件",
      scenarios: "轮换、最小权限和访问审计在通用“密钥治理”中定义；外部接口只选来源",
      configPaths: [
        "integrations[].direction",
        "integrations[].contractRef",
        "integrations[].credentials",
        "integrations[].authorization",
        "integrations[].quota",
        "integrations[].requestBudget",
        "integrations[].webhookValidation",
        "payments.orderLifecycle",
        "integrations[].delivery"
      ],
      policyIds: const []),
  "EXT.IDEMPOTENCY": CatalogDocRow(
      relation: "`M/LK`",
      candidates: "request key、订单号、事件 ID、去重表、状态查询、人工补偿",
      scenarios: "可同时使用多种幂等手段；需要定义键作用域、保留期和未知结果查询",
      configPaths: [
        "integrations[].direction",
        "integrations[].contractRef",
        "integrations[].credentials",
        "integrations[].authorization",
        "integrations[].quota",
        "integrations[].requestBudget",
        "integrations[].webhookValidation",
        "payments.orderLifecycle",
        "integrations[].delivery"
      ],
      policyIds: const []),
  "DIST.CHANNEL": CatalogDocRow(
      relation: "`S/P`",
      candidates: "无发行渠道、单渠道发行、多渠道发行、平台托管",
      scenarios: "发行渠道描述包体、平台、账号映射和区服可见性；游戏内分线仍由 "
          "REALM.CHANNEL 表达，两者不共用一个开关。多渠道发行要求账号多身份映射",
      configPaths: [
        "data.channelMap",
        "roles[].capabilities[]",
        "placements[].deploymentRef",
        "selections[].scopeRef"
      ],
      policyIds: const []),
  "DIST.CHANNEL.VISIBILITY": CatalogDocRow(
      relation: "`M/P`",
      candidates: "按渠道包体、按平台、按区服白名单、按区域、按账号身份",
      scenarios: "可见性是区服目录的派生过滤，不写回区服事实；规则变化通过目录变更事件刷新，"
          "已有会话按会话 TTL 继续",
      configPaths: [
        "data.realmCatalog",
        "data.channelMap",
        "selections[].values"
      ],
      policyIds: const []),
  "DIST.CHANNEL.ACCOUNT": CatalogDocRow(
      relation: "`S/P`",
      candidates: "单身份映射、多身份映射、平台账号绑定",
      scenarios: "发行渠道账号到游戏账号的映射；与玩家登录方式（AUTH.SOURCE）分开，"
          "同一账号可以绑定多个渠道身份，但必须定义冲突与解绑策略",
      configPaths: ["data.channelMap", "data.account", "selections[].values"],
      policyIds: const []),
};
