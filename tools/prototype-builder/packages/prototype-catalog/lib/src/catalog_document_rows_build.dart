import 'catalog_document_row.dart';

const documentedCatalogRowsBuild = <String, CatalogDocRow>{
  "BUILD.CONTAINER": CatalogDocRow(
      relation: "`S/DU`",
      candidates: "原生 Java 显式组合、Spring Context、Spring Boot、Micronaut、Quarkus",
      scenarios: "是否包含 Web 容器在“Web 层”独立决定；容器选择不代表 Web 运行时已启用",
      configPaths: [
        "project.coordinates",
        "build.toolchain",
        "build.containers[]",
        "build.modules[]",
        "build.repositories[]",
        "build.dependencies[]",
        "build.generators[]",
        "build.packaging",
        "build.fileOwnership[]",
        "build.qualityGates[]"
      ],
      policyIds: const []),
  "BUILD.WEB": CatalogDocRow(
      relation: "`S/EP`",
      candidates: "无 HTTP、Servlet、Spring MVC、WebFlux、Netty HTTP",
      scenarios: "项目选一种 Web 运行时；独立管理服务属于 GM/运营入口，不在 Web 层重复选择",
      configPaths: [
        "project.coordinates",
        "build.toolchain",
        "build.containers[]",
        "build.modules[]",
        "build.repositories[]",
        "build.dependencies[]",
        "build.generators[]",
        "build.packaging",
        "build.fileOwnership[]",
        "build.qualityGates[]"
      ],
      policyIds: const []),
  "BUILD.SYSTEM": CatalogDocRow(
      relation: "`S/P`",
      candidates: "Maven、Gradle",
      scenarios: "构建工具单选；Wrapper、离线镜像和依赖锁定在“构建可复现性”中单独选择",
      configPaths: [
        "project.coordinates",
        "build.toolchain",
        "build.containers[]",
        "build.modules[]",
        "build.repositories[]",
        "build.dependencies[]",
        "build.generators[]",
        "build.packaging",
        "build.fileOwnership[]",
        "build.qualityGates[]"
      ],
      policyIds: const []),
  "BUILD.REPRODUCIBILITY": CatalogDocRow(
      relation: "`M/P`",
      candidates: "Wrapper、离线镜像、依赖锁定、可重复构建",
      scenarios: "可同时启用多项可复现措施；需要记录工具版本、仓库和校验摘要",
      configPaths: [
        "project.coordinates",
        "build.toolchain",
        "build.repositories[]",
        "build.dependencies[]",
        "build.packaging"
      ],
      policyIds: const []),
  "BUILD.MODULE": CatalogDocRow(
      relation: "`S/P`",
      candidates: "单模块分包、多模块契约/业务/适配/启动、按服务独立工程、共享 BOM",
      scenarios: "项目选一种主要模块结构；模块划分、依赖方向和构建边界仍需逐项确认",
      configPaths: [
        "project.coordinates",
        "build.toolchain",
        "build.containers[]",
        "build.modules[]",
        "build.repositories[]",
        "build.dependencies[]",
        "build.generators[]",
        "build.packaging",
        "build.fileOwnership[]",
        "build.qualityGates[]"
      ],
      policyIds: const []),
  "BUILD.PROCESS": CatalogDocRow(
      relation: "`R(S)/DU`",
      candidates: "单 main、多入口、每职责进程、sidecar、测试替身进程",
      scenarios: "",
      configPaths: [
        "project.coordinates",
        "build.toolchain",
        "build.containers[]",
        "build.modules[]",
        "build.repositories[]",
        "build.dependencies[]",
        "build.generators[]",
        "build.packaging",
        "build.fileOwnership[]",
        "build.qualityGates[]"
      ],
      policyIds: const []),
  "BUILD.OWNERSHIP": CatalogDocRow(
      relation: "`M/P`",
      candidates: "生成文件、用户文件、模板文件、手写区域、合并标记、冲突保护",
      scenarios: "可同时声明多类文件所有权；合并标记和冲突保护需要覆盖重生成流程",
      configPaths: [
        "project.coordinates",
        "build.toolchain",
        "build.containers[]",
        "build.modules[]",
        "build.repositories[]",
        "build.dependencies[]",
        "build.generators[]",
        "build.packaging",
        "build.fileOwnership[]",
        "build.qualityGates[]"
      ],
      policyIds: const []),
  "BUILD.QUALITY": CatalogDocRow(
      relation: "`M/P`",
      candidates: "JUnit、Checkstyle、PMD、SpotBugs、JaCoCo、依赖检查、格式化、JMH",
      scenarios: "",
      configPaths: [
        "project.coordinates",
        "build.toolchain",
        "build.containers[]",
        "build.modules[]",
        "build.repositories[]",
        "build.dependencies[]",
        "build.generators[]",
        "build.packaging",
        "build.fileOwnership[]",
        "build.qualityGates[]"
      ],
      policyIds: const []),
  "BUILD.CICD": CatalogDocRow(
      relation: "`M/P`",
      candidates: "仅 CI、CI+CD、GitOps、制品签名、环境晋级、回滚流水线",
      scenarios: "交付链是组件层之外的独立边界；需要声明环境、凭据、制品和回滚",
      configPaths: [
        "build.ci.provider",
        "build.cd.strategy",
        "build.artifacts.registry",
        "build.artifacts.signing",
        "build.environments.promotion",
        "build.rollback"
      ],
      policyIds: const []),
  "BUILD.DEPENDENCY": CatalogDocRow(
      relation: "`M/P`",
      candidates: "Maven Central、私服、随工程源码、锁定摘要、许可证清单、SBOM",
      scenarios: "仓库来源和供应链证据可以同时启用；需要记录解析范围和许可证来源",
      configPaths: [
        "project.coordinates",
        "build.toolchain",
        "build.containers[]",
        "build.modules[]",
        "build.repositories[]",
        "build.dependencies[]",
        "build.generators[]",
        "build.packaging",
        "build.fileOwnership[]",
        "build.qualityGates[]"
      ],
      policyIds: const []),
};
