import 'catalog_document_row.dart';

const documentedCatalogRowsDeploy = <String, CatalogDocRow>{
  "DEPLOY.MODE": CatalogDocRow(
      relation: "`R(S)/ENV`",
      candidates: "本地进程、Compose、容器、Kubernetes、VM、托管服务",
      scenarios: "每个环境选择部署目标；发布策略在“发布策略”中单独选择",
      configPaths: [
        "deploymentTargets[].kind",
        "deploymentTargets[].environmentRef",
        "deploymentTargets[].replicas",
        "releasePlans[].strategy",
        "releasePlans[].rollback",
        "recoveryPlans[]"
      ],
      policyIds: const []),
  "DEPLOY.STRATEGY": CatalogDocRow(
      relation: "`S/ENV`",
      candidates: "一次性替换、滚动更新、蓝绿切换、金丝雀发布",
      scenarios: "每个发布计划只选一种主要策略；回滚动作单独定义",
      configPaths: [
        "deploymentTargets[].kind",
        "deploymentTargets[].environmentRef",
        "releasePlans[].strategy",
        "releasePlans[].rollback"
      ],
      policyIds: const []),
};
