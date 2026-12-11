import 'catalog_document_row.dart';

const documentedCatalogRowsSecret = <String, CatalogDocRow>{
  "SECRET.MODE": CatalogDocRow(
      relation: "`R(S)/ENV`",
      candidates: "环境变量、文件引用、密钥服务、证书文件",
      scenarios: "每个环境只选一种主要密钥来源；具体密钥值不写入蓝图",
      configPaths: [
        "secrets.sources[]",
        "secrets.rotation",
        "secrets.redaction",
        "secrets.minimumPrivilege",
        "secrets.auditPolicyRef"
      ],
      policyIds: const []),
  "SECRET.GOVERNANCE": CatalogDocRow(
      relation: "`M/ENV`",
      candidates: "证书轮换、脱敏、最小权限、访问审计",
      scenarios: "治理项可以同时启用；轮换和审计需要绑定到具体来源",
      configPaths: [
        "secrets.sources[]",
        "secrets.rotation",
        "secrets.redaction",
        "secrets.minimumPrivilege",
        "secrets.auditPolicyRef"
      ],
      policyIds: const []),
};
