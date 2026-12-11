import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'runtime_design_files.dart';

/// 补齐四种数据域共享的设计资料；使用现有 schema，不生成第二套模型。
/// [blueprint]、[plan]、[catalog] 必须来自同次生成；纯计算，不修改输入。
/// 返回有序、不可变、非空文件列表；归属沿用当前数据域，由调用方纳入 ownership。
List<GeneratedProjectFile> dataDomainDesignFiles(BlueprintDocument blueprint,
    CompositionPlan plan, CatalogSnapshot catalog) {
  return runtimeDesignFiles(blueprint, plan, catalog,
      requirementRefs:
          blueprint.architecture.dataDomains.map((domain) => domain.id));
}

/// 根据实际文件重建既有版本的所有权报告；含新增快照，不把报告自身递归列入。
/// 纯计算，不修改 [files]；保留每文件来源和归属，返回生成器所有的清单文件。
GeneratedProjectFile dataDomainFileOwnership(List<GeneratedProjectFile> files,
        String sourceRef, List<String> refs) =>
    GeneratedProjectFile(
      path: 'reports/file-ownership.json',
      sourceRef: sourceRef,
      requirementRefs: List.unmodifiable(refs),
      contents: const JsonEncoder.withIndent('  ').convert({
        'schema': 'zero.prototype.file-ownership',
        'schemaVersion': '1.0.0',
        'files': [
          for (final file in files)
            {
              'path': file.path,
              'owner': file.owner.name,
              'sourceRef': file.sourceRef,
              'requirementRefs': file.requirementRefs,
              'conflictPolicy': 'fail',
            },
        ],
      }),
    );

/// 四种数据域共同的重开入口说明；不宣称构建或业务场景已经验收。
const dataDomainDesignReadme = '''
## 设计快照与继续生成

导入根目录 `blueprint.json` 可恢复本次数据域、provider、区域及 HTTP 选择；
其中保留已审查组合和仓库来源摘要。`catalog/catalog-snapshot.json` 是生成时的
目录快照，供审查追溯，不会自动替换工作台内置目录。实际源码与依赖见
`reports/repository-source.json`，文件归属见 `reports/file-ownership.json`。

再次选择同一源码内容可复用完全匹配的来源/绑定；来源发生变化需重新审查，
不会自动升级。用户新增文件保留，受管文件缺失可补回，手改受管文件拒绝覆盖。
蓝图快照与生成成功不表示独立构建或真实数据库场景已验收。
''';
