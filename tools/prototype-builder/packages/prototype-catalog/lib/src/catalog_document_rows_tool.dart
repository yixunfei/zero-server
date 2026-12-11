import 'catalog_document_row.dart';

const documentedCatalogRowsTool = <String, CatalogDocRow>{
  "TOOL.PROJECT": CatalogDocRow(
      relation: "`M/P`",
      candidates: "蓝图、草稿、导入导出、目录版本、离线目录、决策记录、变更历史",
      scenarios: "",
      configPaths: [
        "deploymentTargets[]",
        "releasePlans[]",
        "recoveryPlans[]",
        "idNamespaces[]",
        "secrets.sources[]",
        "blueprint.catalogVersion",
        "blueprint.requirementRefs[]",
        "resources.sources[]",
        "generation.output",
        "generation.tasks[]",
        "generation.processes[]",
        "customCapabilities[]"
      ],
      policyIds: const []),
};
