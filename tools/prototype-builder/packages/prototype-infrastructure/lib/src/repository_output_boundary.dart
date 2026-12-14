import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';

/// 在读取快照、创建输出前校验真实目录关系；不修改文件系统。
/// 调用期间目录必须保持静止；IO/链接解析失败向上传播，不回退到词法路径。
Future<void> validateRepositoryOutput(String source, String output) async {
  void rejectOverlap(String repository, String target) {
    if (path.equals(repository, target) || path.isWithin(target, repository)) {
      throw const ProjectGenerationException('生成目录不能覆盖来源仓库或包含来源仓库。');
    }
  }

  rejectOverlap(source, output);
  final repository = await Directory(source).resolveSymbolicLinks();
  final target = await resolveOutputPath(output);
  rejectOverlap(repository, target);
}

/// 输出可尚未创建；解析最近已存在的目录后重接缺失后缀，避免创建目录来做校验。
Future<String> resolveOutputPath(String output) async {
  var current = output;
  final missing = <String>[];
  while (await FileSystemEntity.type(current, followLinks: false) ==
      FileSystemEntityType.notFound) {
    missing.add(path.basename(current));
    final parent = path.dirname(current);
    if (parent == current) {
      throw FileSystemException('输出路径没有可解析的父目录', output);
    }
    current = parent;
  }
  final resolved = await Directory(current).resolveSymbolicLinks();
  return path.normalize(path.joinAll([resolved, ...missing.reversed]));
}
