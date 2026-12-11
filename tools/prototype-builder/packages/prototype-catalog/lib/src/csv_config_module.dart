import 'service_runtime_parameters.dart';

/// Explicit startup CSV package with per-table read budgets.
class CsvConfigModule {
  static const definitionRef = 'configuration.csv';
  static const providerRef = 'zero-hot-update.csv-startup';
  static const reloadProviderRef = 'zero-hot-update.csv-reload';
  static const moduleId = 'zero-hot-update';
  static const prefix = 'runtime.configuration.csv.';
  static const maxFileBytes = '${prefix}maxFileBytes';
  static const maxRows = '${prefix}maxRows';
  static const maxCellBytes = '${prefix}maxCellBytes';
  static const drainMillis = '${prefix}drainMillis';

  static const fields = <String, ServiceRuntimeParameter>{
    maxFileBytes: ServiceRuntimeParameter(maxFileBytes, '单表文件大小上限',
        '约束从单个 UTF-8 CSV 文件读取的实际字节数。', '字节', 4194304, 1, 4194304, 'csvConfig'),
    maxRows: ServiceRuntimeParameter(maxRows, '单表数据行上限',
        '约束单个表的实际记录数，表头单独计数。', '行', 10000, 1, 10000, 'csvConfig'),
    maxCellBytes: ServiceRuntimeParameter(maxCellBytes, 'CSV 单元格大小上限',
        '约束解码后单元格及表头的 UTF-8 字节数。', '字节', 4096, 1, 4096, 'csvConfig'),
  };

  static const reloadFields = <String, ServiceRuntimeParameter>{
    ...fields,
    drainMillis: ServiceRuntimeParameter(drainMillis, '刷新关闭期限',
        '停止接收刷新后等待文件读取完成。', '毫秒', 5000, 100, 30000, 'csvReload'),
  };

  static bool matches(String definition, String provider) =>
      definition == definitionRef &&
      (provider == providerRef || provider == reloadProviderRef);
}
