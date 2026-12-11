import 'package:prototype_application/prototype_application.dart';
import 'repository_source_snapshot.dart';

/// 合并闭包必须拒绝重复文件、模块和依赖漂移，不能以 Map 覆盖冲突。
void validateCompositionSnapshot(RepositorySourceSnapshot snapshot) {
  final paths = <String>{};
  final modules = <String>{};
  for (final file in snapshot.files) {
    if (!paths.add(file.path))
      throw const ProjectGenerationException('组合来源包含重复文件路径。');
  }
  for (final module in snapshot.modules) {
    if (!modules.add(module.id))
      throw const ProjectGenerationException('组合来源包含重复模块。');
  }
  // 与所有 profile 的来源加载/POM 输出使用同一准入，避免局部规则漂移。
  snapshot.externalDependencies;
}
