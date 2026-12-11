import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'network_acceptance_config.dart';

/// Shared read-only ownership boundary for network RPC and data-domain checks.
/// Profile admission, selected sources, build evidence and secrets stay with
/// their callers; this only verifies bounded managed files and design presence.
Future<(OwnershipManifest, Set<String>)> verifyAcceptanceOwnership(String root,
    {String blueprintPath = 'blueprint.json'}) async {
  final metadata =
      await acceptanceInsideFile(root, '.prototype-builder/ownership.json');
  final ownership = OwnershipManifest.fromJson(
      jsonDecode(await readNetworkText(metadata.path, 4 * 1024 * 1024))
          as Map<String, dynamic>);
  _require(
      ownership.files.length <= 10000, 'ownership file count exceeds budget');
  final managed = <String>{};
  var total = 0;
  for (final item in ownership.files) {
    final file = await acceptanceInsideFile(root, item.path);
    final bytes = await readAcceptanceBytes(file.path, 16 * 1024 * 1024);
    total += bytes.length;
    _require(total <= 128 * 1024 * 1024,
        'managed source exceeds verification budget');
    _require(sha256.convert(bytes).toString() == item.sha256,
        'managed file changed or missing');
    // Keep absolute resolved paths and insertion order used by existing callers.
    managed.add(file.path);
  }
  for (final required in [blueprintPath, 'reports/repository-source.json']) {
    _require(ownership.files.any((item) => item.path == required),
        'required design file is not managed');
  }
  return (ownership, managed);
}

Future<List<int>> readAcceptanceBytes(String file, int budget) async {
  final handle = await File(file).open();
  try {
    final bytes = await handle.read(budget + 1);
    _require(bytes.length <= budget, 'input exceeds byte budget');
    return bytes;
  } finally {
    await handle.close();
  }
}

Future<File> acceptanceInsideFile(String root, String relative) async {
  final file = File(path.join(root, relative));
  final resolved = await file.resolveSymbolicLinks();
  _require(path.isWithin(root, resolved) && await File(resolved).exists(),
      'file escapes generated project');
  return File(resolved);
}

void _require(bool condition, String message) {
  if (!condition) throw NetworkAcceptanceFailure(message);
}
