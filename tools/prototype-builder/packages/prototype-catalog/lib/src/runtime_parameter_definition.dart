/// 普通名称、稳定路径和启动值约束的共享元数据，不表示已经取得运行资源。
class RuntimeParameterDefinition<T extends Object> {
  final String path;
  final String label;
  final String description;
  final String type;
  final String? unit;
  final T defaultValue;
  final int? minimum;
  final int? maximum;
  final String? activationPath;

  /// 仅影响渐进显示，不改变默认、准入或实际资源消费。
  final bool advanced;

  const RuntimeParameterDefinition({
    required this.path,
    required this.label,
    required this.description,
    required this.type,
    required this.defaultValue,
    this.unit,
    this.minimum,
    this.maximum,
    this.activationPath,
    this.advanced = false,
  });

  bool accepts(Object? value) => switch (type) {
        'bool' => value is bool,
        'int' => value is int &&
            minimum != null &&
            maximum != null &&
            value >= minimum! &&
            value <= maximum!,
        _ => false,
      };

  String get valueDescription =>
      type == 'bool' ? '启用或停用的启动布尔值' : '$minimum–$maximum${unit ?? ''}的启动整数值';
}
