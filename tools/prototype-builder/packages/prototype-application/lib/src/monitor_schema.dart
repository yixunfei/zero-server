import 'dart:convert';
import 'project_generation.dart';

/// UI、CLI 与持久化蓝图共用的固定有界配置，不接收凭据。
class MonitorSchema {
  /// 上次采样完成后的等待毫秒。
  final int sampleIntervalMillis;

  /// 外部 Prometheus heap 告警阈值。
  final double heapWarningRatio;

  /// 外部 heap 告警持续秒数。
  final int alertHoldSeconds;
  const MonitorSchema._(
      this.sampleIntervalMillis, this.heapWarningRatio, this.alertHoldSeconds);

  /// 严格解析最多 16 KiB JSON；未知键、类型和非有限数均拒绝。
  factory MonitorSchema.parse(String text) {
    if (utf8.encode(text).length > 16384) _fail();
    Object? value;
    try {
      value = jsonDecode(text);
    } on FormatException {
      _fail();
    }
    if (value is! Map<String, dynamic> ||
        value.keys.any((k) => !{
              'sampleIntervalMillis',
              'heapWarningRatio',
              'alertHoldSeconds'
            }.contains(k))) _fail();
    final interval = value.containsKey('sampleIntervalMillis')
        ? value['sampleIntervalMillis']
        : 1000;
    final ratio =
        value.containsKey('heapWarningRatio') ? value['heapWarningRatio'] : 0.8;
    final hold =
        value.containsKey('alertHoldSeconds') ? value['alertHoldSeconds'] : 30;
    if (interval is! int ||
        interval < 1000 ||
        interval > 10000 ||
        hold is! int ||
        hold < 5 ||
        hold > 300 ||
        ratio is! num ||
        !ratio.isFinite ||
        ratio < 0.5 ||
        ratio > 0.95) _fail();
    return MonitorSchema._(interval, ratio.toDouble(), hold);
  }

  /// 新的有序规范配置，无秘密、无 IO。
  Map<String, dynamic> toJson() => {
        'sampleIntervalMillis': sampleIntervalMillis,
        'heapWarningRatio': heapWarningRatio,
        'alertHoldSeconds': alertHoldSeconds,
      };

  /// 规范文本参与来源摘要。
  String toText() => const JsonEncoder.withIndent('  ').convert(toJson());
  static Never _fail() => throw const ProjectGenerationException(
      '监控 schema 需要最多16 KiB的对象；仅接受采样整数1000–10000、heap有限比率0.5–0.95、告警整数5–300。');
}
