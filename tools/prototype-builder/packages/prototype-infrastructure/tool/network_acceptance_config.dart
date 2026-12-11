import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'network_acceptance_docker_fault.dart';

/// 诊断仅包含稳定原因，不包含调用者JSON、环境值或底层异常正文。
class NetworkAcceptanceFailure implements Exception {
  final String message;
  const NetworkAcceptanceFailure(this.message);
  @override
  String toString() => message;
}

/// 验收配置只引用已构建工程及受保护的外部环境文件，不接收任意命令。
class NetworkAcceptanceSettings {
  final String generatedDirectory;
  final String? environmentFile;
  final String? userMainClass;
  final NetworkUserBusinessCheck? userCheck;
  final NetworkDockerFaultTarget? fault;
  final NetworkMongoCommitFaultSettings? mongoCommitFault;
  final Duration timeout;
  const NetworkAcceptanceSettings(this.generatedDirectory,
      {this.environmentFile,
      this.userMainClass,
      this.userCheck,
      this.fault,
      this.mongoCommitFault,
      this.timeout = const Duration(seconds: 40)});

  static Future<NetworkAcceptanceSettings> load(String file) async {
    final decoded = jsonDecode(await readNetworkText(file, 65536));
    if (decoded is! Map ||
        decoded.keys.any((k) => !const {
              'generatedDirectory',
              'environmentFile',
              'userMainClass',
              'userCheck',
              'fault',
              'mongoCommitFault',
              'timeoutSeconds'
            }.contains(k))) {
      throw const NetworkAcceptanceFailure('invalid settings fields');
    }
    final root = absoluteNetworkPath(decoded['generatedDirectory']);
    final environment = decoded['environmentFile'];
    final seconds = decoded['timeoutSeconds'] ?? 40;
    if (seconds is! int || seconds < 1 || seconds > 300) {
      throw const NetworkAcceptanceFailure('timeoutSeconds must be 1..300');
    }
    final userMain = networkUserMainClass(decoded['userMainClass']);
    final userCheck = decoded['userCheck'] == null
        ? null
        : NetworkUserBusinessCheck.fromJson(decoded['userCheck']);
    if (userCheck != null && userMain == null) {
      throw const NetworkAcceptanceFailure('userCheck requires userMainClass');
    }
    if (decoded['fault'] != null && decoded['mongoCommitFault'] != null) {
      throw const NetworkAcceptanceFailure(
          'choose one explicit fault scenario');
    }
    return NetworkAcceptanceSettings(root,
        environmentFile:
            environment == null ? null : absoluteNetworkPath(environment),
        userMainClass: userMain,
        userCheck: userCheck,
        fault: decoded['fault'] == null
            ? null
            : NetworkDockerFaultTarget.fromJson(decoded['fault']),
        mongoCommitFault: decoded['mongoCommitFault'] == null
            ? null
            : NetworkMongoCommitFaultSettings.fromJson(
                decoded['mongoCommitFault']),
        timeout: Duration(seconds: seconds));
  }
}

class NetworkMongoCommitFaultSettings {
  final NetworkDockerFaultTarget target;
  final String adminEnvironmentFile;
  const NetworkMongoCommitFaultSettings(this.target, this.adminEnvironmentFile);
  static NetworkMongoCommitFaultSettings fromJson(Object? value) {
    if (value is! Map ||
        value.length != 2 ||
        value.keys.any(
            (key) => !const {'target', 'adminEnvironmentFile'}.contains(key))) {
      throw const NetworkAcceptanceFailure('invalid mongoCommitFault fields');
    }
    return NetworkMongoCommitFaultSettings(
        NetworkDockerFaultTarget.fromJson(value['target']),
        absoluteNetworkPath(value['adminEnvironmentFile']));
  }
}

/// 一次有界业务调用；内容不进入报告，不允许用此字段运输凭据或任意命令。
class NetworkUserBusinessCheck {
  final String request;
  final String expectedResponse;
  const NetworkUserBusinessCheck(this.request, this.expectedResponse);

  static NetworkUserBusinessCheck fromJson(Object? value) {
    if (value is! Map ||
        value.length != 2 ||
        value.keys.any(
            (key) => !const {'request', 'expectedResponse'}.contains(key)) ||
        value['request'] is! String ||
        value['expectedResponse'] is! String) {
      throw const NetworkAcceptanceFailure('invalid userCheck fields');
    }
    final result = NetworkUserBusinessCheck(
        value['request'] as String, value['expectedResponse'] as String);
    result.validate();
    return result;
  }

  /// 同时供load及公开Runner构造入口检查，不能绕过严格UTF8/预算和实际秘密边界。
  void validate({Iterable<String> secrets = const []}) {
    for (final value in [request, expectedResponse]) {
      if (!_validNetworkUnicode(value) || utf8.encode(value).length > 4096) {
        throw const NetworkAcceptanceFailure(
            'userCheck exceeds UTF8 byte budget');
      }
      if (_hasNetworkCredentialSyntax(value) ||
          secrets.where((secret) => secret.isNotEmpty).any(value.contains)) {
        throw const NetworkAcceptanceFailure(
            'userCheck contains credential material');
      }
    }
  }
}

bool _validNetworkUnicode(String text) {
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (unit >= 0xd800 && unit <= 0xdbff) {
      if (++i >= text.length) return false;
      final low = text.codeUnitAt(i);
      if (low < 0xdc00 || low > 0xdfff) return false;
    } else if (unit >= 0xdc00 && unit <= 0xdfff) {
      return false;
    }
  }
  return true;
}

bool _hasNetworkCredentialSyntax(String text) {
  // 仅识别赋值/认证语法，不把“用户业务规则”或普通secret单词当凭据。
  final credential = RegExp(
      r'''(?:^|[\s{,;?&])(?:["']?)(?:password|passwd|pwd|(?:access[_-]?|refresh[_-]?)?token|secret|api[_-]?key|private[_-]?key|credential|authorization)(?:["']?)\s*[:=]''',
      caseSensitive: false);
  if (credential.hasMatch(text) ||
      RegExp(r'\bBearer\s+\S+', caseSensitive: false).hasMatch(text) ||
      text.contains('-----BEGIN PRIVATE KEY-----') ||
      text.contains('-----BEGIN RSA PRIVATE KEY-----') ||
      text.contains('-----BEGIN EC PRIVATE KEY-----') ||
      RegExp(r'[A-Za-z][A-Za-z0-9+.-]*://[^\s/?#]*@').hasMatch(text)) {
    return true;
  }
  // JSON转义键也按精确键识别；非JSON的普通业务请求保持原样。
  Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    return false;
  }
  final pending = <(Object?, int)>[(decoded, 0)];
  var visited = 0;
  while (pending.isNotEmpty) {
    final (value, depth) = pending.removeLast();
    if (++visited > 4096 || depth > 32) return true;
    if (value is Map) {
      for (final entry in value.entries) {
        final key =
            entry.key.toString().replaceAll(RegExp(r'[_-]'), '').toLowerCase();
        if (const {
          'password',
          'passwd',
          'pwd',
          'token',
          'accesstoken',
          'refreshtoken',
          'secret',
          'apikey',
          'privatekey',
          'credential',
          'authorization'
        }.contains(key)) return true;
        pending.add((entry.value, depth + 1));
      }
    } else if (value is List) {
      pending.addAll(value.map((item) => (item, depth + 1)));
    } else if (value is String && value != text && credential.hasMatch(value)) {
      return true;
    }
  }
  return false;
}

/// Java普通/包限定类名，只映射工程内的一个明确源文件，不接收路径或JVM参数。
String? networkUserMainClass(Object? value) {
  if (value == null) return null;
  if (value is! String ||
      value.length > 256 ||
      !RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*(\.[A-Za-z_$][A-Za-z0-9_$]*)*$')
          .hasMatch(value) ||
      value.split('.').any(_javaKeywords.contains)) {
    throw const NetworkAcceptanceFailure('invalid userMainClass');
  }
  return value;
}

const _javaKeywords = {
  'abstract',
  'assert',
  'boolean',
  'break',
  'byte',
  'case',
  'catch',
  'char',
  'class',
  'const',
  'continue',
  'default',
  'do',
  'double',
  'else',
  'enum',
  'extends',
  'final',
  'finally',
  'float',
  'for',
  'goto',
  'if',
  'implements',
  'import',
  'instanceof',
  'int',
  'interface',
  'long',
  'native',
  'new',
  'package',
  'private',
  'protected',
  'public',
  'return',
  'short',
  'static',
  'strictfp',
  'super',
  'switch',
  'synchronized',
  'this',
  'throw',
  'throws',
  'transient',
  'try',
  'void',
  'volatile',
  'while',
  'true',
  'false',
  'null',
  '_'
};

String absoluteNetworkPath(Object? value) {
  if (value is! String ||
      value.isEmpty ||
      !path.isAbsolute(value) ||
      RegExp(r'[\r\n\x00]').hasMatch(value)) {
    throw const NetworkAcceptanceFailure('absolute path required');
  }
  return path.normalize(value);
}

/// 有界严格UTF8；异常由调用层转为不含原值的错误。
Future<String> readNetworkText(String file, int budget) async {
  return utf8
      .decode(await readNetworkBytes(file, budget))
      .replaceFirst(RegExp('^\uFEFF'), '');
}

/// 原始有界读取供需要精确文件摘要的受保护配置使用。
Future<List<int>> readNetworkBytes(String file, int budget) async {
  final handle = await File(file).open();
  try {
    final bytes = await handle.read(budget + 1);
    if (bytes.length > budget) {
      throw const NetworkAcceptanceFailure('input exceeds byte budget');
    }
    return bytes;
  } finally {
    await handle.close();
  }
}

/// 解析最近现有祖先，不创建目录；断链/无法解析保持失败。
Future<String> networkProspectivePath(String value) async {
  var current = path.normalize(path.absolute(value));
  final missing = <String>[];
  while (await FileSystemEntity.type(current, followLinks: false) ==
      FileSystemEntityType.notFound) {
    missing.add(path.basename(current));
    final parent = path.dirname(current);
    if (current == parent) break;
    current = parent;
  }
  final resolved = await Directory(current).resolveSymbolicLinks();
  return path.joinAll([resolved, ...missing.reversed]);
}

/// 相等、互相包含均冲突；path按运行平台处理Windows大小写。
bool networkPathsOverlap(String first, String second) =>
    path.equals(first, second) ||
    path.isWithin(first, second) ||
    path.isWithin(second, first);

/// 只允许已选择provider的环境键；无shell展开/转义/默认凭据。
Future<Map<String, String>> loadNetworkEnvironment(
    String file, Set<String> allowed) async {
  return parseNetworkEnvironment(await readNetworkText(file, 65536), allowed);
}

/// 同一严格解析同时服务普通provider文件与只读特权专项，避免二次读取再取摘要。
Map<String, String> parseNetworkEnvironment(String text, Set<String> allowed) {
  final values = <String, String>{};
  for (final raw in const LineSplitter().convert(text)) {
    final line = raw;
    if (line.trim().isEmpty || line.trimLeft().startsWith('#')) continue;
    final index = line.indexOf('=');
    if (index < 1) {
      throw const NetworkAcceptanceFailure('invalid environment file line');
    }
    final key = line.substring(0, index);
    final value = line.substring(index + 1);
    if (!allowed.contains(key) ||
        values.containsKey(key) ||
        value.isEmpty ||
        value.trim() != value ||
        value.contains('\u0000')) {
      throw const NetworkAcceptanceFailure(
          'invalid or duplicate environment key/value');
    }
    values[key] = value;
  }
  return Map.unmodifiable(values);
}

/// 构造子进程环境：保留普通工具定位，仅注入调用方已按provider白名单读取的选中配置。
Map<String, String> networkChildEnvironment(
    Map<String, String> parent, Map<String, String> selected) {
  final environment = <String, String>{};
  for (final key in parent.keys) {
    final normalized = key.toUpperCase();
    if (normalized.startsWith('ZERO_') ||
        const {
          'JAVA_TOOL_OPTIONS',
          'JDK_JAVA_OPTIONS',
          '_JAVA_OPTIONS',
          'JAVA_OPTS',
          'JAVA_OPTIONS',
          'JAVA_FLAGS',
          'CLASSPATH'
        }.contains(normalized)) continue;
    // 必须在读取值之前完成key过滤；未选择凭据不能先被Map.of复制到进程配置。
    environment[key] = parent[key]!;
  }
  return environment..addAll(selected);
}
