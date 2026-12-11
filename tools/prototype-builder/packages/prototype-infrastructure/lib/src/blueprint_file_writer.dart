import 'dart:convert';
import 'dart:io';

import 'blueprint_file_reader.dart';

/// 另存的内容超过同一工具可以重新读取的大小。
class BlueprintFileSizeException extends FormatException {
  const BlueprintFileSizeException()
      : super('蓝图超过 4 MiB 字节上限，请缩小后重新导出。');
}

/// 按桌面和 CLI 的共同导入边界保存已经编码的蓝图。
class BlueprintFileWriter {
  const BlueprintFileWriter();

  /// 在访问目标文件前核对 UTF-8 大小，保持导出可由同一工具读取。
  static List<int> checkedBytes(String contents) {
    const failure = BlueprintFileSizeException();
    if (contents.length > BlueprintFileReader.maximumBytes) throw failure;
    final bytes = utf8.encode(contents);
    if (bytes.length > BlueprintFileReader.maximumBytes) throw failure;
    return bytes;
  }

  /// 新蓝图默认使用排他创建，已有目标由文件系统拒绝。
  Future<void> write(String path, String contents, {bool createNew = true}) async {
    final bytes = checkedBytes(contents);
    final file = File(path);
    if (createNew) await file.create(exclusive: true);
    await file.writeAsBytes(bytes, flush: true);
  }
}
