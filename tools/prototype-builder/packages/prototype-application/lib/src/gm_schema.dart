import 'dart:convert';

import 'project_generation.dart';

/// 本机 GM 维护开关的严格生成配置；不接收任何凭据或主体信息。
class GmMaintenanceSchema {
  /// 回环 HTTP 监听端口，0 表示运行时选择空闲端口。
  final int httpPort;

  const GmMaintenanceSchema._(this.httpPort);

  /// 解析最多 16 KiB 的 JSON 对象，未知字段、错误类型和越界端口均拒绝。
  factory GmMaintenanceSchema.parse(String text) {
    if (utf8.encode(text).length > 16384) _fail();
    // 唯一可选字段；固定语法同时拒绝重复键被 jsonDecode 静默覆盖。
    if (!RegExp(r'^\s*\{\s*(?:"httpPort"\s*:\s*(?:0|[1-9][0-9]*)\s*)?\}\s*$')
        .hasMatch(text)) _fail();
    Object? value;
    try {
      value = jsonDecode(text);
    } on FormatException {
      _fail();
    }
    if (value is! Map<String, dynamic> ||
        value.keys.any((key) => key != 'httpPort')) _fail();
    final port = value.containsKey('httpPort') ? value['httpPort'] : 0;
    if (port is! int || port < 0 || port > 65535) _fail();
    return GmMaintenanceSchema._(port);
  }

  /// 返回可持久化的无秘密规范配置。
  Map<String, dynamic> toJson() => {'httpPort': httpPort};

  /// 返回稳定的格式化配置文本。
  String toText() => const JsonEncoder.withIndent('  ').convert(toJson());

  static Never _fail() => throw const ProjectGenerationException(
      'GM schema 仅接受 httpPort 整数0–65535，最多16 KiB且不含未知字段。');
}
