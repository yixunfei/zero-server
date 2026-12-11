import 'package:prototype_domain/prototype_domain.dart';

abstract interface class BlueprintStorePort {
  Future<BlueprintDocument?> load(String id);
  Future<void> save(BlueprintDocument blueprint);
}

/// 可选的草稿目录能力；已有只读写实现无需增加列举方法。
abstract interface class BlueprintDraftStorePort implements BlueprintStorePort {
  /// 只读、按最近修改优先返回不可变快照；损坏条目保留诊断，不自动删除。
  Future<List<BlueprintDraftInfo>> listDrafts();
}

/// 草稿选择器使用的非敏感摘要；[issue] 非空时不可打开。
class BlueprintDraftInfo {
  final String id;
  final String? name;
  final DateTime? modifiedAt;
  final String? issue;

  const BlueprintDraftInfo(
      {required this.id, this.name, this.modifiedAt, this.issue});

  bool get canOpen => issue == null;
}

abstract interface class FileSystemPort {
  Future<bool> exists(String path);
  Future<void> writeStaged(String root, List<FilePlan> files);
}

abstract interface class ProcessRunnerPort {
  Future<int> run(String executable, List<String> arguments,
      {required String workingDirectory,
      Duration timeout = const Duration(minutes: 5)});
}
