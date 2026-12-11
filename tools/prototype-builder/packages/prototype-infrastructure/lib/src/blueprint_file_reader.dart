import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// 蓝图文件读入失败的安全说明，不携带路径、输入片段或解码器 source。
class BlueprintFileReadException implements Exception {
  final String message;

  const BlueprintFileReadException(this.message);

  @override
  String toString() => message;
}

/// 桌面和 CLI 共用的蓝图磁盘输入边界；读取成功不代表 schema 或准入通过。
class BlueprintFileReader {
  static const maximumBytes = 4 * 1024 * 1024;

  const BlueprintFileReader();

  /// 最多读取上限加一个探测字节，按 UTF-8 字节而非字符计量。
  ///
  /// 短读继续到 EOF/上限，失败与成功均关闭自有句柄。文件系统错误原样传播；
  /// 超限及非法 UTF-8 仅返回安全说明，不回显待导入文件的载荷。
  Future<String> read(String path, {bool preserveUtf8Bom = false}) async {
    final input = await File(path).open();
    try {
      final bytes = Uint8List(maximumBytes + 1);
      var length = 0;
      while (length < bytes.length) {
        final count = await input.readInto(bytes, length, bytes.length);
        if (count == 0) break;
        length += count;
      }
      if (length > maximumBytes) {
        throw const BlueprintFileReadException('蓝图文件超过 4 MiB 字节上限，请缩小后重试。');
      }
      try {
        final text = utf8.decode(Uint8List.sublistView(bytes, 0, length),
            allowMalformed: false);
        if (preserveUtf8Bom && length >= 3 &&
            bytes[0] == 0xef && bytes[1] == 0xbb && bytes[2] == 0xbf) {
          return '\uFEFF$text';
        }
        return text;
      } on FormatException {
        throw const BlueprintFileReadException('蓝图文件不是有效的 UTF-8 编码，请转换编码后重试。');
      }
    } finally {
      await input.close();
    }
  }
}
