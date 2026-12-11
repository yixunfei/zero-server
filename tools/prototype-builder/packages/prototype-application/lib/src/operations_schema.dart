import 'dart:convert';
import 'project_generation.dart';

/// 本机运维组合的严格配置；不包含凭据或运行时状态。
class LocalOperationsSchema {
  final int gmHttpPort;
  final int monitorHttpPort;
  final int sampleIntervalMillis;
  final double heapWarningRatio;
  final int alertHoldSeconds;

  const LocalOperationsSchema._({
    required this.gmHttpPort,
    required this.monitorHttpPort,
    required this.sampleIntervalMillis,
    required this.heapWarningRatio,
    required this.alertHoldSeconds,
  });

  /// 解析最多16KiB的唯一键对象；未知键、重复键和非法端口均拒绝。
  factory LocalOperationsSchema.parse(String text) {
    if (utf8.encode(text).length > 16384) _fail();
    Object? value;
    try {
      value = jsonDecode(text);
      if (hasDuplicateKeys(text)) _fail();
    } on FormatException {
      _fail();
    }
    if (value is! Map<String, dynamic> ||
        value.keys.any((key) => !{'gm', 'monitor'}.contains(key))) _fail();
    final gm = _object(
        value.containsKey('gm') ? value['gm'] : const <String, dynamic>{});
    final monitor = _object(value.containsKey('monitor')
        ? value['monitor']
        : const <String, dynamic>{});
    if (gm.keys.any((key) => key != 'httpPort') ||
        monitor.keys.any((key) => !{
              'httpPort',
              'sampleIntervalMillis',
              'heapWarningRatio',
              'alertHoldSeconds'
            }.contains(key))) _fail();
    final gmPort = _integer(gm['httpPort'] ?? 0, 0, 65535);
    final monitorPort = _integer(monitor['httpPort'] ?? 0, 0, 65535);
    if (gmPort != 0 && gmPort == monitorPort) _fail();
    final interval =
        _integer(monitor['sampleIntervalMillis'] ?? 1000, 1000, 10000);
    final hold = _integer(monitor['alertHoldSeconds'] ?? 30, 5, 300);
    final ratio = monitor['heapWarningRatio'] ?? 0.8;
    if (ratio is! num || !ratio.isFinite || ratio < 0.5 || ratio > 0.95)
      _fail();
    return LocalOperationsSchema._(
      gmHttpPort: gmPort,
      monitorHttpPort: monitorPort,
      sampleIntervalMillis: interval,
      heapWarningRatio: ratio.toDouble(),
      alertHoldSeconds: hold,
    );
  }

  Map<String, dynamic> toJson() => {
        'gm': {'httpPort': gmHttpPort},
        'monitor': {
          'httpPort': monitorHttpPort,
          'sampleIntervalMillis': sampleIntervalMillis,
          'heapWarningRatio': heapWarningRatio,
          'alertHoldSeconds': alertHoldSeconds,
        },
      };

  String toText() => const JsonEncoder.withIndent('  ').convert(toJson());

  static Map<String, dynamic> _object(Object? value) {
    if (value is! Map<String, dynamic>) _fail();
    if (value.values.any((item) => item == null)) _fail();
    return value;
  }

  static int _integer(Object value, int min, int max) {
    if (value is! int || value < min || value > max) _fail();
    return value;
  }

  /// 仅对已经通过 JSON 解码的文本检查对象重复键。
  static bool hasDuplicateKeys(String text) {
    final objects = <Set<String>>[];
    for (var index = 0; index < text.length; index++) {
      final char = text[index];
      if (char == '{') {
        objects.add(<String>{});
      } else if (char == '}') {
        if (objects.isNotEmpty) objects.removeLast();
      } else if (char == '"') {
        final end = _stringEnd(text, index);
        var next = end + 1;
        while (next < text.length && _isWhitespace(text.codeUnitAt(next))) {
          next++;
        }
        if (next < text.length && text[next] == ':' && objects.isNotEmpty) {
          final key = jsonDecode(text.substring(index, end + 1)) as String;
          if (!objects.last.add(key)) return true;
        }
        index = end;
      }
    }
    return false;
  }

  static int _stringEnd(String text, int start) {
    for (var index = start + 1; index < text.length; index++) {
      if (text[index] == '\\') {
        index++;
      } else if (text[index] == '"') {
        return index;
      }
    }
    return text.length;
  }

  static bool _isWhitespace(int code) =>
      code == 0x20 || code == 0x09 || code == 0x0a || code == 0x0d;

  static Never _fail() => throw const ProjectGenerationException(
      '本机运维配置只接受 gm/monitor 对象；端口为0–65535，采样1000–10000，heap比率0.5–0.95，告警持续5–300。');
}
