import 'catalog_document_row.dart';

const documentedCatalogRowsRecovery = <String, CatalogDocRow>{
  "RECOVERY.MODE": CatalogDocRow(
      relation: "`G/ENV`",
      candidates: "检查点、备份、快照、重放、租约/fencing、合服、迁服、schema 升级、演练",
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
