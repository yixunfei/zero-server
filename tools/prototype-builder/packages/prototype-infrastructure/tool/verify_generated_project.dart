import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 校验生成工程的 ownership 状态与磁盘内容是否一致。
///
/// 用法：`dart run tool/verify_generated_project.dart <工程目录>`
///
/// 判定：
/// - 缺失或哈希不符的受管文件 → 失败（退出码 1），说明工程已被改动或损坏；
/// - 未登记的文件 → 仅提示（退出码 0），用户扩展本就不在 ownership 中；
/// - 状态文件缺失或不可解析 → 退出码 2。
///
/// 该工具只读，不写任何文件，也不修复；修复方式是重新生成或还原被改动的文件。
Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('用法：dart run tool/verify_generated_project.dart <工程目录>');
    exit(2);
  }
  final root = Directory(args.single);
  if (!root.existsSync()) {
    stderr.writeln('目录不存在：${root.path}');
    exit(2);
  }
  final stateFile =
      File('${root.path}${Platform.pathSeparator}.prototype-builder'
          '${Platform.pathSeparator}ownership.json');
  if (!stateFile.existsSync()) {
    stderr.writeln('未找到 ownership 状态：${stateFile.path}');
    exit(2);
  }
  final OwnershipManifest state;
  try {
    state = OwnershipManifest.fromJson(
        jsonDecode(stateFile.readAsStringSync()) as Map<String, dynamic>);
  } on Object catch (error) {
    stderr.writeln('ownership 状态无法解析或验证：' + error.toString());
    exit(2);
  }
  final entries = state.files;

  final missing = <String>[];
  final mismatched = <String>[];
  final managed = <String>{};
  for (final entry in entries) {
    final path = entry.path;
    managed.add(path);
    final file = File('${root.path}${Platform.pathSeparator}'
        '${path.replaceAll('/', Platform.pathSeparator)}');
    if (!file.existsSync()) {
      missing.add(path);
      continue;
    }
    final actual = sha256.convert(file.readAsBytesSync()).toString();
    final expected = entry.sha256;
    if (actual != expected) mismatched.add(path);
  }

  final unowned = <String>[];
  for (final entity in root.listSync(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final relative = entity.path
        .substring(root.path.length)
        .replaceAll('\\', '/')
        .replaceFirst(RegExp('^/+'), '');
    if (relative.startsWith('target/')) continue;
    if (relative == '.prototype-builder/ownership.json') continue;
    if (relative == SafeProjectWriter.transactionLockRelativePath &&
        entity.lengthSync() == 0) {
      continue;
    }
    if (!managed.contains(relative)) unowned.add(relative);
  }

  final profile = state.profileId;
  stdout.writeln('profile=$profile entries=${entries.length} '
      'missing=${missing.length} mismatch=${mismatched.length} '
      'unowned=${unowned.length}');
  void report(String label, List<String> paths) {
    if (paths.isEmpty) return;
    final shown = paths.take(10).join(', ');
    final more = paths.length > 10 ? ' …(+${paths.length - 10})' : '';
    stdout.writeln('$label: $shown$more');
  }

  report('缺失', missing);
  report('哈希不符', mismatched);
  report('未登记（用户扩展，允许）', unowned);

  if (missing.isEmpty && mismatched.isEmpty) {
    stdout.writeln('OWNERSHIP_OK');
    exit(0);
  }
  stdout.writeln('OWNERSHIP_FAILED');
  exit(1);
}
