/// 生成计划和既有 ownership 共用的可移植文件树校验，不依赖实际文件系统。
///
/// 输入为相对文件路径；同一文件的大小写别名、文件/目录冲突、保留元数据
/// 以及 Windows 不可移植名称均抛出 FormatException。不修改输入或执行 I/O。
void validateProjectFilePaths(Iterable<String> paths) {
  final files = <String, String>{};
  for (final value in paths) {
    _validatePath(value);
    final key = value.toLowerCase();
    final previous = files[key];
    if (previous != null) {
      throw FormatException('生成文件路径重复或存在大小写别名：' + previous + ' / ' + value);
    }
    files[key] = value;
  }
  final directories = <String, String>{};
  for (final entry in files.entries) {
    var parent = entry.value.lastIndexOf('/');
    while (parent > 0) {
      final directory = entry.value.substring(0, parent);
      final key = directory.toLowerCase();
      final ancestor = files[key];
      if (ancestor != null) {
        throw FormatException('生成文件与目录路径冲突：' + ancestor + ' / ' + entry.value);
      }
      final previous = directories.putIfAbsent(key, () => directory);
      if (previous != directory) {
        throw FormatException('生成目录存在大小写别名：$previous / $directory');
      }
      parent = entry.value.lastIndexOf('/', parent - 1);
    }
  }
}

/// 验证单个路径，不做静默归一化；避免修改用户文件名或让别名绕过保留目录。
void _validatePath(String value) {
  final parts = value.split('/');
  if (value.isEmpty ||
      value.trim() != value ||
      value.contains(RegExp(r'[\\<>:"|?*\x00-\x1f]')) ||
      parts.any((part) => part.isEmpty || part == '.' || part == '..')) {
    throw FormatException('生成文件路径不安全或不可移植：' + value);
  }
  if (parts.first.toLowerCase() == '.prototype-builder') {
    throw FormatException('生成文件路径为保留元数据目录：' + value);
  }
  for (final segment in parts) {
    final baseName = segment.split('.').first.toUpperCase();
    if (segment.endsWith('.') ||
        segment.endsWith(' ') ||
        RegExp(r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$').hasMatch(baseName)) {
      throw FormatException('生成文件路径含 Windows 保留名称：' + value);
    }
  }
}
