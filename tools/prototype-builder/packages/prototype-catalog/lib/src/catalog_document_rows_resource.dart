import 'catalog_document_row.dart';

const documentedCatalogRowsResource = <String, CatalogDocRow>{
  "RESOURCE.SOURCE": CatalogDocRow(
      relation: "`R(S)/P`",
      candidates: "内置素材、本地素材、远程素材",
      scenarios: "每种资源来源单独声明版本、摘要和许可；远程来源只保存引用，不下载内容",
      configPaths: [
        "resources.sources[]",
        "resources.version",
        "resources.digest",
        "resources.license",
        "resources.adapter",
        "resources.extensionPackages[]"
      ],
      policyIds: const []),
  "RESOURCE.CATALOG": CatalogDocRow(
      relation: "`M/P`",
      candidates: "schema、摘要、版本、许可、适配器、扩展包",
      scenarios: "资源目录治理项可以同时启用；来源在“资源来源”中单独选择",
      configPaths: [
        "resources.sources[]",
        "resources.version",
        "resources.digest",
        "resources.license",
        "resources.adapter",
        "resources.extensionPackages[]"
      ],
      policyIds: const []),
};
