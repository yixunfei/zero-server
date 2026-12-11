import 'catalog_document_row.dart';

const documentedCatalogRowsIdentifier = <String, CatalogDocRow>{
  "IDENTIFIER.SUBJECT": CatalogDocRow(
      relation: "`M/P`",
      candidates: "账号 ID、玩家 ID、角色 ID、会话 ID、服务器 ID、房间 ID、订单 ID、事件 ID",
      scenarios: "可同时声明多个 ID 对象；每个对象需要独立命名空间和唯一性范围",
      configPaths: [
        "idNamespaces[].subject",
        "idNamespaces[].format",
        "idNamespaces[].clock",
        "idNamespaces[].timeZone",
        "idNamespaces[].seed",
        "idNamespaces[].prefix"
      ],
      policyIds: const []),
  "IDENTIFIER.MODE": CatalogDocRow(
      relation: "`S/P`",
      candidates: "雪花、UUID、数据库序列、租户前缀",
      scenarios: "每个 ID 命名空间只选一种主要格式；组合格式需要说明前缀和后缀",
      configPaths: [
        "idNamespaces[].subject",
        "idNamespaces[].format",
        "idNamespaces[].clock",
        "idNamespaces[].timeZone",
        "idNamespaces[].seed",
        "idNamespaces[].prefix"
      ],
      policyIds: const []),
  "IDENTIFIER.DETERMINISM": CatalogDocRow(
      relation: "`M/P`",
      candidates: "时钟、时区、随机种子",
      scenarios: "可同时声明多个确定性输入；需要记录回放和迁移时的取值",
      configPaths: [
        "idNamespaces[].subject",
        "idNamespaces[].format",
        "idNamespaces[].clock",
        "idNamespaces[].timeZone",
        "idNamespaces[].seed",
        "idNamespaces[].prefix"
      ],
      policyIds: const []),
};
