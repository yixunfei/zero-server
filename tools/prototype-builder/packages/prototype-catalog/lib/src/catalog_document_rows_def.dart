import 'catalog_document_row.dart';

const documentedCatalogRowsDef = <String, CatalogDocRow>{
  "DEF.PROJECT": CatalogDocRow(
      relation: "`M/ENV`",
      candidates: "Java 21、Maven Wrapper、包名 com.example.game",
      scenarios: "工程名和输出目录必填；这些是建议默认项，实际值在配置页确认",
      configPaths: [
        "profiles[].id",
        "profiles[].assignments",
        "profiles[].conflicts",
        "environmentOverrides[]",
        "derivedValues[].formula",
        "resolvedValues[].provenance",
        "budgets.sizingInputs",
        "budgets.validation"
      ],
      policyIds: const []),
  "DEF.ENDPOINT": CatalogDocRow(
      relation: "`M/ENV`",
      candidates:
          "监听地址 127.0.0.1、API 8080、TCP 7000、WS 7001、KCP 7002、admin 9000、metrics 9090",
      scenarios: "仅生成已选端点；按地址族和传输检查冲突",
      configPaths: [
        "profiles[].id",
        "profiles[].assignments",
        "profiles[].conflicts",
        "environmentOverrides[]",
        "derivedValues[].formula",
        "resolvedValues[].provenance",
        "budgets.sizingInputs",
        "budgets.validation"
      ],
      policyIds: const []),
  "DEF.AUTH": CatalogDocRow(
      relation: "`M/ENV`",
      candidates: "会话 15min、票据 30s、握手 5s、心跳间隔 10s、心跳超时 30s、重连 60s",
      scenarios: "仅在对应功能启用；撤销与多端另配",
      configPaths: [
        "profiles[].id",
        "profiles[].assignments",
        "profiles[].conflicts",
        "environmentOverrides[]",
        "derivedValues[].formula",
        "resolvedValues[].provenance",
        "budgets.sizingInputs",
        "budgets.validation"
      ],
      policyIds: const []),
  "DEF.FLOW": CatalogDocRow(
      relation: "`M/ENV`",
      candidates: "1000 连接、32 在途、64KiB 消息、出站队列 256 条、出站字节 1MiB",
      scenarios: "保护起点，不是容量依据；总字节预算必须校验",
      configPaths: [
        "profiles[].id",
        "profiles[].assignments",
        "profiles[].conflicts",
        "environmentOverrides[]",
        "derivedValues[].formula",
        "resolvedValues[].provenance",
        "budgets.sizingInputs",
        "budgets.validation"
      ],
      policyIds: const []),
  "DEF.RPC": CatalogDocRow(
      relation: "`M/ENV`",
      candidates: "deadline 3s、连接 1s、关闭重试、幂等时最多 3 次、每目标在途 128",
      scenarios: "预算不能超过总期限；单层重试",
      configPaths: [
        "profiles[].id",
        "profiles[].assignments",
        "profiles[].conflicts",
        "environmentOverrides[]",
        "derivedValues[].formula",
        "resolvedValues[].provenance",
        "budgets.sizingInputs",
        "budgets.validation"
      ],
      policyIds: const []),
  "DEF.EXEC": CatalogDocRow(
      relation: "`M/ENV`",
      candidates: "lane 1–4、队列 1024、阻塞 IO 核心 8、阻塞 IO 最大 64、虚拟线程关闭",
      scenarios: "由模型和 CPU/连接预算推导",
      configPaths: [
        "profiles[].id",
        "profiles[].assignments",
        "profiles[].conflicts",
        "environmentOverrides[]",
        "derivedValues[].formula",
        "resolvedValues[].provenance",
        "budgets.sizingInputs",
        "budgets.validation"
      ],
      policyIds: const []),
  "DEF.DATA": CatalogDocRow(
      relation: "`M/ENV`",
      candidates: "SQL 连接 8、普通查询 2s、本地缓存 10000 条、本地缓存 TTL 300s、保存 5s",
      scenarios: "每数据域确认；关键资产不能默认 write-behind",
      configPaths: [
        "profiles[].id",
        "profiles[].assignments",
        "profiles[].conflicts",
        "environmentOverrides[]",
        "derivedValues[].formula",
        "resolvedValues[].provenance",
        "budgets.sizingInputs",
        "budgets.validation"
      ],
      policyIds: const []),
  "DEF.SCHED": CatalogDocRow(
      relation: "`M/ENV`",
      candidates: "触发线程 1、禁止重叠、优雅关闭 10s",
      scenarios: "结算任务必须持久/幂等",
      configPaths: [
        "profiles[].id",
        "profiles[].assignments",
        "profiles[].conflicts",
        "environmentOverrides[]",
        "derivedValues[].formula",
        "resolvedValues[].provenance",
        "budgets.sizingInputs",
        "budgets.validation"
      ],
      policyIds: const []),
  "DEF.OBS": CatalogDocRow(
      relation: "`M/ENV`",
      candidates: "INFO、结构化控制台、指标 15s、local 全采样",
      scenarios: "敏感脱敏；无 exporter 不生成假配置",
      configPaths: [
        "profiles[].id",
        "profiles[].assignments",
        "profiles[].conflicts",
        "environmentOverrides[]",
        "derivedValues[].formula",
        "resolvedValues[].provenance",
        "budgets.sizingInputs",
        "budgets.validation"
      ],
      policyIds: const []),
  "DEF.SECURITY": CatalogDocRow(
      relation: "`M/ENV`",
      candidates: "GM 关闭、热更关闭、远程调试关闭",
      scenarios: "开启必须有身份、授权、审计和关闭策略",
      configPaths: [
        "profiles[].id",
        "profiles[].assignments",
        "profiles[].conflicts",
        "environmentOverrides[]",
        "derivedValues[].formula",
        "resolvedValues[].provenance",
        "budgets.sizingInputs",
        "budgets.validation"
      ],
      policyIds: const []),
};
