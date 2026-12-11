import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'acceptance_managed_project.dart';
import 'service_online_acceptance_process.dart';
import 'service_online_acceptance_project.dart' show onlineRequire;

/// Reuses task-owned material only. No credentials/ACL creation or modification.
/// Secret content and digests stay in memory; callers must not serialize this object.
class ServiceAcceptanceExistingMaterial {
  final String root, service, evidence, cwd;
  final ServiceOnlineCommands commands;
  final Map<String, String> _hashes = {};
  bool _verified = false;
  ServiceAcceptanceExistingMaterial(
      this.root, this.service, this.evidence, this.cwd, this.commands);
  String get tokensFile => path.join(root, 'client-tokens.tsv');
  String get identitiesFile => path.join(root, 'server-identities.tsv');
  String get originalConfig => path.join(root, 'valid.properties');
  bool get verified => _verified;

  Future<void> verify() async {
    onlineRequire(!_verified && _hashes.isEmpty, 'material-verify-once');
    await acceptanceExactPath(root, directory: true);
    for (final file in [originalConfig, tokensFile, identitiesFile]) {
      await acceptanceExactPath(file, directory: false);
    }
    await _acl(); // Reject before reading any secret bytes.
    final contents = <String, String>{};
    for (final file in [originalConfig, tokensFile, identitiesFile]) {
      final bytes = await readAcceptanceBytes(file, 4096);
      _hashes[file] = sha256.convert(bytes).toString();
      contents[file] = utf8.decode(bytes);
    }
    onlineRequire(
        contents[originalConfig]!.trim() ==
            '$service.credentialsFile=${identitiesFile.replaceAll('\\', '/')}',
        'existing-config-must-only-reference-exact-identities');
    final tokens = _rows(contents[tokensFile]!);
    final identities = _rows(contents[identitiesFile]!);
    // Register before any later command. Exception text never contains input.
    commands.secrets.addAll([...tokens.values, ...identities.values]);
    onlineRequire(
        tokens.length == 4 &&
            tokens.keys
                .toSet()
                .containsAll(['alice', 'bob', 'operator', 'invalid']) &&
            identities.length == 3 &&
            identities.keys.toSet().containsAll(['alice', 'bob', 'operator']) &&
            tokens.values.toSet().length == 4,
        'exact-known-task-subjects-required');
    for (final entry in tokens.entries) {
      onlineRequire(
          RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(entry.value) &&
              base64Url.decode(base64Url.normalize(entry.value)).length == 32,
          'existing-256-bit-token-format-required');
      if (entry.key != 'invalid') {
        onlineRequire(
            RegExp(r'^[0-9a-f]{64}$').hasMatch(identities[entry.key]!) &&
                sha256.convert(utf8.encode(entry.value)).toString() ==
                    identities[entry.key],
            'existing-trusted-subject-binding-mismatch');
      }
    }
    _verified = true;
  }

  Future<void> _acl() async {
    final executable = await _powerShellHost();
    final script =
        File(path.join(evidence, 'verify-existing-material-acl.ps1'));
    await script.create(exclusive: true);
    await script.writeAsString(_aclScript, flush: true);
    final process = await commands.start(
        'material-acl',
        executable,
        [
          '-NoProfile',
          '-NonInteractive',
          '-WindowStyle',
          'Hidden',
          '-File',
          script.path,
          root,
          originalConfig,
          tokensFile,
          identitiesFile
        ],
        cwd);
    final code = await process.finish(const Duration(seconds: 15));
    onlineRequire(
        code == 0 &&
            process.lines.where((s) => s == 'MATERIAL_ACL_OK').length == 1 &&
            process.lines.every((s) =>
                s == 'MATERIAL_ACL_OK' ||
                RegExp(r'^OWNED_CHILD_PID [0-9]+$').hasMatch(s)),
        'existing-material-acl-not-verified');
  }

  /// Explicit host selection for this acceptance process only; never fall back.
  Future<String> _powerShellHost() async {
    final supplied = Platform.environment['ZERO_ACCEPTANCE_POWERSHELL'];
    if (supplied == null) return 'powershell.exe';
    onlineRequire(
        supplied.trim().isNotEmpty &&
            !supplied.contains('\r') &&
            !supplied.contains('\n') &&
            path.windows.isAbsolute(supplied) &&
            !path.windows.isRootRelative(supplied) &&
            {'powershell.exe', 'pwsh.exe'}
                .contains(path.windows.basename(supplied).toLowerCase()),
        'acceptance-powershell-override-invalid');
    onlineRequire(await File(supplied).exists(),
        'acceptance-powershell-override-not-found');
    return supplied;
  }

  Future<void> assertUnchanged() async {
    for (final entry in _hashes.entries) {
      final file = await acceptanceExactPath(entry.key, directory: false);
      onlineRequire(
          sha256.convert(await readAcceptanceBytes(file, 4096)).toString() ==
              entry.value,
          'existing-protected-material-changed');
    }
  }

  Map<String, String> _rows(String text) {
    final values = <String, String>{};
    for (final line in const LineSplitter().convert(text)) {
      final fields = line.split('\t');
      onlineRequire(fields.length == 2 && !values.containsKey(fields[0]),
          'invalid-existing-material-shape');
      values[fields[0]] = fields[1];
    }
    return values;
  }
}

/// Reject links/junctions including ancestor redirection before inspecting inputs.
Future<void> acceptanceParentsWithoutLinks(String supplied) async {
  var current = path.normalize(path.absolute(supplied));
  while (true) {
    final kind = await FileSystemEntity.type(current, followLinks: false);
    onlineRequire(kind != FileSystemEntityType.link, 'linked-path-rejected');
    if (kind == FileSystemEntityType.directory) {
      onlineRequire(
          path.equals(await Directory(current).resolveSymbolicLinks(), current),
          'redirected-directory-rejected');
    }
    final parent = path.dirname(current);
    if (path.equals(current, parent)) return;
    current = parent;
  }
}

Future<String> acceptanceExactPath(String supplied,
    {required bool directory}) async {
  final absolute = path.normalize(path.absolute(supplied));
  await acceptanceParentsWithoutLinks(absolute);
  onlineRequire(
      await FileSystemEntity.type(absolute, followLinks: false) ==
          (directory
              ? FileSystemEntityType.directory
              : FileSystemEntityType.file),
      'exact-regular-input-required');
  final resolved = directory
      ? await Directory(absolute).resolveSymbolicLinks()
      : await File(absolute).resolveSymbolicLinks();
  onlineRequire(path.equals(absolute, resolved), 'redirected-input-rejected');
  return absolute;
}

const _aclScript =
    r'''param([string]$Root, [string]$Config, [string]$Tokens, [string]$Identities)
$ErrorActionPreference = 'Stop'
try {
    Import-Module (Join-Path $PSHOME 'Modules/Microsoft.PowerShell.Security/Microsoft.PowerShell.Security.psd1') -ErrorAction Stop
    $actorSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $permitted = @($actorSid, 'S-1-5-18', 'S-1-5-32-544')
    foreach ($item in @($Root, $Config, $Tokens, $Identities)) {
        $security = Get-Acl -LiteralPath $item
        if ($item -eq $Root -and !$security.AreAccessRulesProtected) { throw 'unprotected' }
        foreach ($rule in $security.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])) {
            if ($rule.AccessControlType -eq 'Allow' -and $permitted -notcontains $rule.IdentityReference.Value) {
                throw 'unexpected-grant'
            }
        }
    }
    [Console]::WriteLine('MATERIAL_ACL_OK')
    exit 0
} catch { [Console]::Error.WriteLine('MATERIAL_ACL_REJECTED'); exit 2 }
''';
