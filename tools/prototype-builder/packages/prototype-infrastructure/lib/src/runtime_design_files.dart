import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 输出运行工程共用的输入蓝图和目录快照，不增加 schema 或运行能力。
/// [blueprint]、[plan]、[catalog] 来自同次生成，归属由调用方明确指定。
/// 纯计算，不修改输入；返回非空、有序、不可变列表，序列化错误向上传递。
List<GeneratedProjectFile> runtimeDesignFiles(
    BlueprintDocument blueprint, CompositionPlan plan, CatalogSnapshot catalog,
    {required Iterable<String> requirementRefs}) {
  final refs = List<String>.unmodifiable(requirementRefs);
  return List.unmodifiable([
    GeneratedProjectFile(
        path: 'blueprint.json',
        contents: const BlueprintCodec().encode(blueprint, composition: plan),
        sourceRef: 'blueprint.input',
        requirementRefs: refs),
    GeneratedProjectFile(
        path: 'catalog/catalog-snapshot.json',
        contents: const CatalogCodec().encode(catalog),
        sourceRef: 'catalog.snapshot',
        requirementRefs: refs),
  ]);
}

/// 共享设计资料的重开与再生成说明，不宣称外部运行验收已经通过。
const runtimeDesignReadme = '''
## 设计快照与继续生成

导入 `blueprint.json` 可恢复本次需求和设计；生成时的完整目录保存在
`catalog/catalog-snapshot.json`，用于追溯，不会自动替换工作台内置目录。
继续生成需要原来已审查的来源和绑定；来源变化仍需重新审查。
受管资料缺失可再生成补回，用户新增文件保留，手改或同名用户文件拒绝覆盖。
生成成功与快照完整不表示业务场景、外部依赖或生产部署已通过验收。
''';
