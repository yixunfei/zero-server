import 'catalog_document_row.dart';

const documentedCatalogRowsGen = <String, CatalogDocRow>{
  "GEN.LIFECYCLE": CatalogDocRow(
      relation: "`G/P`",
      candidates: "预览、staging、事务写入、重生成、用户文件保护、冲突、回滚、清理",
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
