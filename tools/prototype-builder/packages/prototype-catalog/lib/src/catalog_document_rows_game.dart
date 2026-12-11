import 'catalog_document_row.dart';

const documentedCatalogRowsGame = <String, CatalogDocRow>{
  "GAME.RULES": CatalogDocRow(
      relation: "`R(M)/RO`",
      candidates: "状态机、规则 DSL、脚本、玩法配方",
      scenarios: "需求→验收追踪和扩展点在组合审查中维护，不是玩法规则表达方式",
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
